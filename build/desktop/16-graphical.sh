#!/usr/bin/bash

set -eoux pipefail

# shellcheck source=/dev/null
source /ctx/build/repo-helpers.sh

dnf5 install -y \
	accountsservice \
	adw-gtk3-theme \
	adwaita-cursor-theme \
	adwaita-icon-theme \
	adwaita-icon-theme-legacy \
	cliphist \
	foot \
	gcr \
	hicolor-icon-theme \
	kf6-kimageformats \
	libadwaita \
	libappindicator-gtk3 \
	libayatana-appindicator-gtk3 \
	libportal \
	libportal-gtk4 \
	nautilus \
	oo7-daemon \
	oo7-portal \
	pam_oo7 \
	pinentry-gnome3 \
	qadwaitadecorations-qt5 \
	qt6-qtimageformats \
	qt6ct \
	sound-theme-freedesktop \
	udiskie \
	waypipe \
	wl-mirror \
	wtype \
	xdg-desktop-portal-gnome \
	xdg-desktop-portal-gtk \
	xdg-desktop-portal-wlr \
	xdg-native-messaging-proxy \
	xdg-terminal-exec \
	xdg-user-dirs

# Weak deps (alacritty, fuzzel, waybar, swaylock) duplicate what DMS provides;
# gnome-keyring would compete with oo7-daemon for org.freedesktop.secrets
# Patched niri from maciej-lech/packages (outputs stay lit at the greeter to session handoff);
# a newer Fedora niri fails the build until the patch is rebased
copr_install_isolated "maciej-lech/atomicos" --setopt=install_weak_deps=False niri
assert_from_repo "copr:copr.fedorainfracloud.org:maciej-lech:atomicos" niri
copr_install_isolated "maciej-lech/atomicos" orca-ide zeron

copr_install_isolated "scottames/ghostty" ghostty
terra_install_isolated handy satty t3code

copr_install_isolated "duxlabs/dms-git" \
	--enablerepo="coprdep:copr.fedorainfracloud.org:duxlabs:dux-repo" \
	dms dux-files dux-gop dux-greeter
systemctl enable greetd.service

# Both nautilus and dux-files ship a D-Bus activation file for
# org.freedesktop.FileManager1; keep only the dux-files one.
rm /usr/share/dbus-1/services/org.freedesktop.FileManager1.service
