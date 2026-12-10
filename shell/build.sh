#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the new desktop (shell/) into shell/build (sudo pacman -S --needed vala glib2 json-glib meson ninja).
set -euo pipefail
cd "$(dirname "$0")"
[ -d build ] || meson setup build >/dev/null
meson compile -C build
