#!/usr/bin/bash

set -eoux pipefail

# Checks the finished image and changes nothing; every check runs and all
# failures are reported before the build fails
FAILED=0
fail() {
	echo "Build failed: $*" >&2
	FAILED=1
}

# Validate no third-party repos are left enabled; ask dnf so repos enabled by
# default (no enabled= key) are caught too
ALLOWED_REPOS=(fedora updates fedora-cisco-openh264 updates-archive)
if ! enabled_json=$(dnf5 -q repo list --enabled --json); then
	fail "could not list enabled repos"
elif ! enabled_ids=$(jq -r '.[].id' <<<"$enabled_json"); then
	fail "could not parse enabled repos"
else
	mapfile -t enabled_repos <<<"$enabled_ids"
	repos_ok=1
	for repo in "${enabled_repos[@]}"; do
		[[ -n "$repo" ]] || continue
		if [[ " ${ALLOWED_REPOS[*]} " != *" $repo "* ]]; then
			echo "ERROR: Enabled repo found: $repo" >&2
			repos_ok=0
		fi
	done
	((repos_ok)) || fail "third-party repos left enabled"
fi

# /home is a symlink to /var/home; 90-cleanup.sh restores the subs_dist line
# that labels /var/home like /home
SUBS_DIST=/etc/selinux/targeted/contexts/files/file_contexts.subs_dist
if ! grep -qE '^/home[[:space:]]+/var/home$' "$SUBS_DIST"; then
	fail "$SUBS_DIST lacks '/home /var/home'"
fi

# Hosts keep their own /etc/passwd across updates, so every account the image
# adds needs a pinned ID, and no ID may name two accounts across /etc (image
# defaults) and /usr/lib (base image, read through nss-altfiles)
SYSUSERS_PINS=$(mktemp)
trap 'rm -f "$SYSUSERS_PINS"' EXIT
cat /usr/lib/sysusers.d/00-atomicos-*-ids.conf >"$SYSUSERS_PINS"

check_ids() {
	local db="$1"
	local types="$2"
	local usr_db="/usr/lib/$db"
	local etc_db="/etc/$db"
	local usr_present=1
	if [[ ! -f "$usr_db" ]]; then
		usr_db=/dev/null
		usr_present=0
	fi
	awk -v db="$db" -v types="$types" -v usr_present="$usr_present" '
		ARGIND == 1 {
			if ($1 ~ types) pinned[$2] = $3
			next
		}
		{
			split($0, f, ":")
			name = f[1]
			id = f[3]
			src = (ARGIND == 2 ? "/usr/lib/" : "/etc/") db
			if (name in id_of) {
				if (id_of[name] != id) {
					printf "%s: %s is %s in %s and %s in %s\n", db, name, id_of[name], src_of[name], id, src
					bad = 1
				}
				next
			}
			if (id in name_of) {
				printf "%s: ID %s is %s in %s and %s in %s\n", db, id, name_of[id], src_of[name_of[id]], name, src
				bad = 1
			}
			id_of[name] = id
			src_of[name] = src
			name_of[id] = name
			if (ARGIND == 3 && id != 0) {
				if (usr_present && !(name in pinned)) {
					printf "%s: %s (%s) is not pinned in 00-atomicos-*-ids.conf\n", db, name, id
					bad = 1
				} else if ((name in pinned) && pinned[name] != id) {
					printf "%s: %s is %s, pinned to %s\n", db, name, id, pinned[name]
					bad = 1
				}
			}
		}
		END { exit bad }
	' "$SYSUSERS_PINS" "$usr_db" "$etc_db"
}
IDS_OK=1
check_ids passwd '^u!?$' || IDS_OK=0
check_ids group '^(u!?|g)$' || IDS_OK=0
if ((! IDS_OK)); then
	fail "account IDs drift or collide; pin them in /usr/lib/sysusers.d/00-atomicos-*-ids.conf"
fi

# systemd-sysusers runs on every boot (ostree keeps /usr at mtime 0, so
# ConditionNeedsUpdate=/etc always holds) and logs each package line that
# conflicts with a pin; 90-cleanup.sh writes the pinned IDs into those lines
if ! sysusers_out=$(systemd-sysusers --dry-run 2>&1); then
	echo "$sysusers_out"
	fail "systemd-sysusers --dry-run failed"
elif grep -F 'Conflict with earlier configuration' <<<"$sysusers_out"; then
	fail "sysusers.d lines conflict with 00-atomicos-*-ids.conf; match their fields"
fi

# Our rpm-ostree polkit rule overwrites Fedora's by filename; fail if a renamed
# upstream copy would still grant passwordless package layering
rpmostree_grants=$(grep -rls 'rpmostree1.install-uninstall-packages' /usr/share/polkit-1/rules.d /etc/polkit-1/rules.d 2>/dev/null || true)
if [[ -n "$rpmostree_grants" ]]; then
	fail "unexpected rpm-ostree polkit grant in: $rpmostree_grants"
fi

# Installs enforce /etc/containers/policy.json for updates. A policy that does
# not parse or names a missing key rejects every pull; a missing image scope falls
# through to the "" catch-all and verifies nothing.
policy=/etc/containers/policy.json
if ! policy_keys=$(jq -r '.. | objects | (.keyPath // empty), (.keyPaths // [])[], (.rekorPublicKeyPath // empty)' "$policy"); then
	fail "invalid container trust policy: $policy"
else
	while read -r key; do
		[[ -n "$key" ]] || continue
		if [[ ! -s "$key" ]]; then
			fail "container trust policy key missing or empty: $key"
		fi
	done <<<"$policy_keys"
fi
if ! jq -e '.transports.docker["ghcr.io/maciej-lech"] | any(.type == "sigstoreSigned")' "$policy" >/dev/null; then
	fail "no sigstoreSigned scope for ghcr.io/maciej-lech in $policy"
fi
if ! grep -q 'use-sigstore-attachments: true' /etc/containers/registries.d/maciej-lech.yaml; then
	fail "sigstore attachments not enabled for ghcr.io/maciej-lech in registries.d"
fi

for unit in brew-setup.service firewalld.service tailscaled.service podman.socket docker.socket fstrim.timer; do
	if ! systemctl is-enabled --quiet "$unit"; then
		fail "$unit is not enabled"
	fi
done

if ! systemctl --global is-enabled --quiet topgrade.timer; then
	fail "topgrade.timer is not globally enabled"
fi

if ((FAILED)); then
	exit 1
fi
