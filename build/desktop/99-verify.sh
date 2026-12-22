#!/usr/bin/bash

set -eoux pipefail

FAILED=0
fail() {
	echo "Build failed: $*" >&2
	FAILED=1
}

# A stripped-down /etc/pam.d/greetd would shadow greetd's own stack in
# /usr/lib/pam.d and lose the keyring unlock at login (#366)
if [[ -e /etc/pam.d/greetd ]]; then
	fail "/etc/pam.d/greetd shadows greetd's /usr/lib/pam.d/greetd"
fi

if rpm -q gnome-keyring; then
	fail "gnome-keyring is installed and would compete with oo7-daemon"
fi

# Eager binding surfaces missing symbols from mixed libav* versions
if ! LD_BIND_NOW=1 ffmpeg -hide_banner -decoders | awk '$2 == "hevc" { print; found = 1 } END { exit !found }'; then
	fail "ffmpeg has no working hevc decoder"
fi

if ((FAILED)); then
	exit 1
fi
