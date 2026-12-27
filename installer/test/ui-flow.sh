#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The installer's window driven through its pages by a test plan, headless inside redstar-comp, with a stand-in for
# crimson-install-system that keeps what it was handed and answers as the real one does. Checks the plan reached it
# whole, that the window reports success, and that a refusal from the backend is reported as a failure.
#   installer/test/ui-flow.sh BUILD_DIR      (REDSTAR_COMP: redstar-comp, else the tree's build)
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD="$(cd "${1:?which build folder}" && pwd)"
APP="$BUILD/crimson-installer"
COMP="${REDSTAR_COMP:-$HERE/../../compositor/build/redstar-comp}"
[ -x "$APP" ] || { echo "build the installer first"; exit 1; }
[ -x "$COMP" ] || { echo "ui-flow: no redstar-comp (compositor/build.sh): skipped"; exit 77; }
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/runtime" "$WORK/home"
chmod 700 "$WORK/runtime"
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR="$WORK/runtime" HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config"
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 WLR_HEADLESS_OUTPUTS=1
export GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 GDK_BACKEND=wayland NO_AT_BRIDGE=1

cat > "$WORK/lsblk.json" <<'EOF'
{"blockdevices": [
 {"name":"vda", "disk-seq":73, "path":"/dev/vda", "size":42949672960, "model":null, "type":"disk", "rm":false, "ro":false, "tran":null, "fstype":null, "label":null, "mountpoints":[null]},
 {"name":"sr0", "path":"/dev/sr0", "size":1600000000, "model":"QEMU DVD-ROM", "type":"rom", "rm":true, "ro":false, "tran":"sata", "fstype":"iso9660", "label":"CRIMSON_202612", "mountpoints":["/run/archiso/bootmnt"]}
]}
EOF
# Minimal build machines may only have the installer's built-in locale.
locale=en_US.UTF-8
if grep -q 'de_DE.UTF-8 UTF-8' /etc/locale.gen 2>/dev/null; then locale=de_DE.UTF-8; fi
cat > "$WORK/plan" <<EOF
disk=/dev/vda
layout=erase
fs=ext4
swap=file
encrypt=1
passphrase=sample key=1
fullname=Test Person
password=a b=c
locale=$locale
rootpassword=separate test
keyboard=us
timezone=UTC
autologin=1
EOF
# the stand-in: keeps the plan, says each step, and fails if FAIL is set
cat > "$WORK/backend" <<EOF
#!/bin/sh
cat > "$WORK/got"
for s in checks partition format mount copy system fstab region account services cleanup initramfs bootloader finish; do
  echo "step 0 \$s"; echo "progress 50"
  [ -e "$WORK/fail" ] && [ \$s = format ] && { echo "error couldn't make the file system"; exit 1; }
done
echo "progress 100"; echo done
EOF
chmod +x "$WORK/backend"
export CRIMSON_INSTALLER_LSBLK="$WORK/lsblk.json" CRIMSON_INSTALLER_BACKEND="$WORK/backend"

run () {
  timeout 60 "$COMP" -- sh -c "\"$APP\" --test-plan \"$WORK/plan\"; echo \$? > \"$WORK/status\"" >"$WORK/out" 2>&1 || true
}

fail=0
timeout 30 "$COMP" -- sh -c '"$1" && touch "$2"' sh "$BUILD/installer-disk-test" "$WORK/disk-ok"
test -f "$WORK/disk-ok"
run
if [ "$(cat "$WORK/status" 2>/dev/null)" = 0 ] && grep -q "crimson-installer: installed" "$WORK/out"; then echo "ok: installed through every page"
else echo "FAIL: the test plan didn't install"; tail -n 30 "$WORK/out"; fail=1; fi
want="sequence=73
layout=erase
fs=ext4
swap=file
fullname=Test Person
user=test
password=a b=c
hostname=test-desktop
autologin=1
keyboard=us
timezone=UTC
locale=$locale
encrypt=1
passphrase=sample key=1
rootpassword=separate test
disk=/dev/vda"
got="$(sed 's/^hostname=test-laptop$/hostname=test-desktop/' "$WORK/got" 2>/dev/null || true)"
if [ "$got" = "$want" ]; then echo "ok: the backend was handed the plan, the names suggested from the full name"
else echo "FAIL: the backend was handed:"; grep -Ev "password|passphrase" "$WORK/got" 2>/dev/null; fail=1; fi

touch "$WORK/fail"
run
if [ "$(cat "$WORK/status" 2>/dev/null)" = 1 ] && grep -q "not installed: couldn't make the file system" "$WORK/out"; then echo "ok: a failure is reported"
else echo "FAIL: a failure wasn't reported"; tail -n 30 "$WORK/out"; fail=1; fi
# A plan is unattended. Even a successful mock backend must never see an unsafe plan.
mv "$WORK/plan" "$WORK/original"
refuse () {
  rm -f "$WORK/got" "$WORK/status"
  sed "$2" "$WORK/original" > "$WORK/plan"
  run
  case "$(cat "$WORK/status" 2>/dev/null)" in
    1|2) if [ ! -e "$WORK/got" ]; then echo "ok: refused $1"; return; fi ;;
  esac
  echo "FAIL: $1"; fail=1
}
refuse "missing encryption key" '/^passphrase=/d'
refuse "unencrypted swap partition" 's/swap=file/swap=small/'
refuse "implicit erase" '/^layout=/d'
refuse "unsupported layout" 's/layout=erase/layout=manual/'
refuse "implicit disk" '/^disk=/d'
refuse "invalid filesystem" 's/^fs=.*/fs=ext5/'
refuse "repeated disk" '1p'
refuse "missing disk" 's/vda/vdb/'
sed -i 's|"mountpoints":\[null\]|"mountpoints":["/mnt/data"]|' "$WORK/lsblk.json"
refuse "mounted target" ''
[ $fail = 0 ] && echo "installer window: all passed"
exit $fail
