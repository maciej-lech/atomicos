#!/usr/bin/bash

set -eoux pipefail

FAILED=0
fail() {
	echo "Build failed: $*" >&2
	FAILED=1
}

for unit in \
	sshd.service \
	qemu-guest-agent.service \
	cloud-init-local.service \
	cloud-init-main.service \
	cloud-init-network.service \
	cloud-config.service \
	cloud-final.service \
	atomicos-enforce-sigpolicy.service \
	atomicos-user-linger.service; do
	if ! systemctl is-enabled --quiet "$unit"; then
		fail "$unit is not enabled"
	fi
done

if ! grep -q '<service name="ssh"/>' /usr/lib/firewalld/zones/public.xml; then
	fail "ssh service is not allowed in firewalld public zone"
fi

if ! rpm -q --quiet cloud-init cloud-utils-growpart qemu-guest-agent; then
	fail "required server guest/provisioning packages are missing"
fi

if [[ ! -L /usr/lib/systemd/system/local-fs.target.wants/bootc-generic-growpart.service || ! -x /usr/bin/growpart ]]; then
	fail "first-boot root growpart (bootc-generic-growpart.service + /usr/bin/growpart) is not active"
fi

for forbidden in flatpak greetd niri gtk4 pipewire; do
	if rpm -q --quiet "$forbidden"; then
		fail "desktop package ${forbidden} must not be installed on server"
	fi
done

if ((FAILED)); then
	exit 1
fi
