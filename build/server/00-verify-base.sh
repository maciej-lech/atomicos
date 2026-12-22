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
# Residual trust assumption: runs inside the digest-pinned base image using its
# own rpm binary and RPMDB until upstream Fedora signs fedora-bootc on Quay.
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
verify_rc=0
verify_out=$(rpm --define "_keyring fs" --define "_keyringpath $keydir" --define "_vsflags_query 0x0" -qavv 2>&1) || verify_rc=$?
set -x
if ((verify_rc != 0)); then
	echo "ERROR: rpm header verification command exited with status ${verify_rc}" >&2
	exit 1
fi

# Require every individual non-gpg-pubkey header to pass OpenPGP verification
# with the vendored fingerprint and zero NOKEY/BAD signatures.
set +x
per_pkg_err=$(awk -v fp="$key_fp" -v expected="$total_pkgs" '
	function check_hdr() {
		if (!in_hdr) return
		if (pkg == "") {
			printf "missing package name for header #%d\n", hdr_num
			bad = 1
		} else if (pkg !~ /^gpg-pubkey-/) {
			seen++
			if (!has_ok || has_bad) {
				printf "package %s failed OpenPGP verification (ok=%d bad=%d)\n", pkg, has_ok, has_bad
				bad = 1
			}
		}
		in_hdr = 0; has_ok = 0; has_bad = 0; pkg = ""
	}
	/^D:[[:space:]]+read h#/ {
		check_hdr()
		in_hdr = 1
		hdr_num++
		next
	}
	in_hdr && $0 ~ ("Header OpenPGP .*, key fingerprint: " fp ": OK$") {
		has_ok = 1
		next
	}
	in_hdr && /Header OpenPGP .*(NOKEY|BAD)/ {
		has_bad = 1
		next
	}
	in_hdr && !/^(D:|Header |warning:)/ && pkg == "" {
		pkg = $0
		next
	}
	END {
		check_hdr()
		if (expected == 0 || seen != expected) {
			printf "verified %d packages, expected %d\n", seen, expected
			bad = 1
		}
		exit bad
	}
' <<<"$verify_out") || {
	echo "ERROR: Per-package OpenPGP header verification failed:" >&2
	echo "$per_pkg_err" >&2
	exit 1
}
set -x

echo "Cryptographically verified ${total_pkgs}/${total_pkgs} base RPM headers against Fedora ${fedora} key ${key_fp}"

# Verify base binaries, libraries, and units match their RPMDB SHA256 digests
# and are neither missing nor unreadable (excluding expected bootc/ostree
# mutations in /var, /etc, __pycache__, and Fedora bootc base overrides).
set +x
va_rc=0
bad_digests=$(rpm -Va --nomtime --nouser --nogroup --nomode --nocaps --nolinkto --nordev --noconfig --noghost --nosize --nodeps 2>&1) || va_rc=$?
set -x
# rpm -V exits 0 (no diffs) or 1 (diffs found); anything else is an execution failure
if ((va_rc > 1)); then
	echo "ERROR: rpm -Va failed with exit code ${va_rc}" >&2
	exit 1
fi

set +x
bad_files=$(awk '
	{
		status = $1
		path = $NF
		if (path !~ /^\/usr\/(s?bin|lib(64|exec)?)\//) next
		if (path ~ /__pycache__\//) next
		if (path == "/usr/lib/tmpfiles.d/provision.conf") next
		if (path == "/usr/lib/tmpfiles.d/home.conf") next
		if (path == "/usr/lib/kernel/install.conf") next
		if (path == "/usr/lib/systemd/system/sysinit.target.wants/systemd-firstboot.service") next
		# Fedora bootc intentionally strips grub2 systemd integration units from the base image
		if (status == "missing" && path ~ /^\/usr\/lib\/systemd\/.*(grub|reboot\.target\.wants$|systemd-logind\.service\.d$)/) next
		if (status == "missing" || status ~ /[5?]/) print
	}
' <<<"$bad_digests")
set -x
if [[ -n "$bad_files" ]]; then
	echo "ERROR: Base image files failed RPM verification:" >&2
	echo "$bad_files" >&2
	exit 1
fi
