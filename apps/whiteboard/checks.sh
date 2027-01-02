# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Whiteboard is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^crimson-core/((commands|printing)\.vala|meson\.build|meson_options\.txt)$'

check_app() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Whiteboard" apps/whiteboard || return 0
  with_comp screenshot "Whiteboard drawn" && shot "a board drawn" apps/whiteboard/build/crimson-whiteboard --example
}

ci_part() {
  model apps/whiteboard
  apps/whiteboard/build.sh
  B=apps/whiteboard/build/crimson-whiteboard
  draw whiteboard-list $B
  draw whiteboard-board $B --example
  for page in timer dark full; do draw whiteboard-$page $B --example --page $page; done
  draw whiteboard-light $B --example --light
  draw whiteboard-narrow $B --example --page timer --size 420x760
}
