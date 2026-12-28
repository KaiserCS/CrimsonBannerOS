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
. "$HERE/session-helpers.sh"
pid='' apps='' key_pid='' bus_pid=''
cleanup() {
  status=$?
  trap - EXIT
  stop_child "$key_pid"
  for child in $apps; do stop_child "$child"; done
  stop_child "$pid"
  if [ -n "$bus_pid" ]; then kill "$bus_pid" 2>/dev/null || true; fi
  if [ "$status" -ne 0 ]; then
    for log in "$HOME"/shell.log "$HOME"/sample-*.log; do
      if [ -s "$log" ]; then tail -n 40 "$log" >&2; fi
    done
  fi
  exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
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
  bus_pid="$(cat "$HOME/bus.pid")"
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
alive() {
  kill -0 "$pid" 2>/dev/null || { echo "crimson-shell stopped $1" >&2; exit 1; }
}
python3 "$HERE/wait-window.py" taskbar "$pid"
if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] && command -v gdbus >/dev/null 2>&1; then
  soon call PanelState >/dev/null 2>&1 || { echo "Shell service did not become ready" >&2; exit 1; }
fi
i=0
for app in "$@"; do
  i=$((i+1))
  "$app" --sample >"$HOME/sample-$i.log" 2>&1 &
  child=$!
  apps="$apps $child"
  python3 "$HERE/wait-window.py" "$app" "$child"
done
alive "at the start"
grim "$OUT"
KEYS="$(dirname "$SHELL_BIN")/keys"
if [ "$#" -ge 2 ] && [ -x "$KEYS" ]; then
  # the picture is taken while Alt is still held, and while the key presser's keyboard is still there
  "$KEYS" +alt tab ~2500 -alt &
  key_pid=$!
  sleep 1.5; grim "${OUT%.png}-switcher.png"; wait "$key_pid"; key_pid=
  sleep 1; alive "after Alt+Tab"
  "$KEYS" +super tab -super ~2500 &
  key_pid=$!
  sleep 1.5; grim "${OUT%.png}-taskview.png"; wait "$key_pid"; key_pid=
  "$KEYS" esc; sleep 1; alive "after Task View"
  "$KEYS" super ~1500 c a l c ~1500
  grim "${OUT%.png}-start-search.png"
  "$KEYS" esc; sleep 1; alive "after searching in Start"
  [ -s "${OUT%.png}-switcher.png" ] && [ -s "${OUT%.png}-taskview.png" ] && [ -s "${OUT%.png}-start-search.png" ]
fi
# the on-screen keyboard (Super+Ctrl+O), where Squeekboard and a session bus are there (OUT-keyboard.png)
if [ -x "$KEYS" ] && command -v squeekboard >/dev/null 2>&1 && [ -n "$had_bus" ]; then
  "$KEYS" +super +ctrl o -ctrl -super
  keyboard() {
    gdbus call --session --timeout 2 --dest sm.puri.OSK0 --object-path /sm/puri/OSK0 --method "$@"
  }
  visible() { keyboard org.freedesktop.DBus.Properties.Get sm.puri.OSK0 Visible 2>/dev/null | grep -q '<true>'; }
  soon visible || { echo "On-screen keyboard did not appear" >&2; exit 1; }
  grim "${OUT%.png}-keyboard.png"; alive "after the on-screen keyboard"
  keyboard sm.puri.OSK0.SetVisible false >/dev/null
fi
# a link, as Settings opens one: in the browser chosen in Default apps (Crimson Online, unless another was chosen)
if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] && command -v gdbus >/dev/null 2>&1; then
  link="https://github.com/KaiserCS/CrimsonBannerOS/issues/new?title=A%20test&body=Line%20one%0A"
  call OpenUri "$link" >/dev/null
  received() { [ "$(cat "$HOME/browser.args" 2>/dev/null)" = "$link" ]; }
  soon received || { echo "OpenUri: the browser did not receive the original link" >&2; exit 1; }
  echo "ok   a link opens in the browser"
  alive "after opening a link"
  # a long notification after a short one closed looks as it does when it takes the short one's place on screen (it
  # was once as short as the one before it, its last lines cut off). Urgent ones, which stay until they're closed
  notes() {
    method=$1
    shift
    gdbus call --session --timeout 2 --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method "org.freedesktop.Notifications.$method" "$@"
  }
  toast() {
    id="$(notes Notify Test 0 "" Reminder "$1" "['yes', 'Answer']" "{'urgency': <byte 2>}" -- -1 | sed 's/[^0-9]*uint32 \([0-9]*\).*/\1/')"
    case "$id" in ""|*[!0-9]*) echo "Notify failed" >&2; exit 1 ;; esac
  }
  corner() { grim -t ppm -g "900,300 380x360" "$HOME/$1.ppm"; }
  # Require a changed image and then two equal frames. Closing must return
  # to the exact background. The second long toast must match the first.
  changed() {
    corner current || exit 1
    if ! cmp -s "$HOME/current.ppm" "$HOME/none.ppm" &&
       cmp -s "$HOME/current.ppm" "$HOME/$1.ppm"; then return 0; fi
    cp "$HOME/current.ppm" "$HOME/$1.ppm" || exit 1
    return 1
  }
  matches() { corner current || exit 1; cmp -s "$HOME/current.ppm" "$HOME/$1.ppm"; }
  closed() {
    notes CloseNotification "$id" >/dev/null
    soon matches none || { echo "Notification did not close" >&2; exit 1; }
  }
  long="The minutes of the meeting are ready: shall I read them out before the vote on the hall, or would you rather have them printed and handed round with the agenda?"
  corner none
  toast "Ready."; soon changed short || { echo "Short notification did not appear" >&2; exit 1; }
  closed
  toast "$long"; soon changed opened || { echo "Long notification did not appear" >&2; exit 1; }
  grim "${OUT%.png}-toast.png"
  closed
  toast "Ready."; soon matches short || { echo "Short notification did not return" >&2; exit 1; }
  toast "$long"; soon matches opened || { echo "Notification height changed after a short one" >&2; exit 1; }
  closed
  alive "after the notifications"
  echo "ok   a notification is as tall as its text"
fi
stop_child "$pid"
pid=
grep -i "critical\|segfault" "$HOME/shell.log" && { echo "crimson-shell complained (above)"; exit 1; }
[ -s "$OUT" ]
