#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Inspect the generated API and the full runtime dependency tree, including
# optional JSON readers. No display, GTK or Crimson UI installation is needed.
set -eu
test -s crimson-core.vapi
test -s crimson-core.h
if grep -Ei '(Gtk|Gdk|Crimson[._]?UI|Crimson[._]?Gtk)' crimson-core.vapi crimson-core.h; then
    echo 'Graphical types in the core API' >&2
    exit 1
fi
for program in "$@"; do
    libraries=$(ldd "$program")
    if printf '%s\n' "$libraries" | grep -Ei 'lib(gtk|gdk|crimson[-_]?(ui|gtk))|not found'; then
        echo "Graphical or unresolved library in $program" >&2
        exit 1
    fi
done
