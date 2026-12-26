# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Daily Quotes is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"

check_app() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Daily Quotes" apps/quotes || return 0
  with_comp screenshot "Daily Quotes drawn" && shot "a day drawn" apps/quotes/build/crimson-quotes --date 2027-01-09
}

ci_part() {
  model apps/quotes
  apps/quotes/build.sh
  Q=apps/quotes/build/crimson-quotes
  # a short quotation, and a long one where there's little room
  draw quotes-day $Q --date 2027-01-09
  draw quotes-light $Q --date 2027-01-09 --light
  draw quotes-long $Q --date 2027-01-11
  draw quotes-narrow $Q --date 2027-01-11 --size 400x620
}

check_package() {
  test -f /etc/xdg/autostart/crimson-quotes.desktop
}
