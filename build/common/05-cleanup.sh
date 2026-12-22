#!/usr/bin/bash

set -eoux pipefail

dnf5 install -y dnf5-plugins

# Keep downloaded packages in the /var/cache build cache mount; 90-cleanup.sh unsets it
dnf5 config-manager setopt keepcache=1

dnf5 remove -y \
	fedora-third-party \
	fedora-workstation-repositories
