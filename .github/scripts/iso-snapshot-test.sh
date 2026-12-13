#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Run in a private mount namespace on the disposable installed disk before boot.
set -euo pipefail
root=${1:?installed root}
mountpoint -q "$root"
[[ $root != / && -f "$root/etc/pacman.d/hooks/00-crimson-update-snapshot.hook" ]]
mount -o subvol=@home "$2" "$root/home"
test -d "$root/home/tester"
mount -t proc proc "$root/proc"
mount --bind /sys "$root/sys"
mount --bind /dev "$root/dev"
mount -t tmpfs tmpfs "$root/run"
mount -t tmpfs tmpfs "$root/tmp"
# Only the snapshot keeps this probe. A normal boot must never satisfy it.
units="$root/etc/systemd/system"
cat > "$units/crimson-recovery-test.service" <<'UNIT'
[Service]
Type=oneshot
ExecStart=/bin/sh -ec 'test "$(cat /usr/share/crimson-snapshot-test)" = 1 && test "$(findmnt -nro FSTYPE -M /)" = overlay && touch /etc/test-overlay && echo CRIMSON_RECOVERY_OK > /dev/ttyS0'
UNIT
mkdir -p "$units/multi-user.target.wants"
ln -s ../crimson-recovery-test.service "$units/multi-user.target.wants/crimson-recovery-test.service"
# Exercise libalpm's real upgrade trigger with two tiny local packages.
for v in 1 2; do
  dir="$root/tmp/build-$v"
  mkdir -p "$dir/usr/share"
  printf 'pkgname = crimson-snapshot-test\npkgver = %s-1\narch = any\nsize = 2\npkgdesc = CI fixture\n' "$v" > "$dir/.PKGINFO"
  echo "$v" > "$dir/usr/share/crimson-snapshot-test"
  tar -C "$dir" -cf "$root/tmp/test-$v.pkg.tar" .PKGINFO usr/share/crimson-snapshot-test
  chroot "$root" pacman -U --noconfirm "/tmp/test-$v.pkg.tar"
done
test "$(cat "$root/usr/share/crimson-snapshot-test")" = 2
snapshots=("$root"/.snapshots/[0-9]*/snapshot)
test "${#snapshots[@]}" = 1
snap=${snapshots[0]}
test "$(cat "$snap/usr/share/crimson-snapshot-test")" = 1
btrfs property get -ts "$snap" ro | grep -Fx ro=true
test ! -e "$snap/home/tester"
rm "$units/multi-user.target.wants/crimson-recovery-test.service" "$units/crimson-recovery-test.service"
grep -F 'Crimson Banner OS snapshots (temporary system)' "$root/boot/grub/grub.cfg"
test -s "$root/boot/grub/grub-btrfs.cfg"
chroot "$root" pacman -R --noconfirm crimson-snapshot-test
echo "The upgrade preserved the previous system in a read-only snapshot."
