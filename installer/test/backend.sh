#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The installer's root half (crimson-install-system) on a real disk: a loop device on a file, as root. For each file
# system it partitions, formats, mounts and copies a small stand-in system, writes fstab and stops there (the steps
# after it run inside a real Crimson Banner OS, which only the ISO's install test has). Then it checks what's on the
# disk: the partitions, the subvolumes, fstab against the UUIDs, the copied files. It also checks what it refuses.
#   sudo installer/test/backend.sh          (needs losetup, sgdisk, mkfs.fat, mkfs.btrfs, mkfs.ext4, mkfs.xfs, rsync)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BACKEND="$HERE/../crimson-install-system"
[ "$(id -u)" = 0 ] || { echo "skipped: needs root (loop devices)"; exit 77; }
for t in losetup sfdisk sgdisk mkfs.fat mkfs.btrfs mkfs.ext4 mkfs.xfs rsync wipefs blkid; do
  command -v "$t" >/dev/null || { echo "skipped: no $t"; exit 77; }
done
W="$(mktemp -d)"
LOOP=""
trap '[ -n "$LOOP" ] && losetup -d "$LOOP" 2>/dev/null; umount -R "$W/m" 2>/dev/null; rm -rf "$W"' EXIT
fails=0
ok() { echo "ok   $*"; }
bad() { echo "FAIL $*"; fails=$((fails + 1)); }
check() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }

# a stand-in for the live system: a few files, a zone, a link and a file only root may read
SRC="$W/src"
mkdir -p "$SRC/usr/bin" "$SRC/usr/share/zoneinfo/America" "$SRC/etc" "$SRC/home/liveuser" "$SRC/boot"
echo "#!/bin/sh" > "$SRC/usr/bin/hello"; chmod 755 "$SRC/usr/bin/hello"
echo TZif > "$SRC/usr/share/zoneinfo/America/Chicago"
echo "#en_US.UTF-8 UTF-8" > "$SRC/etc/locale.gen"
ln -s ../usr/bin/hello "$SRC/etc/hello-link"
echo secret > "$SRC/etc/shadow"; chmod 600 "$SRC/etc/shadow"
printf 'KERNEL="linux"\nKERNEL_PARAMS=""\nSERVICES="NetworkManager"\n' > "$W/install.conf"

plan() {   # plan FS: what the window would send
  printf 'sequence=%s\n' "$(cat "/sys/class/block/$(basename "$LOOP")/diskseq")"
  printf 'layout=%s\n' "${2:-erase}"
  printf 'disk=%s\nfs=%s\nfullname=Test Person\nuser=tester\npassword=a b=c\nhostname=test-box\nkeyboard=us\ntimezone=America/Chicago\nlocale=en_US.UTF-8\n' "$LOOP" "$1"
}
# a kernel without FAT (a container's) can't mount the EFI partition: everything else is still tested
NO_ESP=0
grep -qw vfat /proc/filesystems || modprobe -q vfat 2>/dev/null || { NO_ESP=1; echo "(this kernel can't mount FAT: the EFI partition is made, not mounted)"; }
install_() {   # install_ STOP-AFTER: runs the backend with the plan on standard input; its messages in $W/out
  CRIMSON_INSTALL_NO_ESP_MOUNT=$NO_ESP CRIMSON_INSTALL_SOURCE="$SRC" CRIMSON_INSTALL_CONF="$W/install.conf" CRIMSON_INSTALL_LOG="$W/log" \
  CRIMSON_INSTALL_MIN_GIB=2 CRIMSON_INSTALL_STOP_AFTER="$1" "$BACKEND" > "$W/out"
}
newdisk() {   # a fresh 3 GiB disk
  [ -n "$LOOP" ] && losetup -d "$LOOP"
  rm -f "$W/disk.img"; truncate -s "${1:-3G}" "$W/disk.img"
  LOOP="$(losetup -fP --show "$W/disk.img")" || { echo "skipped: no loop device"; exit 77; }
}
p() { echo "${LOOP}p$1"; }

