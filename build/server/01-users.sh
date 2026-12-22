#!/usr/bin/bash

set -eoux pipefail

install -Dm0644 -t /usr/lib/sysusers.d /ctx/system/server/usr/lib/sysusers.d/00-atomicos-server-ids.conf
systemd-sysusers /usr/lib/sysusers.d/00-atomicos-server-ids.conf
