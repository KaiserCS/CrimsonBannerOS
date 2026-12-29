#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Attached as a read-only second disk only in the offline QEMU test.
set -euo pipefail
[[ $0 == /dev/vdb && -b /dev/vdb && $(blockdev --getro /dev/vdb) == 1 ]]
exec >/dev/ttyS0 2>&1
trap 'echo "Live restore failed at line $LINENO (status $?)"' ERR
[[ $device =~ ^/dev/vda[0-9]+$ && -b $device ]]
[[ $(blkid -s TYPE -o value "$device") == "$fs" ]]
[[ $(blkid -s UUID -o value "$device") == "$uuid" ]]
mkdir /mnt/test-root
root=/mnt/test-root
case $fs in
  btrfs)
    mount -t btrfs -o ro,rescue=nologreplay,subvolid=5 "$device" "$root"
    findmnt -nro VFS-OPTIONS -M "$root" | grep -Eq "(^|,)ro(,|$)"
    test "$(cat "$root/@/usr/share/crimson-snapshot-test")" = 2
    snapshots=("$root"/@/.snapshots/[0-9]*/snapshot)
    test "${#snapshots[@]}" = 1
    id=$(basename "$(dirname "${snapshots[0]}")")
    crimson-restore-btrfs --check "$root" "$id"
    test ! -e "$root/@restore-$id"
    test "$(cat "$root/@home/tester/after-upgrade")" = keep-me
    umount "$root"
    mount -t btrfs -o subvolid=5 "$device" "$root"
    crimson-restore-btrfs --restore "$root" "$id"
    test "$(cat "$root/@failed-$id/usr/share/crimson-snapshot-test")" = 2
    test "$(cat "$root/@/usr/share/crimson-snapshot-test")" = 1
    btrfs property get -ts "$root/@" ro | grep -Fx ro=false
    btrfs property get -ts "$root/@/.snapshots/$id/snapshot" ro | grep -Fx ro=true
    umount "$root"
    ;;
  ext4)
    mount "$device" "$root"
    test "$(cat "$root/usr/share/crimson-snapshot-test")" = 2
    snapshots=("$root"/timeshift/snapshots/*/localhost)
    test "${#snapshots[@]}" = 1
    id=$(basename "$(dirname "${snapshots[0]}")")
    [[ $id =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}$ ]]
    mkdir -p /etc/timeshift
    cp "$root/etc/timeshift/timeshift.json" /etc/timeshift/
    umount "$root"
    timeshift --restore --rsync --snapshot "$id" --snapshot-device "$device" \
      --target "$device" --skip-grub --scripted --yes >/run/restore.log 2>&1 ||
      { tail -60 /run/restore.log; exit 1; }
    tail -12 /run/restore.log
    ;;
  *) exit 1 ;;
esac
sync
echo "CRIMSON_LIVE_RESTORE_OK $fs"
exit 0
