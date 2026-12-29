#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# CI (iso.yml): installs Crimson Banner OS from the ISO onto an empty virtual disk, as a person would, then checks
# what was installed and starts it.
#   iso-install-test.sh ISO KERNEL [FS]      FS: btrfs (the installer's default), ext4 or encrypted
#  1. The ISO starts with crimson.test=install: the live session comes up and crimson-live-test runs crimson-installer
#     with a test plan (user "tester", password "crimson", the whole disk), then powers off. A picture of the
#     screen is taken at each of its steps.
#  2. The installed disk is looked at: the system's name, the kernel and GRUB, the user, the login screen, the update
#     repository, and nothing of the live session left behind; and GRUB's own file system code (grub-fstest) reads the
#     kernel and initramfs back exactly (on btrfs it once couldn't: "premature end of file").
#  3. The disk starts through its own GRUB (BIOS), twice: to its login screen, and signed straight in as tester.
#     Each must stay up two minutes with no crash and no black screen.
#  4. A test upgrade breaks login. Require a failed service, boot the Btrfs
#     overlay when available, then restore the system from the live ISO and boot normally.
# Pictures are printed as base64 between "---- screen.png (NAME) ----" lines, as iso-boot-test.sh does.
set -uo pipefail
ISO="$1"; KERNEL="$2"; FS="${3:-btrfs}"
case "$FS" in
  btrfs) MODE=install ;;
  ext4) MODE=installext4 ;;
  encrypted) MODE=installencrypted ;;
  *) echo "Unsupported test filesystem: $FS" >&2; exit 2 ;;
esac
T="$(mktemp -d /tmp/crimson-iso.XXXXXXXX)"
sudo apt-get -qq update >/dev/null && sudo apt-get -qq install -y qemu-system-x86 libarchive-tools socat python3-pil grub-common btrfs-progs >/dev/null
bsdtar -xf "$ISO" -C "$T" "crimson/boot/x86_64/vmlinuz-$KERNEL" "crimson/boot/x86_64/initramfs-$KERNEL.img"
LABEL="$(blkid -o value -s LABEL "$ISO")"
ACCEL=(-accel tcg); SLOW=3
if [ -e /dev/kvm ]; then sudo chmod 666 /dev/kvm; ACCEL=(-accel kvm -cpu host); SLOW=1; fi
DISK="$T/disk.img"
truncate -s 40G "$DISK"
MNT="$T/root"; mkdir -p "$MNT"
failed=()
fail() { echo "FAIL $*"; failed+=("$1"); }

picture() {   # socket name: the screen, printed as base64
  echo "screendump $T/$2.ppm" | socat - "UNIX-CONNECT:$1" >/dev/null 2>&1 || return 0
  sleep 1
  [ -f "$T/$2.ppm" ] || return 0
  python3 -c "from PIL import Image; im=Image.open('$T/$2.ppm'); im.thumbnail((960,720)); im.save('$T/$2.png', optimize=True)" 2>/dev/null || return 0
  echo "---- screen.png ($2) ----"; base64 -w0 "$T/$2.png"; echo; echo "---- end screen.png ----"
}
brightness() { python3 -c "from PIL import Image, ImageStat; print(int(ImageStat.Stat(Image.open('$1').convert('L')).mean[0]))" 2>/dev/null || echo 0; }
clean() { sed 's/\x1b\[[0-9;:?]*[a-zA-Z]//g' "$1"; }

# ── 1. installing ──
echo "======== installing onto $FS ($(basename "$ISO"), ${ACCEL[1]}, $(date -u +%H:%M:%S)) ========"
qemu-system-x86_64 "${ACCEL[@]}" -m 4096 -smp 2 -cdrom "$ISO" -no-reboot \
  -drive "file=$DISK,format=raw,if=virtio" \
  -kernel "$T/crimson/boot/x86_64/vmlinuz-$KERNEL" -initrd "$T/crimson/boot/x86_64/initramfs-$KERNEL.img" \
  -append "archisobasedir=crimson archisolabel=$LABEL console=ttyS0,115200 cow_spacesize=50% systemd.show_status=1 systemd.journald.forward_to_console=1 crimson.test=$MODE" \
  -vga std -display none -serial "file:$T/install.log" -monitor "unix:$T/install.sock,server,nowait" \
  -nic user,model=virtio-net-pci &
