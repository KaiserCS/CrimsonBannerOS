#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Goes round Theater Mode with the arrows, on its example library, and checks where each walk ends: inside
# redstar-comp (crimson-gtk/test/headless.sh), or on the screen there is with --here.
#   apps/theater/test/navigate.sh [--here]
set -e
cd "$(dirname "$0")/../../.."
P=apps/theater/build/crimson-theater
SHOT="$(mktemp -d)/shot.png"
fails=0
walk() {  # walk PAGE "KEYS" "WHERE IT ENDS"
  if [ "$HERE" = 1 ]; then got=$("$P" --sample "$1" --press "$2" 2>/dev/null)
  else got=$(crimson-gtk/test/headless.sh "$SHOT" "$P" --sample "$1" --press "$2"); fi
  got=$(echo "$got" | grep ' / ' | tail -n 1)
  if [ "$got" = "$3" ]; then echo "ok: $1, $2"; else echo "FAIL: $1, $2: got «$got», expected «$3»"; fails=$((fails + 1)); fi
}
[ "$1" = --here ] && HERE=1 || HERE=0
walk home  "right"                     "home / Man with a Movie Camera"
walk home  "down down right"           "home / Battleship Potemkin"
walk home  "back"                      "home / places"
walk home  "back right down"           "films / Metropolis"
walk films "right right down"          "films / The Cabinet of Dr. Caligari"
walk films "down up up"                "films / places"
walk shows "right right right ok"      "show Decoy / Episode 1"
walk show  "back"                      "shows / One Step Beyond"
walk web   "right right right right right right right" "web / Wikimedia Commons"
walk web   "down right up"             "web / Means TV"
walk films "options down back right"   "films / Battleship Potemkin"
walk films "next next"                 "music / Little Red Songbook"
rm -rf "$(dirname "$SHOT")"
[ "$fails" = 0 ] || { echo "$fails walks ended in the wrong place"; exit 1; }
