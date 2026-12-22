#!/usr/bin/bash

set -eoux pipefail

dnf5 install -y \
	davfs2 \
	dhcpcd \
	firewall-config \
	iwd \
	mobile-broadband-provider-info \
	NetworkManager-openconnect \
	NetworkManager-openvpn \
	NetworkManager-ppp \
	NetworkManager-ssh \
	NetworkManager-team \
	nm-connection-editor \
	samba \
	samba-common-tools \
	samba-dcerpc \
	samba-ldb-ldap-modules \
	samba-libs \
	samba-winbind \
	samba-winbind-clients \
	samba-winbind-modules \
	usbip

# sshd is off by default on desktop; open the port per session with firewall-cmd --add-service=ssh
sed -i '/<service name="ssh"\/>/d' /usr/lib/firewalld/zones/public.xml