qemu=$!
seen=0
for _ in $(seq $((3600 * SLOW))); do
  kill -0 "$qemu" 2>/dev/null || break
  # a picture at each of the driver's steps
  n="$(grep -a "crimson-install-test\[[0-9]*\]:" "$T/install.log" 2>/dev/null | grep -av "log: " | grep -ac "step:")"; n="${n:-0}"
  while [ "$seen" -lt "$n" ]; do seen=$((seen + 1)); sleep 2; picture "$T/install.sock" "install-step-$seen"; done
  grep -a "crimson-install-test\[[0-9]*\]:" "$T/install.log" 2>/dev/null | grep -av "log: " | grep -q "FAILED:" && { sleep 15; picture "$T/install.sock" "install-failed"; break; }
  sleep 1
done
if kill -0 "$qemu" 2>/dev/null; then
  picture "$T/install.sock" "install-end"
  echo "quit" | socat - "UNIX-CONNECT:$T/install.sock" >/dev/null 2>&1 || true
  for _ in $(seq 15); do kill -0 "$qemu" 2>/dev/null || break; sleep 1; done
  kill -9 "$qemu" 2>/dev/null || true
fi
wait "$qemu" 2>/dev/null || true
echo "---- the installer's steps ----"
clean "$T/install.log" | grep -a "crimson-install-test" | sed 's/.*crimson-install-test\[[0-9]*\]: //' | tail -n 200
echo "---- serial console, filtered (installing) ----"
clean "$T/install.log" | grep -aE "Reached target|Failed|calamares|Calamares|crimson|abnormally|session" | grep -av "crimson-install-test" | tail -n 60
if ! clean "$T/install.log" | grep -a "crimson-install-test\[[0-9]*\]:" | grep -av "log: " | grep -aqw installed; then
  echo "---- serial console, the end (installing) ----"; clean "$T/install.log" | tail -n 40
  fail install "the installer didn't finish"
  echo "Failed: ${failed[*]}"; exit 1
fi
echo "ok   install"

# Encrypted installs have a separate /boot and no bootable snapshot menu.
# Exercise the real GRUB entry and systemd unlock prompt on this disposable VM.
if [ "$FS" = encrypted ]; then
  set -e
  sudo apt-get -qq install -y cryptsetup-bin >/dev/null
  loop=$(sudo losetup -fP --show "$DISK")
  trap 'sudo umount "$MNT" 2>/dev/null || true; sudo losetup -d "$loop"' EXIT
  sudo udevadm settle
  sudo cryptsetup isLuks --type luks2 "$loop"p4
  uuid=$(sudo cryptsetup luksUUID "$loop"p4)
  sudo mount "$loop"p3 "$MNT"
  sudo grep -Fq "rd.luks.name=$uuid=crimson-root" "$MNT/grub/grub.cfg"
  sudo sed -i -E '/^[[:space:]]*linux[[:space:]]/ s/$/ console=ttyS0,115200 systemd.show_status=1 systemd.journald.forward_to_console=1/; s/ quiet( |$)/\1/' "$MNT/grub/grub.cfg"
  sudo umount "$MNT"
  sudo losetup -d "$loop"
  trap - EXIT
  echo "ok   LUKS2 and GRUB unlock UUID"
  qemu-system-x86_64 "${ACCEL[@]}" -m 4096 -smp 2 -drive "file=$DISK,format=raw,if=virtio" \
    -vga std -display none -chardev "socket,id=term,path=$T/console,server=on,wait=on" \
    -serial chardev:term -monitor "unix:$T/boot.sock,server,nowait" -no-reboot &
  qemu=$!
  trap 'kill "$qemu" 2>/dev/null || true; wait "$qemu" || true' EXIT
  timeout "$((600 * SLOW))" python3 -u - "$T/console" <<'PY'
