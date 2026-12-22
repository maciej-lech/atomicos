#!/usr/bin/bash

set -eoux pipefail

cp -R /ctx/system/server/. /

# Apply enable/disable state from 80-atomicos-server.preset as single source of truth
mapfile -t units < <(awk '/^(enable|disable)[[:space:]]+/ { print $2 }' /usr/lib/systemd/system-preset/80-atomicos-server.preset)
systemctl preset "${units[@]}"
