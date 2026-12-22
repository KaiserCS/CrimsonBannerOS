#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds Theater Mode into apps/theater/build. Arch / CachyOS: sudo pacman -S --needed vala gtk4 webkitgtk-6.0 json-glib libsoup3 gstreamer gst-plugins-base-libs meson ninja
set -e
cd "$(dirname "$0")"
# a set-up build folder has build.ninja; one a failed setup left behind is set up again
[ -f build/build.ninja ] || { rm -rf build; meson setup build "$@"; }
meson compile -C build
