#!/usr/bin/bash

set -eoux pipefail

dnf5 install -y \
	flatpak-builder \
	git-credential-libsecret \
	git-svn \
	osbuild \
	osbuild-selinux \
	subversion
