#!/usr/bin/bash

set -eoux pipefail

dnf5 install -y \
	chrony \
	cloud-init \
	cloud-utils-growpart \
	e2fsprogs \
	git \
	openssh-server \
	qemu-guest-agent \
	sudo \
	systemd-resolved
