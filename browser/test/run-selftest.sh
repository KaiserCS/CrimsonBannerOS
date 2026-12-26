#!/bin/sh
# Runs Crimson Online's self-test: the real browser, headless inside redstar-comp (wlroots' virtual screen), on local
# pages — the blocker, address bar, back, bookmarks, history, find, new tabs, closing and reopening, private windows,
# downloads and going on with them, the reader view, Save as PDF, the Library and its videos, extensions and the walls round them, and security keys (browser/src/selftest.vala).
# It's redstar-online with a pretend key linked in (browser/test/fake-key.c). redstar-online itself skips that part.
#   browser/test/run-selftest.sh [path/to/redstar-online-fake-key] [path/to/redstar-comp]
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ONLINE="${1:-$HERE/../build/redstar-online-fake-key}"
COMP="${2:-$HERE/../../compositor/build/redstar-comp}"
[ -x "$ONLINE" ] || { echo "build Crimson Online first (browser/build.sh)" >&2; exit 1; }
[ -x "$COMP" ] || { echo "build redstar-comp first (compositor/build.sh)" >&2; exit 1; }
WORK="$(mktemp -d)"
chmod 700 "$WORK"
# (the desktop's document portal has a folder mounted in there, and may take a moment to let go of it)
trap 'for i in 1 2 3 4 5; do rm -rf "$WORK" 2>/dev/null && break; sleep 1; done' EXIT
mkdir -p "$WORK/runtime" "$WORK/home"
chmod 700 "$WORK/runtime"
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR="$WORK/runtime" HOME="$WORK/home"
export XDG_CONFIG_HOME="$WORK/home/.config" XDG_DATA_HOME="$WORK/home/.local/share" XDG_CACHE_HOME="$WORK/home/.cache"
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 WLR_HEADLESS_OUTPUTS=1
# no GPU on a virtual screen: software drawing
export GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 WEBKIT_DISABLE_DMABUF_RENDERER=1 WEBKIT_DISABLE_COMPOSITING_MODE=1
export GDK_BACKEND=wayland NO_AT_BRIDGE=1
# WebKit's sandbox, as a person has it, wherever its namespaces can be made. Many containers don't allow them
if bwrap --unshare-all --ro-bind / / --proc /proc --dev /dev true 2>/dev/null; then
	echo "with WebKit's sandbox"
else
	echo "SKIP WebKit's sandbox: bwrap can't make one here"
	export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
fi
status=0
# (redstar-comp starts its client with an environment of its own, so what the test needs goes on the command line)
RUN="env REDSTAR_ONLINE_EXTENSIONS='$HERE/extensions' REDSTAR_ONLINE_HUB='$HERE/../hub' REDSTAR_ONLINE_MODULES='$(cd "$(dirname "$ONLINE")" && pwd)' $ONLINE --self-test"
# REDSTAR_SELFTEST_SHOT=FILE: the window drawn to FILE
[ -n "${REDSTAR_SELFTEST_SHOT:-}" ] && RUN="env REDSTAR_SELFTEST_SHOT='$REDSTAR_SELFTEST_SHOT' $RUN"
# REDSTAR_SELFTEST_GDB=1: under gdb, with a backtrace if it crashes. (WebKit's garbage collector pauses threads with SIGUSR1.)
if [ "${REDSTAR_SELFTEST_GDB:-}" = 1 ] && command -v gdb >/dev/null 2>&1; then
	RUN="gdb -q -batch -ex 'set debuginfod enabled off' -ex 'set pagination off' -ex 'handle SIGPIPE SIGUSR1 nostop noprint' -ex run -ex 'bt 30' -ex 'info registers rip' -ex 'x/6i $pc-12' --args $RUN"
fi
command -v dbus-run-session >/dev/null 2>&1 && RUN="dbus-run-session -- $RUN"
RUN="$RUN; echo \"redstar-online exited with \$?\" >&2"
timeout 180 "$COMP" -- sh -c "$RUN" 2>"$WORK/err.log" | tee "$WORK/out.log" || status=$?
grep -q "^0 failed" "$WORK/out.log" || status=1
if [ "$status" != 0 ]; then
	echo "---- log ----"
	grep -v "^\s*$" "$WORK/err.log" | tail -n 150
fi
exit "$status"
