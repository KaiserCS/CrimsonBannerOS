#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Only the disposable, installed QEMU disk. Never run the guest's package
# manager or Timeshift on the runner. Each stage is separated by a VM boot.
set -euo pipefail
root=${1:?installed root}
fs=${2:?filesystem}
stage=${3:?stage}
[[ $root == /tmp/*/root && ! -L $root && $(realpath "$root") == "$root" ]]
[[ $(findmnt -nro SOURCE -M "$root") == /dev/loop*p[0-9]* ]]
[[ $(findmnt -nro FSTYPE -M "$root") == "$fs" && -f "$root/etc/greetd/config.toml" ]]
[[ $fs == ext4 || $fs == btrfs ]]
fixture=usr/share/crimson-snapshot-test
db=var/lib/pacman/local
if [[ $stage == prepare ]]; then
  mkdir "$root/opt/recovery-test"
  for v in 1 2; do
    dir="$root/opt/recovery-test/build-$v"
    mkdir -p "$dir/usr/share"
    printf 'pkgname = crimson-snapshot-test\npkgver = %s-1\narch = any\nsize = 2\npkgdesc = CI fixture\n' "$v" > "$dir/.PKGINFO"
    echo "$v" > "$dir/$fixture"
    tar -C "$dir" -cf "$root/opt/recovery-test/$v.pkg.tar" .PKGINFO "$fixture"
  done
  mkdir -p "$root/etc/systemd/system/greetd.service.d"
  # serial-getty uses TTYVHangup=yes. If it starts during a long Timeshift
  # copy, writes to the recovery check's open ttyS0 fail with EIO. Reserve
  # that console for the test only on this disposable recovery disk.
  ln -s /dev/null "$root/etc/systemd/system/serial-getty@ttyS0.service"
  cat > "$root/etc/systemd/system/recovery-failure.service" <<'UNIT'
[Service]
Type=oneshot
ExecStart=/bin/sh -ec 'systemctl is-failed --quiet greetd.service && echo CRIMSON_GREETD_FAILED > /dev/ttyS0'
UNIT
  cat > "$root/etc/systemd/system/greetd.service.d/recovery-test.conf" <<'UNIT'
[Unit]
OnFailure=recovery-failure.service
[Service]
TimeoutStartSec=20min
Restart=no
ExecStartPre=/bin/bash /opt/recovery-test/check
UNIT
  install -m644 "$(dirname "$0")/iso-recovery-guest.sh" "$root/opt/recovery-test/check"
  exit 0
fi

test "$(cat "$root/$fixture")" = 2
test -d "$root/$db/crimson-snapshot-test-2-1"
if [[ $fs == btrfs ]]; then
  snapshots=("$root"/.snapshots/[0-9]*/snapshot)
  btrfs property get -ts "${snapshots[0]}" ro | grep -Fx ro=true
  grep -F 'Crimson Banner OS snapshots (temporary system)' "$root/boot/grub/grub.cfg"
  test -s "$root/boot/grub/grub-btrfs.cfg"
else
  snapshots=("$root"/timeshift/snapshots/*/localhost)
  test ! -e "${snapshots[0]}/var/lib/pacman/db.lck"
fi
test "${#snapshots[@]}" = 1
snap=${snapshots[0]}
test "$(cat "$snap/$fixture")" = 1
record="$snap/$db/crimson-snapshot-test-1-1"
test -f "$record/files"
awk '/^%NAME%$/ {getline; name=$0} /^%VERSION%$/ {getline; version=$0}
     END {exit !(name=="crimson-snapshot-test" && version=="1-1")}' "$record/desc"
test ! -e "$snap/home/tester/after-upgrade"
test ! -e "$snap/home/tester/.crimson-before-update"
if [[ $stage == inspect ]]; then exit 0; fi
[[ $stage == restore ]]
# Restore only the fixture's complete payload and package record. This is
# deliberately scoped to the test package, never a general-purpose restore.
mv "$root/$db/crimson-snapshot-test-2-1" "$root/opt/recovery-test/failed-record"
cp -a "$record" "$root/$db/"
cp -a "$snap/$fixture" "$root/$fixture"
