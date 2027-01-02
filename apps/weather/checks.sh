# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Weather is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^crimson-core/((storage|errors|documents|recovery|network)\.vala|meson\.build|meson_options\.txt)$'

check_app() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  needs_pkgs libsoup-3.0 || return 0
  build_and_test "Weather" apps/weather || return 0
  with_comp screenshot "Weather drawn" && shot "the example week drawn" apps/weather/build/crimson-weather --sample place
}

ci_part() {
  model apps/weather
  apps/weather/build.sh
  # the example week (made up: nothing fetched), each page, light, metric, and a place whose forecast couldn't come
  for page in place night alerts add settings about offline; do draw weather-$page apps/weather/build/crimson-weather --sample $page; done
  draw weather-place-light apps/weather/build/crimson-weather --sample place --light --metric
  draw weather-narrow apps/weather/build/crimson-weather --sample place --size 460x1200
  draw weather-alerts-narrow apps/weather/build/crimson-weather --sample alerts --light --size 460x1200
}
