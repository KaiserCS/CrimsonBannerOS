#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Force a write failure in a disposable process without filling the host's disk.
set -eu
dir=$(mktemp -d)
trap 'rm -f "$dir/record"; rmdir "$dir"' EXIT
printf original > "$dir/record"
(
    trap '' XFSZ
    ulimit -f 1
    exec "$1" --limited-write "$dir/record"
)
test "$(cat "$dir/record")" = original
# A stage left behind is a failure too.
rm "$dir/record"
rmdir "$dir"
trap - EXIT
