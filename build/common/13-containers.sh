#!/usr/bin/bash

set -eoux pipefail

# shellcheck source=/dev/null
source /ctx/build/repo-helpers.sh

dnf5 install -y \
	podman \
	podman-compose \
	podman-tui \
	udica

systemctl enable podman.socket

dnf_repo_install_isolated https://download.docker.com/linux/fedora/docker-ce.repo \
	--enablerepo=docker-ce-stable \
	containerd.io \
	docker-buildx-plugin \
	docker-ce \
	docker-ce-cli \
	docker-compose-plugin \
	docker-model-plugin

systemctl enable docker.socket
