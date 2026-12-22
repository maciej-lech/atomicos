#!/usr/bin/bash

set -eoux pipefail

systemctl disable rpm-ostreed-automatic.timer
systemctl mask flatpak-add-fedora-repos.service
systemctl disable rpm-ostree-countme.timer
systemctl mask rpm-ostree-countme.timer rpm-ostree-countme.service
systemctl disable sshd.service sshd.socket
systemctl disable iscsid.socket iscsiuio.socket iscsi-starter.service iscsi-onboot.service
systemctl disable sssd-kcm.socket sssd-kcm.service
systemctl mask sssd-kcm.socket sssd-kcm.service
systemctl disable uresourced.service
systemctl mask uresourced.service
systemctl --global mask uresourced.service

# Font caches embed directory mtimes (ostree zeroes them at deploy time anyway)
for dir in /usr/share/fonts /usr/share/X11/fonts; do
	[[ -d "$dir" ]] && find "$dir" -type d -exec touch -h -d @0 {} +
done
fc-cache -sf
