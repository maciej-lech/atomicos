#!/usr/bin/bash

set -eoux pipefail

# Create common accounts with pinned IDs before package installs so IDs do not drift
install -Dm0644 -t /usr/lib/sysusers.d /ctx/system/common/usr/lib/sysusers.d/00-atomicos-common-ids.conf
systemd-sysusers /usr/lib/sysusers.d/00-atomicos-common-ids.conf
