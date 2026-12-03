#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the utilities (Calculator, Clock, Notes, Voice Memos, Image Viewer, Camera, Screenshot, Screen Recorder, Calendar) into utilities/build (sudo pacman -S --needed vala gtk4 json-glib meson ninja).
set -euo pipefail
cd "$(dirname "$0")"
[ -d build ] || meson setup build >/dev/null
meson compile -C build
