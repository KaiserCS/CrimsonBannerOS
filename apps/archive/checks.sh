# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How People's Archive is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^apps/models/client/'

check_app() {
  requires "$WEB_NEEDS" web_ok || return 0
  build_and_test "People's Archive" apps/archive || return 0
  with_comp screenshot "People's Archive drawn" && shot "the shelf drawn" apps/archive/build/crimson-archive --sample shelf
}

ci_part() {
  model apps/archive
  apps/archive/build.sh
  for page in shelf find prolewiki sources reader; do draw archive-$page apps/archive/build/crimson-archive --sample $page; done
  CRIMSON_MODELS_HELPER=$PWD/apps/models/test/fake-helper.py draw archive-summary apps/archive/build/crimson-archive --sample summary
  draw archive-shelf-light apps/archive/build/crimson-archive --sample shelf --light
  draw archive-prolewiki-light apps/archive/build/crimson-archive --sample prolewiki --light
}
