#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The new desktop for real, inside redstar-comp (run through crimson-gtk/test/in-compositor.sh): crimson-shell
# connects, gets its roles (the desktop at the bottom, the taskbar along the screen's foot), lists a window that
# opens, and is still running; then a picture of the screen (grim, redstar-comp's screen copy). With two windows or
# more and the key presser next to crimson-shell (shell/build/keys), Alt+Tab held (OUT-switcher.png) and Task View
# (Super+Tab, OUT-taskview.png) too, then Start opened with Super and a search typed (OUT-start-search.png: keyboard
# focus is where stray focus rings show); and the on-screen keyboard (OUT-keyboard.png) where Squeekboard is installed.
# CRIMSON_SESSION_THEME=Light starts the desktop in its light look (settings.json's Theme).
# On a session bus (its own, where there's none and dbus-daemon is there): a link opened through the shell's OpenUri
# reaches the browser, a stand-in here (Settings' "Open as an issue" once opened nothing); and a notification's
# pop-up is as tall as its own text whatever the one before it was (OUT-toast.png).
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
if [ -n "${CRIMSON_SESSION_THEME:-}" ]; then
  mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/redstaros"
  printf '{"Theme": "%s"}\n' "$CRIMSON_SESSION_THEME" > "${XDG_CONFIG_HOME:-$HOME/.config}/redstaros/settings.json"
fi
# the programs it knows: the fixtures' (Files is pinned by default)
export XDG_DATA_DIRS="$HERE/fixtures:/usr/share"
had_bus="${DBUS_SESSION_BUS_ADDRESS:-}"
if [ -z "$had_bus" ] && command -v dbus-daemon >/dev/null 2>&1; then
  DBUS_SESSION_BUS_ADDRESS="$(dbus-daemon --session --fork --print-address=1 --print-pid=3 3>"$HOME/bus.pid")"
  export DBUS_SESSION_BUS_ADDRESS
fi
# the browser, a stand-in that writes down what it was given
mkdir -p "$HOME/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "$HOME/browser.args"\n' > "$HOME/bin/redstar-online"
chmod +x "$HOME/bin/redstar-online"
export PATH="$HOME/bin:$PATH"
# without a screen reader's bus, which isn't always there (accessibility.py tests that)
GTK_A11Y=none "$SHELL_BIN" >"$HOME/shell.log" 2>&1 &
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
  "$KEYS" super ~1500 c a l c ~1500
  grim "${OUT%.png}-start-search.png"
  "$KEYS" esc; sleep 1; alive "after searching in Start"
  [ -s "${OUT%.png}-switcher.png" ] && [ -s "${OUT%.png}-taskview.png" ] && [ -s "${OUT%.png}-start-search.png" ]
fi
# the on-screen keyboard (Super+Ctrl+O), where Squeekboard and a session bus are there (OUT-keyboard.png)
if [ -x "$KEYS" ] && command -v squeekboard >/dev/null 2>&1 && [ -n "$had_bus" ]; then
  "$KEYS" +super +ctrl o -ctrl -super
  sleep 4; grim "${OUT%.png}-keyboard.png"; alive "after the on-screen keyboard"
  pkill -x squeekboard || true
fi
# a link, as Settings opens one: in the browser chosen in Default apps (Crimson Online, unless another was chosen)
if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] && command -v gdbus >/dev/null 2>&1; then
  link="https://github.com/KaiserCS/CrimsonBannerOS/issues/new?title=A%20test&body=Line%20one%0A"
  gdbus call --session --dest org.redstaros.Shell --object-path /org/redstaros/Shell \
    --method org.redstaros.Shell.OpenUri "$link" >/dev/null || { echo "OpenUri: the shell didn't answer"; cat "$HOME/shell.log"; exit 1; }
  sleep 1
  [ "$(cat "$HOME/browser.args" 2>/dev/null)" = "$link" ] || { echo "OpenUri: the browser wasn't given the link (got: $(cat "$HOME/browser.args" 2>/dev/null))"; exit 1; }
  echo "ok   a link opens in the browser"
  alive "after opening a link"
  # a long notification after a short one closed looks as it does when it takes the short one's place on screen (it
  # was once as short as the one before it, its last lines cut off). Urgent ones, which stay until they're closed
  notes() { gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method "org.freedesktop.Notifications.$@"; }
  toast() {
    id="$(notes Notify Test 0 "" Reminder "$1" "['yes', 'Answer']" "{'urgency': <byte 2>}" -- -1 | sed 's/[^0-9]*uint32 \([0-9]*\).*/\1/')"
    sleep 1
  }
  corner() { grim -t ppm -g "900,300 380x360" "$HOME/$1.ppm"; }
  long="The minutes of the meeting are ready: shall I read them out before the vote on the hall, or would you rather have them printed and handed round with the agenda?"
  corner none
  toast "Ready."; corner short
  notes CloseNotification "$id" >/dev/null; sleep 1
  toast "$long"; corner opened; grim "${OUT%.png}-toast.png"
  notes CloseNotification "$id" >/dev/null; sleep 1
  toast "Ready."; toast "$long"; corner grown
  notes CloseNotification "$id" >/dev/null
  alive "after the notifications"
  ! cmp -s "$HOME/none.ppm" "$HOME/short.ppm" || { echo "a notification didn't pop up"; exit 1; }
  cmp -s "$HOME/opened.ppm" "$HOME/grown.ppm" || { echo "a notification's pop-up isn't its own height after a shorter one (${OUT%.png}-toast.png)"; exit 1; }
  echo "ok   a notification is as tall as its text"
fi
kill "$pid" 2>/dev/null || true
[ -s "$HOME/bus.pid" ] && kill "$(cat "$HOME/bus.pid")" 2>/dev/null || true
grep -i "critical\|segfault" "$HOME/shell.log" && { echo "crimson-shell complained (above)"; exit 1; }
[ -s "$OUT" ]
