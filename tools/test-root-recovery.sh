#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Exercise layout checks and history preservation on an ordinary directory.
set -euo pipefail
tool="$PWD/iso/profile/airootfs/usr/local/bin/crimson-restore-btrfs"
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
top=$t/root
snap=$top/@/.snapshots/1/snapshot
mkdir -p "$top"/{@home,@cache,@log} "$snap"/{etc/mkinitcpio.conf.d,boot/grub,var/lib/pacman} "$t/bin"
cat > "$t/fstab" <<'FSTAB'
UUID=fixture / btrfs subvol=/@,defaults 0 0
UUID=fixture /home btrfs defaults,subvol=@home 0 0
UUID=fixture /var/cache btrfs subvol=/@cache 0 0
UUID=fixture /var/log btrfs subvol=/@log 0 0
UUID=efi /boot/efi vfat defaults 0 2
FSTAB
cp "$t/fstab" "$snap/etc/fstab"
echo hooks > "$snap/etc/mkinitcpio.conf.d/crimson-recovery.conf"
echo linux > "$snap/boot/grub/grub.cfg"
echo kernel > "$snap/boot/vmlinuz-linux"
echo initrd > "$snap/boot/initramfs-linux.img"
touch "$snap/var/lib/pacman/db.lck"
echo before > "$snap/test"
echo after > "$top/@/test"
echo latest > "$top/@home/personal"
cat > "$t/bin/findmnt" <<'SH'
#!/bin/sh
case "$*" in
  *FSROOT*) echo 'btrfs /' ;;
  *) echo fixture ;;
esac
SH
cat > "$t/bin/btrfs" <<'SH'
#!/bin/sh
case "$1 $2" in
  'subvolume show') test -d "$3" ;;
  'property get') echo "ro=${READ_ONLY:-true}" ;;
  'subvolume snapshot') cp -a "$3" "$4" ;;
  *) exit 1 ;;
esac
SH
cat > "$t/bin/mv" <<'PY'
#!/usr/bin/env python3
import os, sys
src, dst = sys.argv[-2:]
if os.getenv('FAIL_RENAME') == dst:
    sys.exit(1)
if '--exchange' in sys.argv:
    if os.getenv('FAIL_SWAP'):
        sys.exit(1)
    os.rename(src, 'intermediate')
    os.rename(dst, src)
    os.rename('intermediate', dst)
else:
    os.rename(src, dst)
PY
chmod +x "$t/bin/"*
export PATH="$t/bin:$PATH"
if "$tool" --restore "$top" 2 2>/dev/null; then exit 1; fi
# Bad inputs must leave no staged root and no change to the installed files.
refuse() {
  for mode in --restore --check; do
    if "$tool" "$mode" "$top" 1 >"$t/log" 2>&1; then echo "Accepted $1 ($mode)" >&2; exit 1; fi
    grep -Fq "Recovery stopped:" "$t/log"
    test ! -e "$top/@restore-1"
    test ! -e "$top/@failed-1"
    test -d "$snap"
    test "$(cat "$top/@/test")" = after
    test "$(cat "$top/@home/personal")" = latest
  done
}
: > "$snap/boot/vmlinuz-linux"
refuse "empty kernel"
echo kernel > "$snap/boot/vmlinuz-linux"
mv "$snap/boot/initramfs-linux.img" "$t/initrd"
ln -s "$t/initrd" "$snap/boot/initramfs-linux.img"
refuse "linked initramfs"
unlink "$snap/boot/initramfs-linux.img"
mv "$t/initrd" "$snap/boot/initramfs-linux.img"
for change in '/home/d' 's/@home/@cache/' 's/fixture/other/' 's/defaults,subvol/noauto,subvol/' 's/@home/@home,subvol=@/'; do
  sed "$change" "$t/fstab" > "$snap/etc/fstab"
  refuse "$change"
done
for extra in 'UUID=other /boot ext4 defaults 0 2' 'UUID=fixture / btrfs subvol=@ 0 0'; do
  cat "$t/fstab" > "$snap/etc/fstab"
  echo "$extra" >> "$snap/etc/fstab"
  refuse "$extra"
