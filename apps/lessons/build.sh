#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds Lessons into apps/lessons/build. Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib libarchive meson ninja
set -e
cd "$(dirname "$0")"
# a set-up build folder has build.ninja; one a failed setup left behind is set up again
[ -f build/build.ninja ] || { rm -rf build; meson setup build "$@"; }
meson compile -C build
