#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A picture of the whole screen in redstar-comp with two framed GTK windows, the second one active: the frames the
# compositor draws (title bars, buttons, the accent rule), which the apps' own screenshots leave out.
#   compositor/test/frames-shot.sh OUT.png      (needs grim; CI installs it)
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
OUT="$(realpath -m "$1")"
command -v grim >/dev/null || { echo "frames-shot: grim isn't installed" >&2; exit 1; }
"$ROOT/crimson-gtk/test/in-compositor.sh" sh -c "
  '$ROOT/apps/council/build/crimson-council' --example --page meetings &
  sleep 2
  '$ROOT/apps/planner/build/crimson-planner' --example --page simple &
  sleep 4
  grim '$OUT'
  kill %1 %2 2>/dev/null || true
"
[ -s "$OUT" ]
