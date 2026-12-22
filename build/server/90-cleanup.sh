#!/usr/bin/bash

set -eoux pipefail

systemctl disable \
	bootc-fetch-apply-updates.timer \
	dnf-makecache.timer