for fs in btrfs ext4 xfs; do
  echo "== $fs"
  newdisk
  : > "$W/log"
  plan "$fs" | install_ fstab
  code=$?
  cp "$W/log" "$W/log-$fs"
  check "$fs: finished" [ "$code" = 0 ]
  check "$fs: said done, nothing went wrong" sh -c "tail -n1 '$W/out' | grep -qx done && ! grep -q '^error' '$W/out'"
  check "$fs: said each step in order" sh -c "grep '^step' '$W/out' | awk '{print \$3}' | tr '\n' ' ' | grep -qx 'checks partition format mount copy system fstab '"
  check "$fs: said how far it got" sh -c "grep -q '^progress 73$' '$W/out'"
  check "$fs: the password isn't in the log" sh -c "! grep -q 'a b=c' '$W/log'"
  # the partitions: BIOS boot, EFI, the system (3 GiB: too small for swap)
  table="$(sgdisk -p "$LOOP")"
  check "$fs: a BIOS boot partition" grep -q "EF02" <<<"$table"
  check "$fs: an EFI partition" grep -q "EF00" <<<"$table"
  check "$fs: the system's partition" grep -q "Crimson Banner OS" <<<"$table"
  check "$fs: no swap on a small disk" sh -c "! grep -q 8200 <<'EOF'
$table
EOF"
  [ -b "$(p 3)" ] || { IFS=: read -r a b < "/sys/class/block/$(basename "$(p 3)")/dev"; mknod "$(p 3)" b "$a" "$b"; }
  check "$fs: the system's partition is $fs" [ "$(blkid -s TYPE -o value "$(p 3)")" = "$fs" ]
  check "$fs: the EFI partition is FAT" [ "$(blkid -s TYPE -o value "$(p 2)")" = vfat ]
  mkdir -p "$W/m"
  if [ "$fs" = btrfs ]; then
    mount "$(p 3)" "$W/m"
    subs="$(btrfs subvolume list "$W/m" | awk '{print $NF}' | sort | tr '\n' ' ')"
    check "btrfs: subvolumes @ @cache @home @log" [ "$subs" = "@ @cache @home @log " ]
    root="$W/m/@"
  else
    mount "$(p 3)" "$W/m"; root="$W/m"
  fi
  check "$fs: the system was copied" [ -x "$root/usr/bin/hello" ]
  check "$fs: links kept" [ "$(readlink "$root/etc/hello-link")" = ../usr/bin/hello ]
  check "$fs: permissions kept" [ "$(stat -c %a "$root/etc/shadow")" = 600 ]
  ru="$(blkid -s UUID -o value "$(p 3)")"; eu="$(blkid -s UUID -o value "$(p 2)")"
  f="$root/etc/fstab"
  check "$fs: fstab mounts / by its UUID" grep -Eq "^UUID=$ru +/ +$fs " "$f"
  check "$fs: fstab mounts /boot/efi by its UUID" grep -Eq "^UUID=$eu +/boot/efi +vfat +defaults,umask=0077" "$f"
  if [ "$fs" = btrfs ]; then
    check "btrfs: / is @, compressed" grep -Eq "^UUID=$ru +/ +btrfs +subvol=/@,defaults,compress=zstd:1 " "$f"
    check "btrfs: /home is @home" grep -Eq "^UUID=$ru +/home +btrfs +subvol=/@home," "$f"
    check "btrfs: /var/cache and /var/log their own" sh -c "grep -Eq ' /var/cache +btrfs +subvol=/@cache,' '$f' && grep -Eq ' /var/log +btrfs +subvol=/@log,' '$f'"
  fi
  check "$fs: fstab's types are lowercase" sh -c "! awk '!/^#/ && NF>=3 && \$3 ~ /[A-Z]/' '$f' | grep -q ."
  umount "$W/m"
  check "$fs: nothing left mounted" sh -c "! grep -q crimson-target /proc/mounts"
