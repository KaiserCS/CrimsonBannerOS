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
echo "UUID=fixture / btrfs subvol=/@,defaults 0 0" > "$snap/etc/fstab"
echo hooks > "$snap/etc/mkinitcpio.conf.d/crimson-recovery.conf"
echo linux > "$snap/boot/grub/grub.cfg"
touch "$snap"/boot/{vmlinuz-linux,initramfs-linux.img} "$snap/var/lib/pacman/db.lck"
echo before > "$snap/test"
echo after > "$top/@/test"
touch "$top/@home/personal"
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
  'property get') echo ro=true ;;
  'subvolume snapshot') cp -a "$3" "$4" ;;
  *) exit 1 ;;
esac
SH
cat > "$t/bin/mv" <<'PY'
#!/usr/bin/env python3
import os, sys
src, dst = sys.argv[-2:]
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
if FAIL_SWAP=1 "$tool" --restore "$top" 1 2>/dev/null; then exit 1; fi
test -d "$snap" && test "$(cat "$top/@/test")" = after || exit 1
mv "$top/@restore-1" "$t/retained"
"$tool" --restore "$top" 1
test -f "$top/@home/personal"
test -f "$snap/var/lib/pacman/db.lck"
test ! -e "$top/@/var/lib/pacman/db.lck"
test "$(cat "$top/@/test")" = before
test "$(cat "$top/@failed-1/test")" = after
if "$tool" --restore "$top" 1 2>/dev/null; then exit 1; fi
echo "Offline root recovery checks passed"
