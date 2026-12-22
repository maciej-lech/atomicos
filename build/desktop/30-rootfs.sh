#!/usr/bin/bash

set -eoux pipefail

cp -R /ctx/system/desktop/. /

# Combine common CLI Brewfile with desktop-only casks and flatpaks
cat /usr/share/atomicos/Brewfile.desktop >>/usr/share/atomicos/Brewfile
rm -f /usr/share/atomicos/Brewfile.desktop

glib-compile-schemas /usr/share/glib-2.0/schemas

systemctl enable flatpak-add-flathub-repos.service
systemctl enable flatpak-nuke-fedora.service
systemctl enable fwupd-refresh.timer
systemctl enable incus-workaround.service
systemctl enable libvirt-workaround.service
systemctl --global enable dfiles.service
systemctl --global enable gcr-ssh-agent.socket
# dux-search ships no preset; DMS launcher file search needs the index
systemctl --global enable dsearch.service
systemctl --global enable udiskie.service