done

echo "== explicit swap policies on small disks"
for policy in file small none; do
  newdisk
  { plan btrfs; echo "swap=$policy"; } | install_ fstab || { bad "swap=$policy"; continue; }
  n=3
  if [ "$policy" = small ]; then
    check "swap partition signature" [ "$(blkid -s TYPE -o value "$(p 3)")" = swap ]
    n=4
  fi
  mount "$(p "$n")" "$W/m" || { bad "mount swap=$policy"; continue; }
  f="$W/m/@/etc/fstab"
  case "$policy" in
    file)
      check "swap file outside snapshots" grep -q ' /swap btrfs subvol=/@swap,' "$f"
      check "swap file configured" grep -q '^/swap/swapfile none swap ' "$f"
      check "private swap file" [ "$(stat -c %a "$W/m/@swap/swapfile")" = 600 ]
      check "swap file signature" [ "$(blkid -p -s TYPE -o value "$W/m/@swap/swapfile")" = swap ] ;;
    small) check "swap partition UUID" grep -q "^UUID=$(blkid -s UUID -o value "$(p 3)") swap swap " "$f" ;;
    none) check "no swap" awk '$3=="swap" {exit 1}' "$f" ;;
  esac
  umount "$W/m" || exit 1
done

echo "== share a GPT disk and preserve its EFI and data partitions"
newdisk 6G
sgdisk -o -n 1:0:+100M -t 1:ef00 -n 2:0:+512M -t 2:0700 "$LOOP" || exit 1
partx -u "$LOOP"
command -v udevadm >/dev/null && udevadm settle
mkfs.fat -F32 "$(p 1)" || exit 1
printf 'keep these files' | dd of="$(p 2)" conv=notrunc status=none || exit 1
espid=$(sfdisk --part-uuid "$LOOP" 1) || exit 1
dataid=$(sfdisk --part-uuid "$LOOP" 2) || exit 1
eu=$(blkid -p -s UUID -o value "$(p 1)") || exit 1
data=$(sha256sum "$(p 2)") || exit 1
shared() {
  plan "$1" "$2"
  printf 'espid=%s\nrootid=%s\n' "$3" "$4"
}
for wrong in "$espid" "$dataid" "" 11111111-1111-1111-1111-111111111111; do
  if shared btrfs replace "$espid" "$wrong" | install_ fstab || grep -q '^step 1' "$W/out"; then
    bad "accepted unsafe replacement"; exit 1
  fi
done
check "refused EFI, non-Linux, missing and stale replacement IDs" test ! -b "$(p 3)"
if [ "$NO_ESP" = 0 ]; then
  mount "$(p 1)" "$W/m" && head -c 90M /dev/zero > "$W/m/full" && umount "$W/m" || exit 1
  if shared ext4 free "$espid" "" | install_ fstab || grep -q '^step 1' "$W/out"; then bad "accepted a full EFI partition"; exit 1; fi
  check "refused a full EFI partition" grep -q "^error the EFI partition is full" "$W/out"
  mount "$(p 1)" "$W/m" && rm "$W/m/full" && umount "$W/m" || exit 1
fi
shared ext4 free "$espid" "" | install_ fstab || { tail "$W/log"; exit 1; }
check "new partition in free space" [ "$(blkid -p -s TYPE -o value "$(p 3)")" = ext4 ]
rootid=$(sfdisk --part-uuid "$LOOP" 3) || exit 1
shared btrfs replace "$espid" "$rootid" | install_ fstab || { tail "$W/log"; exit 1; }
check "only the selected partition became Btrfs" [ "$(blkid -p -s TYPE -o value "$(p 3)")" = btrfs ]
check "kept EFI filesystem" [ "$(blkid -p -s UUID -o value "$(p 1)")" = "$eu" ]
check "kept data partition" [ "$(sha256sum "$(p 2)")" = "$data" ]
check "kept Linux partition ID" [ "$(sfdisk --part-uuid "$LOOP" 3)" = "$rootid" ]

