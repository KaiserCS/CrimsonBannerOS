#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Types on a page in Site Builder's own window and checks what comes of it (test/editing.vala): inside redstar-comp
# (crimson-gtk/test/in-compositor.sh), or on the screen there is with --here.
#   apps/sitebuilder/test/run.sh [--here]
set -e
cd "$(dirname "$0")/../../.."
T=apps/sitebuilder/build/sitebuilder-editing
[ -x "$T" ] || { echo "build Site Builder first (apps/sitebuilder/build.sh)" >&2; exit 1; }
[ "$1" = --here ] && exec "$T"
# (many containers allow no user namespaces for WebKit's sandbox; the pages are the test's own)
exec crimson-gtk/test/in-compositor.sh env GTK_A11Y=none WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 WEBKIT_DISABLE_DMABUF_RENDERER=1 dbus-run-session -- "$T"
