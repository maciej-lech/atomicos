#!/usr/bin/env bash
# Runs in non-interactive shells too (ssh host cmd, bash -lc, agent tools).
# Append brew after system binaries so its dependencies (dbus, curl, mount...) don't shadow them.
# HOMEBREW_PREFIX check skips nested shells that inherited the setup.
# -x check skips confined contexts (greetd greeter, xdm_t) where SELinux denies exec of user_home_t.
if [[ -z "${HOMEBREW_PREFIX:-}" && -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
	eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv bash | grep -Ev '\bPATH=')"
	export PATH="${PATH}:${HOMEBREW_PREFIX}/bin:${HOMEBREW_PREFIX}/sbin"
	export HOMEBREW_BUNDLE_FILE_GLOBAL=/usr/share/atomicos/Brewfile
fi
