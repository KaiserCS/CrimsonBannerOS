#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A private PATH and history isolate both applications from the host.
set -eu
bin=$(mktemp -d)
trap 'rm -rf "$bin"' EXIT
export XDG_CONFIG_HOME="$bin/config" GIO_USE_VFS=local G_DEBUG=fatal-warnings
export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$bin/no-host-bus"
cat > "$bin/pacman" <<'SCRIPT'
#!/bin/sh
[ "$#" = 1 ] && [ "$1" = -Qu ] || exit 91
case "$CASE" in
    cached) echo 'linux 6.1 -> 6.2 [ignored]' ;;
    cached-empty) exit 1 ;;
    cached-error) echo "database unavailable" >&2; exit 1 ;;
    *) exit 92 ;;
esac
SCRIPT
cat > "$bin/checkupdates" <<'SCRIPT'
#!/bin/sh
[ "$#" = 0 ] && [ "$LC_ALL" = C ] || exit 93
case "$CASE" in
    fresh|no-helper|recovered) printf 'zlib 1.3-1 -> 1.3.1-1\nlinux\t6.17.1-1  -> 6.17.2-1\n\n' ;;
    empty) exit 2 ;;
    failure) exit 1 ;;
    offline) echo 'Network is unreachable' >&2; exit 1 ;;
    mixed) echo 'linux 1 -> 2'; echo 'error: sync failed' >&2 ;;
    partial) printf 'linux 1 -> 2\ngarbage\n' ;;
    extra) echo 'linux 1 -> 2 trailing malformed output' ;;
    missing) exit 0 ;;
    ambiguous) echo 'repository error' >&2; exit 2 ;;
    interrupted) kill -TERM $$ ;;
    timeout)
        # A real checkupdates wrapper releases its private database lock on TERM.
        trap '/bin/rm -f "$XDG_CONFIG_HOME/db.lck"; exit 1' TERM
        : > "$XDG_CONFIG_HOME/db.lck"
        : > "$XDG_CONFIG_HOME/sync-started"
        /bin/sleep 10 &
        wait "$!"
        ;;
    *) exit 94 ;;
esac
SCRIPT
cat > "$bin/pkexec" <<'SCRIPT'
#!/bin/sh
echo called > "$XDG_CONFIG_HOME/invoked-pkexec"
exit 95
SCRIPT
chmod +x "$bin"/*
program=$1
stamp=$XDG_CONFIG_HOME/redstaros/updates-verified
run() {
    echo "$1"
    CASE="$1" PATH="$bin" "$program" "$1"
    test ! -e "$XDG_CONFIG_HOME/invoked-pkexec"
}
run fresh
test "$(stat -c %a "$stamp")" = 600
run read-back
printf 'bad timestamp' > "$stamp"
run invalid-history
run empty
for scenario in failure offline mixed partial extra missing ambiguous interrupted timeout; do
    run "$scenario"
done
test -f "$XDG_CONFIG_HOME/sync-started" && test ! -e "$XDG_CONFIG_HOME/db.lck" || exit 1
run recovered
rm "$bin/pkexec"
run no-helper
rm "$bin/checkupdates"
for scenario in cached cached-empty cached-error; do run "$scenario"; done
rm "$bin/pacman"
run no-arch
