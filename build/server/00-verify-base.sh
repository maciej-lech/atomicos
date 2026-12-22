#!/usr/bin/bash

set -eoux pipefail

fedora=$(rpm -E '%{fedora}')
vendored_key="/ctx/build/gpg/RPM-GPG-KEY-fedora-${fedora}-primary"
base_key="/usr/share/pki/rpm-gpg/RPM-GPG-KEY-fedora-${fedora}-primary"

if [[ ! -s "$vendored_key" ]]; then
	echo "ERROR: Missing vendored Fedora ${fedora} GPG key: ${vendored_key}" >&2
	exit 1
fi

if ! cmp -s "$vendored_key" "$base_key"; then
	echo "ERROR: Base image GPG key ${base_key} does not match vendored ${vendored_key}" >&2
	exit 1
fi

# Cryptographically verify every installed RPM header's OpenPGP signature
# against an isolated fs keyring containing only the vendored Fedora key.
keydir=$(mktemp -d)
trap 'rm -rf "$keydir"' EXIT
rpmkeys --define "_keyring fs" --define "_keyringpath $keydir" --import "$vendored_key"

key_file=("$keydir"/gpg-pubkey-*.key)
if ((${#key_file[@]} != 1)); then
	echo "ERROR: Expected exactly 1 imported key in ${keydir}, found ${#key_file[@]}" >&2
	exit 1
fi
key_fp="${key_file[0]##*gpg-pubkey-}"
key_fp="${key_fp%.key}"

total_pkgs=$(rpm -qa --qf '%{NAME}\n' | awk '$1 != "gpg-pubkey"' | wc -l)
set +x
verify_out=$(rpm --define "_keyring fs" --define "_keyringpath $keydir" --define "_vsflags_query 0x0" -qavv 2>&1)
ok_sigs=$(grep -cE "Header OpenPGP .*, key fingerprint: ${key_fp}: OK$" <<<"$verify_out" || true)
bad_sigs=$(grep -iE "Header OpenPGP .*(NOKEY|BAD)" <<<"$verify_out" || true)
set -x

if [[ -n "$bad_sigs" || "$total_pkgs" -eq 0 || "$ok_sigs" -ne "$total_pkgs" ]]; then
	echo "ERROR: OpenPGP header verification failed (${ok_sigs}/${total_pkgs} OK for ${key_fp})" >&2
	[[ -n "$bad_sigs" ]] && head -n 20 <<<"$bad_sigs" >&2
	exit 1
fi

echo "Cryptographically verified ${ok_sigs}/${total_pkgs} base RPM headers against Fedora ${fedora} key ${key_fp}"

# Verify base binaries, libraries, and units match their RPMDB SHA256 digests
# (excluding expected bootc/ostree mutations in /var, /etc, __pycache__, and
# Fedora bootc's two overridden /usr/lib config files).
set +x
bad_digests=$(rpm -Va --nomtime --nouser --nogroup --nomode --nocaps --nolinkto --nordev --noconfig --noghost --nosize --nodeps || true)
bad_files=$(awk '
	$1 ~ /5/ &&
	$2 ~ /^\/usr\/(s?bin|lib(64|exec)?)\// &&
	$2 !~ /__pycache__\// &&
	$2 != "/usr/lib/tmpfiles.d/provision.conf" &&
	$2 != "/usr/lib/kernel/install.conf"
' <<<"$bad_digests")
set -x
if [[ -n "$bad_files" ]]; then
	echo "ERROR: Base image files failed RPM digest check:" >&2
	echo "$bad_files" >&2
	exit 1
fi
