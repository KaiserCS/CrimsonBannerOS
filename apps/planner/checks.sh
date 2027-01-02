# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Planner is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^crimson-core/((storage|errors|documents|recovery)\.vala|meson\.build|meson_options\.txt)$|^apps/(exchange|resources|models/client)/'

check_app() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Planner" apps/planner || return 0
  if with_comp screenshot "Planner drawn"; then
    shot "the plan page drawn" apps/planner/build/crimson-planner --example --page plan
    shot "How was this calculated? drawn" apps/planner/build/crimson-planner --example --page plan --period 4 --explain clothing
    CRIMSON_MODELS_HELPER="$PWD/apps/planner/test/fake-helper.py" shot "the copilot drawn, with a stand-in helper" \
      apps/planner/build/crimson-planner --example --page copilot --copilot --scroll 1
  fi
}

ci_part() {
  model apps/planner
  apps/planner/build.sh
  P=apps/planner/build/crimson-planner
  for page in simple howto overview economy councils reports needs plan quotas results ledger; do draw planner-$page $P --example --page $page; done
  draw planner-results-closed $P --example --page results --period 3 --scroll 1
  draw planner-simple-closing $P --example --page simple --scroll 1
  draw planner-simple-light $P --example --page simple --light
  draw planner-plan-3 $P --example --page plan --period 3
  draw planner-explain $P --example --page plan --period 4 --explain clothing
  CRIMSON_MODELS_HELPER=$PWD/apps/planner/test/fake-helper.py draw planner-explain-locally $P --example --page plan --period 4 \
    --explain clothing --explain-locally
  CRIMSON_MODELS_HELPER=$PWD/apps/planner/test/fake-helper.py draw planner-copilot $P --example --page copilot --copilot
  CRIMSON_MODELS_HELPER=$PWD/apps/planner/test/fake-helper.py draw planner-copilot-note $P --example --page copilot --copilot --scroll 0.5
  CRIMSON_MODELS_HELPER=$PWD/apps/planner/test/fake-helper.py draw planner-copilot-drafts $P --example --page copilot \
    --copilot --scroll 1
}