done
cp "$t/fstab" "$snap/etc/fstab"
echo occupied > "$snap/var/lib/pacman/db.lck"
refuse "unexpected package lock"
: > "$snap/var/lib/pacman/db.lck"
mkdir -p "$snap/.snapshots"
touch "$snap/.snapshots/keep"
refuse "occupied history path"
unlink "$snap/.snapshots/keep"
READ_ONLY=false refuse "writable snapshot"
"$tool" --check "$top" 1
test ! -e "$top/@restore-1"
test -f "$snap/var/lib/pacman/db.lck"
test "$(cat "$top/@/test")" = after
if FAIL_SWAP=1 "$tool" --restore "$top" 1 2>/dev/null; then exit 1; fi
test -d "$snap" && test "$(cat "$top/@/test")" = after || exit 1
mv "$top/@restore-1" "$t/retained"
# Preserve both roots and report the history location even if a second
# rename fails during recovery, or the final rename fails after the swap.
cp -a "$top" "$t/undo"
if FAIL_SWAP=1 FAIL_RENAME=@/.snapshots "$tool" --restore "$t/undo" 1 2>"$t/error"; then exit 1; fi
grep -Fq "history is in @restore-1/.snapshots" "$t/error"
test -f "$t/undo/@restore-1/.snapshots/1/snapshot/test"
test "$(cat "$t/undo/@/test")" = after
cp -a "$top" "$t/final"
if FAIL_RENAME=@failed-1 "$tool" --restore "$t/final" 1 2>"$t/error"; then exit 1; fi
grep -Fq "previous root remains at @restore-1" "$t/error"
test -f "$t/final/@/.snapshots/1/snapshot/test"
test "$(cat "$t/final/@/test")" = before
test "$(cat "$t/final/@restore-1/test")" = after
"$tool" --restore "$top" 1
test "$(cat "$top/@home/personal")" = latest
test -f "$snap/var/lib/pacman/db.lck"
test ! -e "$top/@/var/lib/pacman/db.lck"
test "$(cat "$top/@/test")" = before
test "$(cat "$top/@failed-1/test")" = after
if "$tool" --restore "$top" 1 2>/dev/null; then exit 1; fi
echo "Offline root recovery checks passed"

# Drive the actual pre-transaction hook with a disposable Snapper tree and
# generated GRUB menu. Redirect the absolute system paths in the test copy.
hook=${tool%/*}/crimson-update-snapshot
os=$top/@
mkdir -p "$os/etc/grub.d"
# The hook expands $os when the test runs it.
# shellcheck disable=SC2016
sed -e 's|/etc/|"$os"/etc/|g' -e 's|/boot/grub/|"$os"/boot/grub/|g' \
    -e 's|=/[.]snapshots/|="$os"/.snapshots/|g' "$hook" > "$t/hook"
export os
printf '#!/bin/sh\necho btrfs\n' > "$t/bin/stat"
printf '#!/bin/sh\necho 1\n' > "$t/bin/snapper"
printf '#!/bin/sh\nexit 0\n' > "$t/bin/grub-script-check"
printf '#!/bin/sh\nexit 0\n' > "$os/etc/grub.d/41_snapshots-btrfs"
chmod +x "$t/bin/"* "$os/etc/grub.d/41_snapshots-btrfs"
echo 'source /boot/grub/grub-btrfs.cfg' > "$os/boot/grub/grub.cfg"
menu=$os/boot/grub/grub-btrfs.cfg
base=/@/.snapshots/1/snapshot
kernel="linux $base/boot/vmlinuz-linux root=UUID=fixture rootflags=subvol=$base"
initrd="initrd $base/boot/intel-ucode.img $base/boot/initramfs-linux.img"
reject_menu() {
  if sh "$t/hook" > "$t/log" 2>&1; then echo "Accepted $1" >&2; exit 1; fi
  grep -Fq 'Upgrade stopped' "$t/log"
}
printf '%s\n' "menuentry 'valid' {" "$kernel" "$initrd" '}' > "$menu"
sh "$t/hook"
printf '%s\n' "menuentry 'a' {" "$kernel" '}' "menuentry 'b' {" "$initrd" '}' > "$menu"
reject_menu "kernel and initrd in separate entries"
printf '%s\n' "menuentry 'a' {" "$kernel" "initrd $base/boot/intel-ucode.img /boot/initramfs-linux.img" '}' > "$menu"
reject_menu "microcode from the snapshot but initramfs from the current root"
printf '%s\n' "menuentry 'a' {" "$kernel" "${initrd//snapshots\/1/snapshots\/10}" '}' > "$menu"
reject_menu "another snapshot's initramfs"
printf '%s\n' "menuentry 'a' {" "$kernel,subvol=/@" "$initrd" '}' > "$menu"
reject_menu "conflicting root options"
printf '%s\n' "menuentry 'a' {" "$kernel" "$initrd" '}' > "$menu"
READ_ONLY=false reject_menu "writable snapshot"
echo '# source /boot/grub/grub-btrfs.cfg' > "$os/boot/grub/grub.cfg"
reject_menu "commented-out menu"
echo 'configfile "/boot/grub/grub-btrfs.cfg"' > "$os/boot/grub/grub.cfg"
: > "$snap/boot/initramfs-linux.img"
reject_menu "empty initramfs"
# Another installed kernel can provide a complete pair. Use the quoted
# paths and extra root options emitted by grub-btrfs.
echo kernel > "$snap/boot/vmlinuz-linux-t2"
echo initrd > "$snap/boot/initramfs-linux-t2.img"
cat > "$menu" <<MENU
menuentry 'T2' {
  linux "$base/boot/vmlinuz-linux-t2" root=UUID=fixture rootflags=compress=zstd,subvol="@/.snapshots/1/snapshot"
  initrd "$base/boot/initramfs-linux-t2.img"
}
MENU
sh "$t/hook"
# Separate /boot installations only get a root snapshot.
unlink "$os/etc/mkinitcpio.conf.d/crimson-recovery.conf"
unlink "$menu"
sh "$t/hook"
READ_ONLY=false reject_menu "writable root-only snapshot"
echo "Pre-upgrade snapshot checks passed"
