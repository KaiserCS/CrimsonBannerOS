#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Inspect the generated API and the full runtime dependency tree, including
# optional JSON readers. No display, GTK or Crimson UI installation is needed.
set -eu
for name in crimson-core crimson-commands crimson-updates; do
    test -s "$name.vapi"
    test -s "$name.h"
done
# built where JSON-GLib is
if [ -e libcrimson-sound.a ]; then test -s crimson-sound.vapi && test -s crimson-sound.h; fi
if grep -Ei '(Gtk|Gdk|Crimson[._]?UI|Crimson[._]?Gtk)' crimson-*.vapi crimson-*.h; then
    echo 'Graphical types in the core API' >&2
    exit 1
fi
# The library behind downloads can change without changing its callers.
if grep -s 'Soup' crimson-network.vapi; then
    echo 'libsoup types in the core API' >&2
    exit 1
fi
for program in "$@"; do
    libraries=$(ldd "$program")
    if printf '%s\n' "$libraries" | grep -Ei 'lib(gtk|gdk|crimson[-_]?(ui|gtk))|not found'; then
        echo "Graphical or unresolved library in $program" >&2
        exit 1
    fi
done
