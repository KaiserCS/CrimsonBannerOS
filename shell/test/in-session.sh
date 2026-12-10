#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The new desktop for real, inside redstar-comp (run through crimson-gtk/test/in-compositor.sh): crimson-shell
# connects, gets its roles (the desktop at the bottom, the taskbar along the screen's foot), lists a window that
# opens, and is still running; then a picture of the screen (grim, redstar-comp's screen copy).
#   crimson-gtk/test/in-compositor.sh shell/test/in-session.sh OUT.png CRIMSON-SHELL [APP-WITH-A-WINDOW]
set -e
OUT="${1:?where to write the picture}"
SHELL_BIN="${2:?crimson-shell}"
APP="${3:-}"
HERE="$(cd "$(dirname "$0")" && pwd)"
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
mkdir -p "$HOME/Desktop/Projects"
echo "notes" > "$HOME/Desktop/Notes.txt"
cp "$HERE/fixtures/applications/org.inkscape.Inkscape.desktop" "$HOME/Desktop/"
# the programs it knows: the fixtures' (Files is pinned by default)
export XDG_DATA_DIRS="$HERE/fixtures:/usr/share"
"$SHELL_BIN" >"$HOME/shell.log" 2>&1 &
pid=$!
sleep 4
if [ -n "$APP" ]; then "$APP" --sample >/dev/null 2>&1 & fi
sleep 4
if ! kill -0 "$pid" 2>/dev/null; then
  echo "crimson-shell stopped:"; cat "$HOME/shell.log"; exit 1
fi
grim "$OUT"
kill "$pid" 2>/dev/null || true
grep -i "critical\|segfault" "$HOME/shell.log" && { echo "crimson-shell complained (above)"; exit 1; }
[ -s "$OUT" ]
