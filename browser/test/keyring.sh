#!/bin/sh
# Saved passwords and passkeys against a real GNOME Keyring, in a home and on a bus of its own: the person's is never touched.
# Needs gnome-keyring and dbus.   browser/test/keyring.sh [path/to/online-password-test]
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
TEST="${1:-$HERE/../build/online-password-test}"
[ -x "$TEST" ] || { echo "build Crimson Online first (browser/build.sh)" >&2; exit 1; }
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/runtime" "$WORK/home" "$WORK/bus"
chmod 700 "$WORK" "$WORK/runtime"
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS GNOME_KEYRING_CONTROL
export XDG_RUNTIME_DIR="$WORK/runtime" HOME="$WORK/home"
export XDG_CONFIG_HOME="$WORK/home/.config" XDG_DATA_HOME="$WORK/home/.local/share" XDG_CACHE_HOME="$WORK/home/.cache"
# shellcheck disable=SC2016
timeout 60 dbus-run-session -- sh -c '
	printf "a password for the test" | gnome-keyring-daemon --unlock --components=secrets >/dev/null
	"$2" --keyring && "$1" --keyring' sh "$TEST" "$(dirname "$TEST")/online-safe-test"
if grep -rqa "wörd\|three" "$WORK/home"; then echo "FAIL a password can be read in the keyring file"; exit 1; fi
echo "ok the keyring's file doesn't show them"
# a bus that knows of no keyring
printf '<busconfig><type>session</type><listen>unix:tmpdir=%s</listen><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>' "$WORK/bus" > "$WORK/bus.conf"
timeout 60 dbus-run-session --config-file="$WORK/bus.conf" -- "$TEST" --no-keyring
