#!/usr/bin/bash

set -eoux pipefail

cp -R /ctx/system/common/. /

systemctl enable brew-setup.service
systemctl enable bootc-update-ca-trust.service
systemctl enable bootc-update-crypto-policies.service
systemctl enable fstrim.timer
# topgrade: single user-side run; bootc upgrade allowed passwordless via sudoers
systemctl --global enable topgrade.timer