echo "== manual GPT layout with a separate home and retained data"
newdisk 7G
sgdisk -o -n 1:0:+512M -t 1:ef00 -n 2:0:+1G -t 2:8300 -n 3:0:+1G -t 3:8302 -n 4:0:0 -t 4:8300 "$LOOP" || exit 1
partx -u "$LOOP"
command -v udevadm >/dev/null && udevadm settle
mkfs.fat -F32 "$(p 1)" && mkfs.ext4 -Fq "$(p 2)" && mkfs.ext4 -Fq "$(p 4)" || exit 1
espid=$(sfdisk --part-uuid "$LOOP" 1) || exit 1
extra=$(sfdisk --part-uuid "$LOOP" 2 | tr A-F a-f) || exit 1
homeid=$(sfdisk --part-uuid "$LOOP" 3 | tr A-F a-f) || exit 1
rootid=$(sfdisk --part-uuid "$LOOP" 4) || exit 1
old=$(blkid -p -s UUID -o value "$(p 4)") || exit 1
mount "$(p 2)" "$W/m" && echo retained > "$W/m/file" && umount "$W/m" || exit 1
manual() {
  shared btrfs manual "$espid" "$rootid"
  echo "mounts=$1"
}
for invalid in "$extra:/mnt/../etc:keep" "$extra:/etc:ext4" "$extra:/home:keep" \
    "$extra:/srv:keep,$homeid:/srv:xfs" "$extra:/data:keep,$extra:/srv:ext4" \
    "$homeid:/home:ext4,$extra:/data:unknown" "$rootid:/data:ext4" "$espid:/srv:xfs"; do
  if manual "$invalid" | install_ fstab || grep -q '^step 1' "$W/out"; then
    bad "accepted invalid partition assignment $invalid"; exit 1
  fi
done
check "invalid layouts left root unchanged" [ "$old" = "$(blkid -p -s UUID -o value "$(p 4)")" ]
check "invalid layouts left home unformatted" test -z "$(blkid -p -s TYPE -o value "$(p 3)")"
manual "$homeid:/home:ext4,$extra:/mnt/projects:keep" | install_ fstab || { tail "$W/log"; exit 1; }
mount "$(p 4)" "$W/m" || exit 1
f="$W/m/@/etc/fstab"
check "home on chosen partition" grep -Fxq "PARTUUID=$homeid /home ext4 defaults 0 2" "$f"
check "retained mount in fstab" grep -Fxq "PARTUUID=$extra /mnt/projects ext4 nosuid,nodev,nofail,x-systemd.device-timeout=10s 0 2" "$f"
check "one home only" awk '$2=="/home" {n++} END {exit n!=1}' "$f"
check "no shadowed home subvolume" test ! -d "$W/m/@home"
umount "$W/m" && mount "$(p 3)" "$W/m" || exit 1
check "home copy on new filesystem" test -d "$W/m/liveuser"
umount "$W/m" && mount "$(p 2)" "$W/m" || exit 1
check "retained file untouched" grep -qx retained "$W/m/file"
umount "$W/m" || exit 1

