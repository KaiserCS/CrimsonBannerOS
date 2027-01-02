# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Resources is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^crimson-core/((storage|errors|documents|recovery)\.vala|meson\.build|meson_options\.txt)$|^apps/exchange/'

check_app() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Resources" apps/resources || return 0
  if with_comp screenshot "Resources drawn"; then
    for page in record periods requests; do shot "the $page page drawn" apps/resources/build/crimson-resources --example --page $page; done
  fi
}

ci_part() {
  model apps/resources
  apps/resources/build.sh
  for page in overview stock item record count count-sheet count-check equipment equipment-upkeep equipment-capacity periods periods-close periods-closed requests record-request history setup councils; do
    draw resources-$page apps/resources/build/crimson-resources --example --page $page
  done
  draw resources-stock-light apps/resources/build/crimson-resources --example --page stock --light
}
