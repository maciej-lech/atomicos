#!/usr/bin/bash

set -eoux pipefail

# shellcheck source=/dev/null
source /ctx/build/repo-helpers.sh

dnf5 install -y \
	firewalld \
	NetworkManager-tui \
	socat

systemctl enable firewalld.service

dnf_repo_install_isolated https://pkgs.tailscale.com/stable/fedora/tailscale.repo \
	--enablerepo=tailscale-stable tailscale
systemctl enable tailscaled.service
