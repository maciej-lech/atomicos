#!/usr/bin/bash

set -eoux pipefail

systemctl disable dnf-makecache.timer
