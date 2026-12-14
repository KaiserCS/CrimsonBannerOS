#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Exercise the installed portal and PipeWire on a private bus and headless
# desktop. Only the picker response is scripted. locktest checks frame pixels.
set -euo pipefail
if [[ ${1:-} != --session ]]; then
    runtime=$(mktemp -d)
    trap 'rm -rf "$runtime"' EXIT
    unset DISPLAY WAYLAND_DISPLAY PIPEWIRE_REMOTE PIPEWIRE_RUNTIME_DIR
    touch "$runtime/session-test"
    export XDG_RUNTIME_DIR="$runtime" XDG_CONFIG_HOME="$runtime" WLR_BACKENDS=headless
    export WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 WLR_HEADLESS_OUTPUTS=2
    timeout 30 dbus-run-session -- "${1:-compositor/build/redstar-comp}" -- bash "$0" --session
    exit
fi
cd "${XDG_RUNTIME_DIR:?}"
[[ -f session-test && $WLR_BACKENDS == headless ]]
pipewire >pipewire.log 2>&1 &
pw=$!
trap 'kill "$pw" ${app:-} ${portal:-} 2>/dev/null || true' EXIT
for i in {1..100}; do [[ -S pipewire-0 ]] && break; sleep .05; done
[[ -S pipewire-0 ]] || { cat pipewire.log; exit 1; }
xeyes -title WindowTest &
app=$!
# Wait until Xwayland has mapped the client before requesting its title.
sleep 1
cat >picker.conf <<'CONFIG'
[screencast]
chooser_type=dmenu
chooser_cmd=cat > "$XDG_RUNTIME_DIR/sources"; test -f "$XDG_RUNTIME_DIR/share" && grep '^Window: WindowTest (' "$XDG_RUNTIME_DIR/sources"
CONFIG
/usr/lib/xdg-desktop-portal-wlr -c "$PWD/picker.conf" -l INFO &
portal=$!
service=org.freedesktop.impl.portal.desktop.wlr
args=("$service" /org/freedesktop/portal/desktop org.freedesktop.impl.portal.ScreenCast)
for i in {1..100}; do
    busctl --user --auto-start=no get-property "${args[@]}" AvailableSourceTypes >types 2>/dev/null && break
    sleep .05
done
grep -qx 'u 3' types
call() {
    busctl --user --timeout=6 call "${args[@]}" "$1" "$2" \
        "/org/freedesktop/portal/desktop/request/test/$mode$1" \
        "/org/freedesktop/portal/desktop/session/test/$mode" org.test.Screen "${@:3}"
}
for mode in cancel share; do
    call CreateSession 'oosa{sv}' 0 | grep -q '^ua{sv} 0 '
    result=$(call SelectSources 'oosa{sv}' 1 types u 3)
    grep -q '^Monitor: ' sources
    grep -q '^Window: WindowTest (' sources
    if [[ $mode == cancel ]]; then
        [[ $result == 'ua{sv} 1 0' ]]
        touch share
    else
        [[ $result == 'ua{sv} 0 0' ]]
        stream=$(call Start 'oossa{sv}' '' 0)
        [[ $stream == 'ua{sv} 0 '* && $stream == *'"streams" a(ua{sv}) 1 '* && $stream == *'"source_type" u 2'* ]]
    fi
done
echo 'ok   portal lists both types, respects cancellation and creates a PipeWire window stream'
