# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Theater Mode is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit ui screenshot"
ALSO='^utilities/src/(paths|modelhelpers|playbackmodel|videomodel|musicmodel|dvd|videoplayer|dvdplayer|mpris)\.vala$|^browser/(vapi/|data/|src/(playback\.vala|(ext-(model|turns|package|ports|frames|shortcuts|programs|cookies|requests|catalogue)|zip-read|extensions|cordon)\.vala|(store|util|adblock|filters)\.[ch])$)'

check_app() {
  requires "it needs Vala, GTK 4, WebKitGTK 6.0, GStreamer, json-glib, libsoup 3 and meson — Arch/CachyOS: pacman -S vala gtk4 webkitgtk-6.0 gstreamer gst-plugins-base-libs json-glib libsoup3 meson" \
    eval 'gtk_ok && has_pkgs webkitgtk-6.0 gstreamer-1.0 gstreamer-app-1.0 gstreamer-video-1.0 json-glib-1.0 libsoup-3.0' || return 0
  build_and_test "Theater Mode" apps/theater || return 0
  if with_comp ui "Theater Mode driven"; then
    check ui "a web page gone round with the arrows (inside redstar-comp)" crimson-gtk/test/in-compositor.sh \
      env GTK_A11Y=none WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 dbus-run-session -- meson test -C apps/theater/build --print-errorlogs
    check ui "its walls gone round with the arrows (apps/theater/test/navigate.sh)" apps/theater/test/navigate.sh
  fi
  with_comp screenshot "Theater Mode drawn" && shot "the example library drawn" apps/theater/build/crimson-theater --sample home
}

ci_part() {
  model apps/theater
  apps/theater/build.sh
  T=apps/theater/build/crimson-theater
  # couch.js in a real page, then the walls gone round with the arrows
  crimson-gtk/test/in-compositor.sh env GTK_A11Y=none WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 \
    dbus-run-session -- meson test -C apps/theater/build --print-errorlogs
  apps/theater/test/navigate.sh
  # the example library (posters drawn by the program: nothing read or fetched), each page, and other screens' shapes
  for page in home films shows show music album pictures web directory settings found options keyboard film empty; do
    draw theater-$page $T --sample $page --size 1280x720
  done
  draw theater-home-4-3 $T --sample home --size 800x600
}
