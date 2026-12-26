#!/bin/sh
# Whether a screen reader can read Crimson Online (screen-reader.py): the real browser on a screen of its own, asked through AT-SPI
# what Orca asks. Needs Xvfb, xdotool, at-spi2-core, dbus and Python's GObject bindings.
#   browser/test/screen-reader.sh [path/to/redstar-online-fake-key]
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ONLINE="${1:-$HERE/../build/redstar-online-fake-key}"
[ -x "$ONLINE" ] || { echo "build Crimson Online first (browser/build.sh)" >&2; exit 1; }
WORK="$(mktemp -d)"
# (the desktop's document portal has a folder mounted in there, and may take a moment to let go of it)
trap 'for i in 1 2 3 4 5; do rm -rf "$WORK" 2>/dev/null && break; sleep 1; done' EXIT
mkdir -p "$WORK/runtime" "$WORK/home"
chmod 700 "$WORK" "$WORK/runtime"
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS AT_SPI_BUS_ADDRESS NO_AT_BRIDGE
export XDG_RUNTIME_DIR="$WORK/runtime" HOME="$WORK/home"
export XDG_CONFIG_HOME="$WORK/home/.config" XDG_DATA_HOME="$WORK/home/.local/share" XDG_CACHE_HOME="$WORK/home/.cache"
export GDK_BACKEND=x11 GTK_A11Y=atspi GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
export REDSTAR_ONLINE_MODULES="${REDSTAR_ONLINE_MODULES:-$(cd "$(dirname "$ONLINE")" && pwd)}" REDSTAR_ONLINE_EXTENSIONS="$WORK/home"
export PYTHONUNBUFFERED=1 LAUNCHER="$(ls /usr/lib/at-spi-bus-launcher /usr/libexec/at-spi-bus-launcher 2>/dev/null | head -n 1)"
status=0
# shellcheck disable=SC2016
timeout 120 xvfb-run -a -s "-screen 0 1280x900x24" dbus-run-session -- sh -c '
	"$LAUNCHER" --launch-immediately & sleep 1
	"${PYTHON:-python3}" "$@"' sh "$HERE/screen-reader.py" "$ONLINE" "file://$HERE/screen-reader.html" "$WORK/browser.log" 2>"$WORK/err.log" || status=$?
[ "$status" = 0 ] || tail -n 40 "$WORK/err.log" "$WORK/browser.log"
exit "$status"