if command -v cryptsetup >/dev/null && [ -c /dev/mapper/control ]; then
  echo "== encrypted Btrfs, with swap inside LUKS2"
  newdisk 6G
  { plan btrfs; printf 'encrypt=1\npassphrase=sample key=1\nswap=file\n'; } | install_ fstab || exit 1
  check "LUKS2 header" cryptsetup isLuks --type luks2 "$(p 4)"
  check "installer closed its mapping" test ! -e /dev/mapper/crimson-root
  check "separate boot" [ "$(blkid -s TYPE -o value "$(p 3)")" = ext4 ]
  check "no disk secret logged" sh -c "! grep -Fq 'sample key=1' '$W/log'"
  name="check-crimson-$$"
  printf 'sample key=1' | cryptsetup open --key-file - "$(p 4)" "$name" || exit 1
  mount "/dev/mapper/$name" "$W/m" || { cryptsetup close "$name"; exit 1; }
  check "encrypted swap" test -f "$W/m/@swap/swapfile"
  check "boot in fstab" grep -q ' /boot ext4 ' "$W/m/@/etc/fstab"
  check "unlock by UUID" grep -Fq "UUID=$(cryptsetup luksUUID "$(p 4)") none luks,x-initrd.attach" "$W/m/@/etc/crypttab"
  umount "$W/m" && cryptsetup close "$name" || exit 1
elif [ "${CI:-}" = true ]; then
  echo "CI requires cryptsetup and device mapper"; exit 1
fi

echo "== what it refuses"
newdisk
refuse() {   # refuse NAME SETTING=VALUE…: the plan, changed, must stop at the checks with an error
  local name="$1"; shift
  local text; text="$(plan btrfs)"
  for kv in "$@"; do text="$(sed "s|^${kv%%=*}=.*|$kv|" <<<"$text")"; done
  : > "$W/log"
  printf '%s\n' "$text" | install_ fstab ; code=$?
  if [ "$code" != 0 ] && grep -q '^error' "$W/out" && ! grep -q '^step 1' "$W/out"; then ok "refuses $name: $(grep '^error' "$W/out" | cut -c7-)"
  else bad "refuses $name"; fi
}
refuse "a disk replaced after selection" sequence=99999999999999
refuse "a plan with no layout" layout=
refuse "a user name with capitals" user=Tester
refuse "root as the user" user=root
refuse "no password" password=
refuse "unknown locale" locale=xx_BAD.UTF-8
refuse "localhost" hostname=localhost
refuse "a computer's name with spaces" "hostname=my box"
refuse "an unknown file system" fs=ntfs
refuse "an unknown time zone" timezone=Mars/Olympus
refuse "a disk that isn't there" disk=/dev/nonexistent
# an LVM physical volume's label (what pvcreate writes in its second sector): LVM is left to the advanced installer
python3 - "$W/disk.img" <<'PY'
import struct, sys
def crc(data, c=0xf597a6cf):
    for b in data:
        c ^= b
        for _ in range(8): c = (c >> 1) ^ (0xedb88320 if c & 1 else 0)
    return c
label = bytearray(512)
label[0:8] = b"LABELONE"; label[8:16] = struct.pack("<Q", 1); label[20:24] = struct.pack("<I", 32)
label[24:32] = b"LVM2 001"; label[32:64] = b"A" * 32
label[16:20] = struct.pack("<I", crc(label[20:]))
with open(sys.argv[1], "r+b") as f: f.seek(512); f.write(label)
PY
blockdev --flushbufs "$LOOP"
refuse "a disk holding LVM volumes" fs=btrfs
dd if=/dev/zero of="$W/disk.img" bs=512 seek=1 count=1 conv=notrunc status=none
blockdev --flushbufs "$LOOP"
: > "$W/log"
plan btrfs | CRIMSON_INSTALL_SOURCE="$SRC" CRIMSON_INSTALL_CONF="$W/install.conf" CRIMSON_INSTALL_LOG="$W/log" \
  CRIMSON_INSTALL_MIN_GIB=20 CRIMSON_INSTALL_STOP_AFTER=fstab "$BACKEND" > "$W/out"
check "refuses a disk under 20 GB" grep -q "^error .*too small" "$W/out"
check "and left the disk alone" sh -c "! sgdisk -p '$LOOP' 2>/dev/null | grep -q 'Crimson Banner OS'"

echo
[ "$fails" = 0 ] && echo "installer backend: all passed" || { echo "installer backend: $fails failed"; for f in "$W"/log-*; do echo "---- $f"; tail -n 12 "$f"; done; exit 1; }
