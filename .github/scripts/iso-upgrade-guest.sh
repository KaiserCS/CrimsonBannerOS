#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Never run on the runner or install this in the distributed ISO.
set -euo pipefail
[[ $0 == /opt/upgrade/check && $(findmnt -nro FSTYPE -M /) == ext4 ]]
cd /opt/upgrade
[[ $(findmnt -nro SOURCE -M /) =~ ^/dev/vda[0-9]+$ && -f ci.gpg ]]
exec >/dev/ttyS0 2>&1
trap 'echo "Upgrade check failed at line $LINENO ($?)" > /dev/ttyS0' ERR
channel=$(cat stage)
packages=(crimson-banner crimson-banner-shell crimson-banner-greeter redstar-comp crimson-online)
verify() {
  local want name installed
  want=$(cat "$1.version")
  for name in "${packages[@]}"; do
    installed=$(pacman -Q "$name")
    echo "$installed"
    [[ $installed == "$name $want-"* ]]
  done
}
case $channel in
  previous)
    pacman-key --add ci.gpg
    pacman-key --lsign-key "$(cat fingerprint)"
    flags=-Syyuu ;;
  candidate)
    verify previous
    flags=-Syyu ;;
  *) exit 1 ;;
esac
cat > pacman.conf <<CONF
[options]
Architecture = auto
CacheDir = /opt/upgrade/cache
SigLevel = Required TrustedOnly
[crimson-banner]
Server = file:///opt/upgrade/$channel
CONF
mkdir -p cache
pacman --config "$PWD/pacman.conf" "$flags" --noconfirm "${packages[@]}"
verify "$channel"
pacman -Qk "${packages[@]}"
sync
echo "CRIMSON_UPGRADE_OK $channel"
