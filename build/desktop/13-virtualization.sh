#!/usr/bin/bash

set -eoux pipefail

dnf5 install -y \
	crun-krun \
	distrobox \
	edk2-ovmf \
	incus \
	incus-agent \
	libvirt \
	libvirt-dbus \
	libvirt-nss \
	lxc \
	podman-machine \
	qemu \
	qemu-user-binfmt \
	qemu-user-static \
	swtpm \
	swtpm-tools \
	virt-install \
	virt-manager \
	virt-v2v \
	virt-viewer
