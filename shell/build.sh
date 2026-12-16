#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the new desktop (shell/) into shell/build (sudo pacman -S --needed vala glib2 json-glib meson ninja).
set -euo pipefail
cd "$(dirname "$0")"
# a set-up build folder has build.ninja; one a failed setup left behind is set up again, and setup's errors shown
[ -f build/build.ninja ] || { rm -rf build; out=$(meson setup build 2>&1) || { printf '%s\n' "$out"; exit 1; }; }
meson compile -C build
