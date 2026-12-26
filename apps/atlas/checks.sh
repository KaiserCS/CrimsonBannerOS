# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Atlas is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"

check_app() {
  requires "$WEB_NEEDS" web_ok || return 0
  build_and_test "Atlas" apps/atlas || return 0
  with_comp screenshot "Atlas drawn" && shot "the map drawn" apps/atlas/build/crimson-atlas --sample map
}

ci_part() {
  model apps/atlas
  apps/atlas/build.sh
  for page in map map-search map-street map-route map-measure maps about; do draw atlas-$page apps/atlas/build/crimson-atlas --sample $page; done
  draw atlas-map-day apps/atlas/build/crimson-atlas --sample map-street --palette day --light
}
