#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# One headless compositor per invocation. Only pair compatible sample renders.
#   headless.sh OUT PROGRAM [ARGS...]
#   headless.sh --pair DARK.png LIGHT.png PROGRAM [ARGS...]
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
exec "$here/in-compositor.sh" python3 "$here/render.py" "$@"
