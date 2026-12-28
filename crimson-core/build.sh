#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
cd "$(dirname "$0")"
[ -f build/build.ninja ] || meson setup build "$@"
meson compile -C build
