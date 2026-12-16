#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds Atlas into apps/atlas/build. Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib libsoup3 cairo pango meson ninja
set -e
cd "$(dirname "$0")"
# a set-up build folder has build.ninja; one a failed setup left behind is set up again
[ -f build/build.ninja ] || { rm -rf build; meson setup build "$@"; }
meson compile -C build
