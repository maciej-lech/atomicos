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
	cloud-final.service \
	atomicos-user-linger.service; do
	if ! systemctl is-enabled --quiet "$unit"; then
		fail "$unit is not enabled"
	fi
done

if systemctl is-enabled --quiet bootc-fetch-apply-updates.timer; then
	fail "bootc-fetch-apply-updates.timer must be disabled on server (topgrade owns updates)"
fi

if ! grep -q '^enforce-container-sigpolicy = true$' /usr/lib/bootc/install/00-atomicos.toml; then
	fail "/usr/lib/bootc/install/00-atomicos.toml lacks enforce-container-sigpolicy = true"
fi

if ! grep -q '^type = "ext4"$' /usr/lib/bootc/install/00-atomicos.toml; then
	fail "/usr/lib/bootc/install/00-atomicos.toml lacks ext4 root filesystem type"
fi

if ! grep -q '<service name="ssh"/>' /usr/lib/firewalld/zones/public.xml; then
	fail "ssh service is not allowed in firewalld public zone"
fi

if ! rpm -q --quiet cloud-init cloud-utils-growpart qemu-guest-agent; then
	fail "required server guest/provisioning packages are missing"
fi

if [[ ! -L /usr/lib/systemd/system/local-fs.target.wants/bootc-generic-growpart.service || ! -x /usr/bin/growpart ]]; then
	fail "first-boot root growpart (bootc-generic-growpart.service + /usr/bin/growpart) is not active"
fi

# Verify Proxmox's default package_upgrade: true will not invoke dnf on bootc
if ! grep -q '^cloud_final_modules:' /etc/cloud/cloud.cfg.d/90-atomicos.cfg ||
	grep -q 'package_update_upgrade_install' < <(grep -v '^[[:space:]]*#' /etc/cloud/cloud.cfg.d/90-atomicos.cfg); then
	fail "90-atomicos.cfg must override cloud_final_modules without package_update_upgrade_install"
fi

# Verify no ordering cycle drops atomicos-user-linger.service
verify_linger=$(systemd-analyze verify --recursive-errors=no atomicos-user-linger.service 2>&1 || true)
if grep -qi 'ordering cycle' <<<"$verify_linger"; then
	echo "$verify_linger" >&2
	fail "atomicos-user-linger.service has a systemd ordering cycle"
fi

for forbidden in flatpak greetd niri gtk4 pipewire; do
	if rpm -q --quiet "$forbidden"; then
		fail "desktop package ${forbidden} must not be installed on server"
	fi
done

if ((FAILED)); then
	exit 1
fi
