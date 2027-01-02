# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How News is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^crimson-core/((storage|errors|documents|recovery|network)\.vala|meson\.build|meson_options\.txt)$'

check_app() {
  requires "$FEEDS_NEEDS" feeds_ok || return 0
  build_and_test "News" apps/news || return 0
  with_comp screenshot "News drawn" && shot "the articles drawn" apps/news/build/crimson-news --sample unread
}

ci_part() {
  model apps/news
  apps/news/build.sh
  for page in front unread all saved feeds empty; do draw news-$page apps/news/build/crimson-news --sample $page; done
  draw news-unread-light apps/news/build/crimson-news --sample unread --light
}
