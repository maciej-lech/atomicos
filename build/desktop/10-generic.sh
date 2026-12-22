#!/usr/bin/bash

set -eoux pipefail

# shellcheck source=/dev/null
source /ctx/build/repo-helpers.sh

dnf5 install -y \
	android-tools \
	bolt \
	brightnessctl \
	colord-gtk4 \
	cups-pk-helper \
	ddcutil \
	evtest \
	foo2zjs \
	fprintd \
	fprintd-pam \
	google-noto-sans-cjk-fonts \
	hplip \
	jetbrains-mono-fonts-all \
	openssh-askpass \
	pam-u2f \
	pamu2fcfg \
	solaar-udev \
	switcheroo-control \
	sysprof \
	tuned-ppd \
	vulkan-tools \
	wl-clipboard \
	ydotool \
	yubikey-manager \
	zenity

terra_install_isolated nerdfontssymbolsonly-nerd-fonts
