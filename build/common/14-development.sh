#!/usr/bin/bash

set -eoux pipefail

dnf5 install -y \
	ccache \
	debugedit \
	dwz \
	elfutils \
	gcc-c++ \
	gdb-minimal \
	git-lfs \
	git-subtree \
	patch \
	python3-pip
