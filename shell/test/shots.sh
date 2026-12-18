#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of Task View and Alt+Tab without redstar-comp: the real desktop (shell/build/crimson-shell) under Xvfb,
# with test/fake-comp.py standing in for redstar-comp's socket and announcing the windows in
# test/fixtures/windows/six.json (our apps' own screenshots as their pictures). in-session.sh is the real thing; this
# is for machines without wlroots 0.20, and for the states in-session.sh doesn't reach (Stack style, high contrast,
# a desktop being renamed).
#
#   shell/test/shots.sh OUT        writes OUT/taskview.png, taskview-hc.png, taskview-keys.png, switcher.png,
#                                  switcher-many.png, switcher-stack.png, snap.png
# Needs Xvfb, ImageMagick's import, python3 (Pillow for window pictures; without it they show icons) and openbox or
# another window manager for full screen. Nothing touches your own settings: HOME is a temporary folder.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
shell="$here/../build/crimson-shell"
out="${1:?usage: shots.sh OUT}"
mkdir -p "$out"
for t in Xvfb import python3; do command -v "$t" >/dev/null || { echo "shots.sh: $t is missing" >&2; exit 77; }; done
[ -x "$shell" ] || { echo "shots.sh: build the shell first (shell/build.sh)" >&2; exit 1; }

tmp=$(mktemp -d)
pids=()
cleanup() { for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done; rm -rf "$tmp"; }
trap cleanup EXIT
display=":$((90 + RANDOM % 100))"
Xvfb "$display" -screen 0 1440x900x24 -nolisten tcp >/dev/null 2>&1 & pids+=($!)
for _ in $(seq 50); do [ -e "/tmp/.X11-unix/X${display#:}" ] && break; sleep 0.1; done
if command -v openbox >/dev/null; then DISPLAY=$display openbox >/dev/null 2>&1 & pids+=($!); fi

# one run of the desktop with a settings file and a set of windows; then each step's lines and the picture after it
run() {
  local name="$1" settings="$2" spec="$3"; shift 3
  local home="$tmp/$name"
  mkdir -p "$home/config/redstaros"
  printf '%s\n' "$settings" > "$home/config/redstaros/settings.json"
  mkfifo "$home/fifo"
  python3 "$here/fake-comp.py" "$home/sock" "$home/fifo" "$spec" >"$home/comp.log" 2>&1 & local comp=$!
  for _ in $(seq 50); do [ -S "$home/sock" ] && break; sleep 0.1; done
  DISPLAY=$display GDK_BACKEND=x11 GSK_RENDERER=${GSK_RENDERER:-ngl} LIBGL_ALWAYS_SOFTWARE=1 HOME="$home" XDG_CONFIG_HOME="$home/config" \
    REDSTAR_COMP_SOCKET="$home/sock" "$shell" >"$home/shell.log" 2>&1 & local sh=$!
  sleep 4
  while [ $# -gt 0 ]; do
    case "$1" in
      shot:*) DISPLAY=$display import -window root "$out/${1#shot:}.png" ;;
      wait:*) sleep "${1#wait:}" ;;
      xkey:*) DISPLAY=$display xdotool key ${1#xkey:} ;;
      *) printf '%b\n' "$1" > "$home/fifo" ;;
    esac
    shift
  done
  kill "$sh" "$comp" 2>/dev/null || true
  wait "$sh" 2>/dev/null || true
}

six="$here/fixtures/windows/six.json"
many="$here/fixtures/windows/many.json"
base='"RunAutostart": false'
run taskview "{ $base }" "$six" 'key\ttask-view' wait:2.5 shot:taskview
run keys "{ $base }" "$six" 'key\ttask-view' wait:2 xkey:Right xkey:Right xkey:Right xkey:Right xkey:Right xkey:Right xkey:Right wait:1 shot:taskview-keys
run hc "{ $base, \"HighContrast\": true }" "$six" 'key\ttask-view' wait:2.5 shot:taskview-hc
run switcher "{ $base }" "$six" 'key\tswitcher-open' wait:1.5 shot:switcher 'key\tswitcher-cancel'
run many "{ $base, \"AltTabAllDesktops\": true }" "$many" 'key\tswitcher-open' 'key\tswitcher-next' 'key\tswitcher-next' \
  'key\tswitcher-next' 'key\tswitcher-next' 'key\tswitcher-next' wait:4 shot:switcher-many 'key\tswitcher-cancel'
run stack "{ $base, \"AltTabStyle\": \"stack\" }" "$six" 'key\tswitcher-open' wait:10 shot:switcher-stack 'key\tswitcher-cancel'
run snap "{ $base }" "$six" 'snapped\t1\tleft' wait:2 shot:snap
ls "$out"
