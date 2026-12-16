#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the GTK theme's gallery and tests into crimson-gtk/build. Arch / CachyOS: pacman -S vala gtk4 json-glib meson
set -e
cd "$(dirname "$0")"
# a set-up build folder has build.ninja; one a failed setup left behind is set up again
[ -f build/build.ninja ] || { rm -rf build; meson setup build; }
meson compile -C build
