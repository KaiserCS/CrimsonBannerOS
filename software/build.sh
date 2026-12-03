#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds Software into software/build (sudo pacman -S --needed vala gtk4 json-glib libsoup3 libxml2 meson ninja).
set -euo pipefail
cd "$(dirname "$0")"
[ -d build ] || meson setup build >/dev/null
meson compile -C build
