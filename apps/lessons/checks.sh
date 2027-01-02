# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Lessons is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^apps/learning/|^crimson-core/((commands|printing)\.vala|meson\.build|meson_options\.txt)$'

check_app() {
  requires "it needs Vala, GTK 4, json-glib, libarchive and meson — Arch/CachyOS: pacman -S vala gtk4 json-glib libarchive meson" \
    eval 'gtk_ok && has_pkgs json-glib-1.0 libarchive' || return 0
  build_and_test "Lessons" apps/lessons || return 0
  with_comp screenshot "Lessons drawn" && shot "a session drawn" apps/lessons/build/crimson-lessons --example --page session
}

ci_part() {
  model apps/lessons
  apps/lessons/build.sh
  L=apps/lessons/build/crimson-lessons
  for page in courses course session dates print; do draw lessons-$page $L --example --page $page; done
  draw lessons-session-end $L --example --page session --scroll 1
  draw lessons-session-light $L --example --page session --light
  draw lessons-narrow $L --example --page session --size 420x760
}
