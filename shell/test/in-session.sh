#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The new desktop for real, inside redstar-comp (run through crimson-gtk/test/in-compositor.sh): crimson-shell
# connects, gets its roles (the desktop at the bottom, the taskbar along the screen's foot), lists a window that
# opens, and is still running; then a picture of the screen (grim, redstar-comp's screen copy). With two windows or
# more and the key presser next to crimson-shell (shell/build/keys), Alt+Tab held (OUT-switcher.png) and Task View
# (Super+Tab, OUT-taskview.png) too; and the on-screen keyboard (OUT-keyboard.png) where Squeekboard is installed.
#   crimson-gtk/test/in-compositor.sh shell/test/in-session.sh OUT.png CRIMSON-SHELL [APP-WITH-A-WINDOW...]
set -e
OUT="${1:?where to write the picture}"
SHELL_BIN="${2:?crimson-shell}"
shift 2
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
for app in "$@"; do "$app" --sample >/dev/null 2>&1 & sleep 2; done
sleep 2
alive() {
  kill -0 "$pid" 2>/dev/null || { echo "crimson-shell stopped $1:"; cat "$HOME/shell.log"; exit 1; }
}
alive "at the start"
grim "$OUT"
KEYS="$(dirname "$SHELL_BIN")/keys"
if [ "$#" -ge 2 ] && [ -x "$KEYS" ]; then
  # the picture is taken while Alt is still held, and while the key presser's keyboard is still there
  "$KEYS" +alt tab ~2500 -alt &
  sleep 1.5; grim "${OUT%.png}-switcher.png"; wait $!
  sleep 1; alive "after Alt+Tab"
  "$KEYS" +super tab -super ~2500 &
  sleep 1.5; grim "${OUT%.png}-taskview.png"; wait $!
  "$KEYS" esc; sleep 1; alive "after Task View"
  [ -s "${OUT%.png}-switcher.png" ] && [ -s "${OUT%.png}-taskview.png" ]
fi
# the on-screen keyboard (Super+Ctrl+O), where Squeekboard and a session bus are there (OUT-keyboard.png)
if [ -x "$KEYS" ] && command -v squeekboard >/dev/null 2>&1 && [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
  "$KEYS" +super +ctrl o -ctrl -super
  sleep 4; grim "${OUT%.png}-keyboard.png"; alive "after the on-screen keyboard"
  pkill -x squeekboard || true
fi
kill "$pid" 2>/dev/null || true
grep -i "critical\|segfault" "$HOME/shell.log" && { echo "crimson-shell complained (above)"; exit 1; }
[ -s "$OUT" ]