import re, socket, sys, time
with socket.socket(socket.AF_UNIX) as console:
    for attempt in range(100):
        try:
            console.connect(sys.argv[1])
            break
        except (FileNotFoundError, ConnectionRefusedError):
            time.sleep(.1)
    sent = False
    log = b""
    while True:
        chunk = console.recv(4096)
        if not chunk:
            sys.exit("guest stopped during unlock")
        log = (log + chunk)[-8192:]
        clean = re.sub(rb"\033\[[0-9;:?]*[a-zA-Z]", b"", log)
        if not sent and re.search(rb"Please (?:enter (?:the )?(?:passphrase|password)|unlock disk)", clean, re.I):
            console.sendall(b"crimson-test\r")
            sent = True
            print("ok   answered the initramfs unlock prompt")
        if re.search(rb"Reached target .*Graphical Interface", clean):
            if not sent:
                sys.exit("no interactive passphrase required")
            print("ok   reached graphical target after unlocking")
            break
        if b"Entering emergency mode" in clean or b"No key available" in clean:
            sys.exit("encrypted boot failed")
PY
  sleep 30
  picture "$T/boot.sock" encrypted
  [ -s "$T/encrypted.ppm" ] && [ "$(brightness "$T/encrypted.ppm")" -ge 6 ] || exit 1
  exit 0
fi

# ── 2. what was installed ──
LOOP="$(sudo losetup -fP --show "$DISK")"
sleep 2
lsblk -o NAME,SIZE,FSTYPE,LABEL "$LOOP"
ROOTPART=""; ROOTNUM=""
MOPTS=(); GPREFIX=""                         # btrfs: the root is the @ subvolume (GRUB sees it as /@)
[ "$FS" = btrfs ] && { MOPTS=(-o subvol=@); GPREFIX="/@"; }
for p in "$LOOP"p*; do
  [ "$(sudo blkid -o value -s TYPE "$p" 2>/dev/null)" = "$FS" ] || continue
  sudo mount "${MOPTS[@]}" "$p" "$MNT" 2>/dev/null || continue
  if [ -f "$MNT/etc/os-release" ]; then ROOTPART="$p"; ROOTNUM="${p##*p}"; break; fi
  sudo umount "$MNT"
done
check() {   # name, then a test run against the installed root
  local name="$1"; shift
  if sudo bash -c "cd '$MNT' && $*" >/dev/null 2>&1; then echo "ok   installed: $name"; else fail "installed:$name" "($*)"; fi
}
if [ -z "$ROOTPART" ]; then
  fail installed "no installed $FS root found (check lsblk for silent fallback)"
