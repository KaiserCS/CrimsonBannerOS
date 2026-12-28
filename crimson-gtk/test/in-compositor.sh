#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs a command headless inside redstar-comp (wlroots' virtual screen), so GTK programs and tests have a display,
# and gives back its exit code. CRIMSON_GTK_REQUIRE_DISPLAY is set, so tests that need a display don't skip.
#   crimson-gtk/test/in-compositor.sh COMMAND [ARGS...]      (REDSTAR_COMP: redstar-comp, else the tree's build)
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
COMP="${REDSTAR_COMP:-$HERE/../../compositor/build/redstar-comp}"
[ -x "$COMP" ] || { echo "build redstar-comp first (compositor/build.sh)" >&2; exit 1; }
WORK="$(mktemp -d)"
chmod 700 "$WORK"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/runtime" "$WORK/home"
chmod 700 "$WORK/runtime"
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR="$WORK/runtime" HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config"
export XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share" XDG_STATE_HOME="$HOME/.local/state"
export REDSTAR_TRUSTED_INPUT="${REDSTAR_TRUSTED_INPUT:-$HERE/../../shell/build/keys}"
export REDSTAR_TEST_CAPTURE="${REDSTAR_TEST_CAPTURE:-/usr/bin/grim}"
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 WLR_HEADLESS_OUTPUTS=1
export GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 GDK_BACKEND=wayland NO_AT_BRIDGE=1 CRIMSON_GTK_REQUIRE_DISPLAY=1
# redstar-comp propagates the child's exit or signal status. Pass argv intact,
# including spaces and shell metacharacters in paths and sample documents.
code=0
timeout --kill-after=5 120 "$COMP" -- "$@" 2>"$WORK/err.log" || code=$?
if [ "$code" -ne 0 ]; then
  echo "Headless command $1 failed ($code)" >&2
  tail -n 40 "$WORK/err.log" >&2
fi
exit "$code"
