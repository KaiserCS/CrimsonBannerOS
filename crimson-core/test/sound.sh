#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A stand-in pactl with its own small state. The host's sound is never touched.
set -eu
bin=$(mktemp -d)
trap 'rm -rf "$bin"' EXIT
cat > "$bin/pactl" <<'SCRIPT'
#!/bin/sh
dir=${0%/*}
[ "$LC_ALL" = C ] || exit 90
echo "$*" >> "$dir/asked"
get() { cat "$dir/$1" 2>/dev/null || echo "$2"; }
[ -f "$dir/down" ] && { echo 'Connection failure: Connection refused' >&2; exit 1; }
case "$*" in
    'get-sink-volume @DEFAULT_SINK@')
        [ -f "$dir/garbled" ] && { echo 'Volume: unknown'; exit 0; }
        l=$(get level 65)
        echo "Volume: front-left: 1 /  $l% / -1 dB,   front-right: 1 /  10% / -2 dB" ;;
    'get-sink-mute '*) echo "Mute: $(get mute no)" ;;
    'get-source-volume mic') echo 'Volume: mono: 1 / 80% / 0 dB' ;;
    'get-source-mute mic') echo 'Mute: yes' ;;
    'set-sink-volume @DEFAULT_SINK@ '[+-]*)
        /bin/sleep 0.05
        l=$(get level 65); n=${3%\%}; echo $((l + ${n#+})) > "$dir/level" ;;
    'set-sink-volume @DEFAULT_SINK@ '*) echo "${3%\%}" > "$dir/level" ;;
    'set-sink-mute @DEFAULT_SINK@ toggle') [ "$(get mute no)" = yes ] && echo no > "$dir/mute" || echo yes > "$dir/mute" ;;
    'set-sink-mute @DEFAULT_SINK@ 1') echo yes > "$dir/mute" ;;
    'set-sink-mute @DEFAULT_SINK@ 0') echo no > "$dir/mute" ;;
    '--format=json list sinks') cat "$dir/sinks" ;;
    '--format=json list sources')
        echo '[{"name":"speakers.monitor"},{"name":"mic","description":"Mikrofon é","mute":true,"volume":{"mono":{"value_percent":"80%"}}}]' ;;
    get-default-sink) get default speakers ;;
    get-default-source) echo mic ;;
    'set-sink-port speakers headphones'|'set-source-volume mic 30%') ;;
    'set-default-sink gone') echo 'Failure: No such entity' >&2; exit 1 ;;
    'set-default-sink '*) echo "$2" > "$dir/default" ;;
    subscribe)
        echo "Event 'new' on client #84"
        echo "Event 'change' on sink-input #90"
        while [ ! -f "$dir/event" ]; do [ -f "$dir/hangup" ] && { rm "$dir/hangup"; exit 1; }; /bin/sleep 0.02; done
        rm "$dir/event"
        for i in 1 2 3 4 5; do echo "Event 'change' on sink #45"; done
        exec /bin/sleep 30 ;;
    *) echo "unexpected: $*" >&2; exit 91 ;;
esac
SCRIPT
chmod +x "$bin/pactl"
cat > "$bin/sinks" <<'JSON'
[{"name":"speakers","description":"Lautsprecher é","mute":false,"active_port":"speaker","properties":{"device.form_factor":"internal","device.bus":"pci"},
  "volume":{"front-left":{"value":1,"value_percent":"65%"},"front-right":{"value_percent":"10%"}},
  "ports":[{"name":"speaker","description":"Speakers","type":"Speaker","availability":"availability unknown"},
           {"name":"headphones","description":"Headphones","type":"Headphones","availability":"available"},
           {"name":"line","description":"Line Out","availability":"not available"},{"description":"no name"},7]},
 {"name":"auto_null","description":"Dummy Output"},
 {"name":"odd","description":5,"mute":"yes","volume":[],"ports":{},"properties":null,"active_port":null},
 {"description":"no name"}, "not a device"]
JSON
LC_ALL=de_DE.UTF-8 G_DEBUG=fatal-warnings timeout 30 "$1" "$bin"
# only the watcher it started could be left
! pgrep -f "$bin/pactl" >/dev/null || { echo 'the watcher outlived the program' >&2; exit 1; }