else
  check "named Crimson Banner OS"            "grep -q '^NAME=\"Crimson Banner OS\"' etc/os-release"
  check "pacman disk-space checks enabled" "chroot . pacman-conf CheckSpace | grep -qx CheckSpace"
  check "a kernel and its initramfs in /boot" "ls boot/vmlinuz-* && ls boot/initramfs-*.img"
  check "GRUB, with a menu"                   "grep -q 'menuentry' boot/grub/grub.cfg"
  check "GRUB names Crimson Banner OS"        "grep -q 'Crimson Banner OS' boot/grub/grub.cfg"
  check "the user tester, in wheel"           "grep -q '^tester:' etc/passwd && grep -q '^wheel:.*tester' etc/group"
  check "Fish for tester and later accounts, Bash for root" "grep -q '^tester:.*:/usr/bin/fish\$' etc/passwd && grep -q '^SHELL=/usr/bin/fish\$' etc/default/useradd && grep -q '^root:.*bash\$' etc/passwd && grep -qx /usr/bin/fish etc/shells"
  # Mounting @ alone leaves /home empty. Inspect the installed @home before first boot.
  if [ "$FS" = ext4 ] || sudo mount -t btrfs -o ro,subvol=@home "$ROOTPART" "$MNT/home"; then
    check "our Fish settings in tester's home" "grep -Fq crimson-banner.fish home/tester/.config/fish/config.fish"
    if [ "$FS" = btrfs ]; then sudo umount "$MNT/home" || exit 1; fi
  else
    fail installed "couldn't mount @home to check tester's Fish settings"
  fi
  check "no live user"                        "! grep -q '^liveuser:' etc/passwd"
  check "no live sign-in or sudo"             "! grep -q initial_session etc/greetd/config.toml && [ ! -e etc/sudoers.d/liveuser ]"
  check "the login screen is greetd's"        "grep -q crimson-greeter etc/greetd/config.toml && [ -L etc/systemd/system/display-manager.service ]"
  check "the update repository is on"         "grep -q '^\[crimson-banner\]' etc/pacman.conf"
  check "the project's key is in pacman's"    "gpg --batch --homedir etc/pacman.d/gnupg --list-keys 8BCEA98FE6BB214480D13B7B566DCBDB8C5187D4"
  check "no installer left"                   "[ ! -e usr/bin/calamares ] && [ ! -e usr/bin/crimson-installer ] && [ ! -e usr/lib/crimson-installer ] && [ ! -e etc/crimson-installer ] && [ ! -e usr/bin/xdotool ] && [ ! -e usr/bin/xhost ]"
  check "no live test service"                "[ ! -e etc/systemd/system/crimson-live-test.service ]"
  # the file systems as the installer wrote them down: once "Btrfs" and "FAT32", which its own steps didn't know,
  # so /home went unmounted on btrfs and the new user's session ended at once
  sudo sed -n '/^[^#]/s/^/     fstab: /p' "$MNT/etc/fstab"
  check "fstab's file system types, lowercase" "! awk '!/^#/ && NF>=3 && \$3 ~ /[A-Z]/' etc/fstab | grep -q ."
  [ "$FS" = btrfs ] && check "/home on its own subvolume (@home)" "awk '!/^#/ && \$2==\"/home\"' etc/fstab | grep -q 'subvol=/\\?@home'"
  if [ "$FS" = btrfs ]; then
    check "Snapper cleanup enabled" "test -L etc/systemd/system/timers.target.wants/snapper-cleanup.timer"
  else
    check "no Btrfs upgrade hook" "test ! -e etc/pacman.d/hooks/00-crimson-update-snapshot.hook"
    check "ext4 recovery tools and inactive hook" "test -x usr/bin/timeshift && test -x usr/bin/crimson-ext4-recovery && test -f usr/share/libalpm/hooks/00-crimson-ext4-recovery.hook && test ! -e etc/crimson-ext4-recovery.uuid"
  fi
  # what GRUB will read at boot, read by GRUB's own file system code and compared with what Linux reads
  if command -v grub-fstest >/dev/null; then
    for f in "boot/vmlinuz-$KERNEL" "boot/initramfs-$KERNEL.img"; do
      if out="$(sudo grub-fstest "$ROOTPART" cmp "$GPREFIX/$f" "$MNT/$f" 2>&1)"; then echo "ok   installed: GRUB reads /$f exactly"
      else fail "installed:grub-reads-$f" "($out)"; fi
    done
    [ "$FS" = btrfs ] && sudo btrfs property get "$MNT/boot" compression 2>/dev/null | sed 's/^/     \/boot: /'
    # for the record, not a test: the kernel package's own copy, which btrfs compresses (GRUB never boots it)
    if [ "$FS" = btrfs ]; then
      for m in "$MNT"/usr/lib/modules/*/vmlinuz; do
        rel="${m#"$MNT"/}"
        if sudo grub-fstest "$ROOTPART" cmp "$GPREFIX/$rel" "$m" >/dev/null 2>&1; then echo "note GRUB reads /$rel (compressed by btrfs) exactly"
        else echo "note GRUB can't read /$rel (compressed by btrfs) back exactly: why /boot's copies are plain"; fi
      done
    fi
  else echo "skip GRUB's reading of the kernel (no grub-fstest here)"; fi
  # the boots below show the journal on the serial port (GRUB's own menu is otherwise untouched)
  sudo sed -i -E '/^[[:space:]]*linux[[:space:]]/ s/$/ console=ttyS0,115200 systemd.show_status=1 systemd.journald.forward_to_console=1/; s/ quiet( |$)/\1/' "$MNT/boot/grub/grub.cfg"
  sudo umount "$MNT"
fi
sudo losetup -d "$LOOP"

# ── 3. starting it ──
boot() {   # name: start the disk, check it stays up
  local name="$1" ok=0 why=""
  echo "======== the installed system: $name ($(date -u +%H:%M:%S)) ========"
  qemu-system-x86_64 "${ACCEL[@]}" -m 4096 -smp 2 -drive "file=$DISK,format=raw,if=virtio" \
    -vga std -display none -serial "file:$T/$name.log" -monitor "unix:$T/$name.sock,server,nowait" \
    -nic user,model=virtio-net-pci &
  local q=$!
  local target="Reached target .*Graphical Interface" timeout=600
  if [[ $name == previous || $name == candidate ]]; then timeout=1200; fi
  if [ "$name" = broken ]; then target=CRIMSON_GREETD_FAILED; timeout=1200; fi
  for _ in $(seq $((timeout * SLOW))); do
    grep -aqE "$target" "$T/$name.log" 2>/dev/null && { ok=1; break; }
    kill -0 "$q" 2>/dev/null || break
    sleep 1
  done
  [ "$ok" = 1 ] || why="didn't reach the graphical target"
  [ "$ok" = 1 ] && [ "$name" != broken ] && sleep 120
  picture "$T/$name.sock" "installed-$name"
  echo "quit" | socat - "UNIX-CONNECT:$T/$name.sock" >/dev/null 2>&1 || true
  for _ in $(seq 15); do kill -0 "$q" 2>/dev/null || break; sleep 1; done
  kill -9 "$q" 2>/dev/null || true
  wait "$q" 2>/dev/null || true
  local log; log="$(clean "$T/$name.log")"
  if [ "$name" = broken ]; then
    if [ "$ok" = 1 ] && grep -q CRIMSON_V2_BLOCKED_LOGIN <<<"$log" &&
        ! grep -qE "Started Session [0-9]+ of User tester" <<<"$log"; then
      echo "ok   package v2 prevented login and greetd failed"
    else
      tail -n 80 <<<"$log"
      fail broken "missing evidence of the expected login failure"
    fi
    return
  fi
  if [ "$ok" = 1 ]; then
    case "$name" in
      previous|candidate) grep -q "CRIMSON_UPGRADE_OK $name" <<<"$log" || why="missing signed package version proof" ;;
      greeter) grep -qE "login screen didn't start" <<<"$log" && why="the login screen didn't stay up" ;;
      recovery) grep -q 'CRIMSON_RECOVERY_OK' <<<"$log" || why="missing snapshot overlay and old package proof" ;;
      restored) grep -q 'CRIMSON_ROLLBACK_OK' <<<"$log" || why="missing persistent rollback proof" ;;
    esac
    if [ "$name" != greeter ]; then
      grep -qE "Started Session [0-9]+ of User tester" <<<"$log" || why="tester's session didn't start"
      grep -qE "Removed session [0-9]+\.|session-[0-9]+\.scope: Deactivated" <<<"$log" && why="${why:+$why; }tester's session didn't stay up"
    fi
    grep -aqE "terminated abnormally|malloc\(\)|double free|corrupted|crash report|no renderer|redstar-comp did not start" <<<"$log" \
      && why="${why:+$why; }something crashed or failed"
    [ -f "$T/installed-$name.ppm" ] && [ "$(brightness "$T/installed-$name.ppm")" -lt 6 ] && why="${why:+$why; }the screen is black"
  fi
  if [[ -n $why && ( $name == previous || $name == candidate ) ]]; then
    tail -100 <<<"$log"
  fi
  echo "---- serial console, filtered (installed $name) ----"
  grep -aE "Reached target|Failed|greetd|crimson|redstar|RedStarOS|Session|session|abnormally" <<<"$log" | tail -n 60 || true
  if [ -n "$why" ]; then fail "installed-$name" "$why"; else echo "ok   installed system: $name"; fi
}
if [ -n "$ROOTPART" ]; then
  boot greeter
  # signed straight in as tester, as if from the login screen
  LOOP="$(sudo losetup -fP --show "$DISK")"; sleep 2
  sudo mount "${MOPTS[@]}" "${LOOP}p$ROOTNUM" "$MNT"
  # On the disposable guest only, require the actual home mount before starting the desktop.
  session=/usr/bin/redstaros-session
  if [ "$FS" = btrfs ]; then
    session=/usr/local/bin/test-home-session
    sudo tee "$MNT$session" >/dev/null <<'SESSION' || exit 1
#!/bin/sh
set -eu
[ "$(findmnt -n -o FSTYPE,FSROOT -M /home --raw)" = "btrfs /@home" ]
[ "$HOME" = /home/tester ] && [ -w "$HOME" ] || exit 1
exec /usr/bin/redstaros-session
SESSION
    sudo chmod 755 "$MNT$session" || exit 1
  fi
  sudo python3 - "$MNT/etc/greetd/config.toml" "$session" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s += f'\n[initial_session]\ncommand = "{sys.argv[2]}"\nuser = "tester"\n'
open(p, "w").write(s)
PY
  sudo umount "$MNT"; sudo losetup -d "$LOOP"
  boot session
  # Keep the working boot and login checks above independent of the failure test.
  [ "${#failed[@]}" -eq 0 ] || exit 1
  mount_guest() {
    LOOP="$(sudo losetup -fP --show "$DISK")" || exit 1
    sleep 2
    sudo mount "${MOPTS[@]}" "${LOOP}p$ROOTNUM" "$MNT" || exit 1
  }
  detach_guest() {
    sudo umount "$MNT" || exit 1
    sudo losetup -d "$LOOP" || exit 1
  }
  fixture_stage() {
    sudo bash "$(dirname "$0")/iso-snapshot-test.sh" "$MNT" "$FS" "$1" || exit 1
  }
  if [[ $FS == ext4 && $KERNEL == linux ]]; then
    # Cross a reboot between the actual previous release and candidate.
    # The original installation and login were already checked above.
    mount_guest
    sudo cp -a "$(dirname "$ISO")/upgrade" "$MNT/opt/upgrade" || exit 1
    sudo install -m644 "$(dirname "$0")/iso-upgrade-guest.sh" "$MNT/opt/upgrade/check" || exit 1
    drop="$MNT/etc/systemd/system/greetd.service.d"
    sudo mkdir -p "$drop" || exit 1
    sudo ln -s /dev/null "$MNT/etc/systemd/system/serial-getty@ttyS0.service" || exit 1
    printf '%s\n' '[Service]' 'TimeoutStartSec=15min' 'Restart=no' 'ExecStartPre=/bin/bash /opt/upgrade/check' |
      sudo tee "$drop/upgrade-test.conf" >/dev/null || exit 1
    for stage in previous candidate; do
      echo "$stage" | sudo tee "$MNT/opt/upgrade/stage" >/dev/null || exit 1
      detach_guest
      boot "$stage"
      [ "${#failed[@]}" -eq 0 ] || exit 1
      mount_guest
    done
    sudo unlink "$drop/upgrade-test.conf" || exit 1
    sudo unlink "$MNT/etc/systemd/system/serial-getty@ttyS0.service" || exit 1
    detach_guest
    boot upgraded
    [ "${#failed[@]}" -eq 0 ] || exit 1
  fi
  mount_guest
  fixture_stage prepare
  detach_guest
  boot broken
  [ "${#failed[@]}" -eq 0 ] || exit 1
  mount_guest
  if [ "$FS" = btrfs ]; then
    fixture_stage inspect
    sudo cp "$MNT/boot/grub/grub.cfg" "$T/normal.cfg" || exit 1
    menu="$MNT/boot/grub/grub-btrfs.cfg"
    kernel=$(sudo grep -m1 -E '^[[:space:]]*linux .*[/]\.snapshots/' "$menu") || exit 1
    initrd=$(sudo grep -m1 -E '^[[:space:]]*initrd .*[/]\.snapshots/' "$menu") || exit 1
    sudo tee -a "$MNT/boot/grub/grub.cfg" >/dev/null <<GRUB || exit 1

set default=crimson-recovery-test
set timeout=2
menuentry 'Recovery test' --id crimson-recovery-test {
    $kernel console=ttyS0,115200 systemd.show_status=1
    $initrd
}
GRUB
    detach_guest
    boot recovery
    [ "${#failed[@]}" -eq 0 ] || exit 1
    mount_guest
    sudo cp "$T/normal.cfg" "$MNT/boot/grub/grub.cfg" || exit 1
  fi
  # Boot the actual live ISO with a read-only test driver on a second
  # virtual disk. No recovery service or unattended restore ships in the ISO.
  fixture_stage inspect
  uuid=$(sudo blkid -s UUID -o value "${LOOP}p$ROOTNUM") || exit 1
  [[ $ROOTNUM =~ ^[0-9]+$ && $uuid =~ ^[a-fA-F0-9-]+$ ]] || exit 1
  detach_guest
  {
    printf 'device=/dev/vda%s\nfs=%s\nuuid=%s\n' "$ROOTNUM" "$FS" "$uuid"
    cat "$(dirname "$0")/iso-live-restore.sh"
  } > "$T/restore.sh" || exit 1
  truncate -s %512 "$T/restore.sh" || exit 1
  echo "======== full offline restore from the live ISO ($FS) ========"
  # The live /etc/systemd/system/default.target overrides the generator's
  # default.target symlink. Select the generated target directly.
  timeout -k 20 "$((1800 * SLOW))" qemu-system-x86_64 "${ACCEL[@]}" -m 4096 -smp 2 -cdrom "$ISO" -no-reboot \
    -drive "file=$DISK,format=raw,if=virtio" -drive "file=$T/restore.sh,format=raw,if=virtio,readonly=on" \
    -kernel "$T/crimson/boot/x86_64/vmlinuz-$KERNEL" -initrd "$T/crimson/boot/x86_64/initramfs-$KERNEL.img" \
    -append "archisobasedir=crimson archisolabel=$LABEL console=ttyS0,115200 cow_spacesize=50% systemd.unit=kernel-command-line.target systemd.mask=serial-getty@ttyS0.service systemd.run=\"/usr/bin/bash /dev/vdb\" systemd.run_success_action=poweroff systemd.run_failure_action=poweroff" \
    -display none -serial "file:$T/live-restore.log" -nic none ||
    { tail -80 "$T/live-restore.log"; exit 1; }
  grep -aF "CRIMSON_LIVE_RESTORE_OK $FS" "$T/live-restore.log" ||
    { tail -80 "$T/live-restore.log"; exit 1; }
  mount_guest
  fixture_stage restored
  detach_guest
  boot restored
fi

[ "${#failed[@]}" -eq 0 ] || { echo "Failed: ${failed[*]}"; exit 1; }
echo "Installed, checked and started."
