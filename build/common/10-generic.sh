#!/usr/bin/bash

set -eoux pipefail

# shellcheck source=/dev/null
source /ctx/build/repo-helpers.sh

dnf5 install -y \
	7zip \
	bcc \
	bcc-tools \
	bpftop \
	bpftrace \
	btop \
	dracut-network \
	dracut-squash \
	fastfetch \
	fd-find \
	fish \
	fzf \
	gum \
	hdparm \
	helix \
	hexedit \
	htop \
	iotop-c \
	irqbalance \
	jq \
	just \
	kernel-tools \
	lm_sensors \
	lshw \
	nicstat \
	numactl \
	oddjob-mkhomedir \
	powerstat \
	powertop \
	pv \
	ripgrep \
	setools-console \
	setroubleshoot-plugins \
	setroubleshoot-server \
	smartmontools \
	sysprof-cli \
	sysstat \
	tiptop \
	trace-cmd \
	tuned \
	util-linux-script \
	zoxide \
	zstd

terra_install_isolated topgrade
