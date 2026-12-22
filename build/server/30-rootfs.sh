#!/usr/bin/bash

set -eoux pipefail

cp -R /ctx/system/server/. /

systemctl enable \
	sshd.service \
	qemu-guest-agent.service \
	cloud-init-local.service \
	cloud-init-main.service \
	cloud-init-network.service \
	cloud-config.service \
	cloud-final.service \
	atomicos-enforce-sigpolicy.service \
	atomicos-user-linger.service
