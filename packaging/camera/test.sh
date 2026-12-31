#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# crimson-facetime-camera, tried in a folder that stands for / with pretend pacman, modinfo and modprobe, which write
# down how they were called: only a Mac with the camera gets the driver, and a failure is never called a success.
set -euo pipefail
camera="$(cd "$(dirname "$0")" && pwd)/crimson-facetime-camera"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
r="$t/root"; fw="$r/usr/lib/firmware/facetimehd"
export CRIMSON_CAMERA_ROOT="$r" LOG="$t/log" PATH="$t/bin:$PATH"
fail() { echo "crimson-facetime-camera: $*" >&2; cat "$LOG" >&2; exit 1; }
called() { grep -qxF -- "$1" "$LOG" || fail "expected: $1"; }
is() { [ "$("$camera" status)" = "$1" ] || fail "status isn't $1"; }
fake() { { echo '#!/bin/bash'; echo 'echo "${0##*/} $*" >> "$LOG"'; cat; } > "$t/bin/$1"; chmod +x "$t/bin/$1"; }
mkdir -p "$t/bin" "$r"/sys/{module,bus/pci/devices/0000:0{0:02,4:00}.0} "$r"/usr/lib/{crimson-banner,modules/{7.3-arch,6.18-lts,7.2-gone}}
fake pacman <<< 'case "$1" in -Syu) [ -z "${PACMAN_FAILS:-}" ] && touch "$LOG.installed";; -Rns) rm "$LOG.installed";; -Qq) [ -e "$LOG.installed" ];; -Qqo) [ -n "${OWNED:-}" ];; esac'
fake modinfo <<< '[[ " ${BUILT-7.3-arch 6.18-lts} " = *" $2 "* ]]'
fake modprobe <<< '[ -z "${BUSY:-}" ]'
fake uname <<< 'echo "${RUNNING:-7.3-arch}"'
{ echo 'echo fetch >> "$LOG"; [ -z "${FETCH_FAILS:-}" ] || exit 1'; echo "mkdir -p '$fw'; touch '$fw/firmware.bin'"; } > "$r/usr/lib/crimson-banner/facetimehd-firmware-install"
for k in 7.3-arch:linux 6.18-lts:linux-lts; do echo "${k#*:}" > "$r/usr/lib/modules/${k%:*}/pkgbase"; touch "$r/usr/lib/modules/${k%:*}/vmlinuz"; done
pci() { echo "$2" > "$r/sys/bus/pci/devices/$1/vendor"; echo "$3" > "$r/sys/bus/pci/devices/$1/device"; }
: > "$LOG"

# another computer, with a different Broadcom device
pci 0000:00:02.0 0x8086 0x0d26; pci 0000:04:00.0 0x14e4 0x43ba
is absent
"$camera" enable 2>/dev/null && fail "set up a camera that isn't there"
[ ! -s "$LOG" ] || fail "ran something on a computer without the camera"

# a Mac with it: headers for each installed kernel, then the firmware, then the driver
pci 0000:04:00.0 0x14e4 0x1570
is off
PACMAN_FAILS=1 "$camera" enable 2>/dev/null && fail "pacman's failure is no success"
BUILT="" "$camera" enable >/dev/null 2>&1 && fail "a driver that wasn't built is no success"
grep -qE 'fetch|modprobe' "$LOG" && fail "went on without a driver"
FETCH_FAILS=1 "$camera" enable >/dev/null 2>&1 && fail "no firmware is no success"
is off
"$camera" enable >/dev/null
called "pacman -Syu --needed --noconfirm crimson-facetime-camera linux-lts-headers linux-headers"
called "modprobe facetimehd"
is restart
mkdir "$r/sys/module/facetimehd"; is on

# the kernel was updated since the computer started: nothing to load yet, and the firmware is fetched only once
: > "$LOG"; code=0; RUNNING=7.2-gone "$camera" enable >/dev/null || code=$?
[ "$code" = 3 ] || fail "a restart is needed: $code"
grep -qE 'fetch|modprobe' "$LOG" && fail "fetched again, or loaded into the old kernel"

# taking it out
BUSY=1 "$camera" disable 2>/dev/null && fail "removed a camera in use"
[ -e "$fw/firmware.bin" ] || fail "the firmware went though the camera was in use"
OWNED=1 "$camera" disable >/dev/null; [ -e "$fw/firmware.bin" ] || fail "removed another package's firmware"
"$camera" disable >/dev/null; [ ! -e "$fw" ] || fail "the firmware stayed"
rmdir "$r/sys/module/facetimehd"; is off
echo "crimson-facetime-camera: passed"
