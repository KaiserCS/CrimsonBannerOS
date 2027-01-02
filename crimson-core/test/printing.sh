#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Stand-ins for CUPS's tools, saying what CUPS 2.4's say. The host's printers are never asked.
set -eu
CUPS_TEST=$(mktemp -d)
trap 'rm -rf "$CUPS_TEST"' EXIT
export CUPS_TEST
cat > "$CUPS_TEST/tool" <<'SCRIPT'
#!/bin/sh
[ "$LC_ALL" = C ] || exit 90
name=${0##*/}
{ printf '%s|' "$name" "$@"; echo; } >> "$CUPS_TEST/asked"
how=$(cat "$CUPS_TEST/how")
case "$how $name $*" in
    'stopped lpstat -p'*|'stopped lpstat -l -p'*|'stopped lpstat -o'*) echo 'lpstat: Scheduler is not running.' >&2; exit 1 ;;
    'empty lpstat -l -p') echo 'lpstat: No destinations added.' >&2; exit 1 ;;
    'empty lpstat -d') echo 'no system default destination' ;;
    'empty lpstat -o') ;;
    *' lpstat -e') echo HP_Next_Door ;;
    *' lpstat -l -p')
        printf 'printer Office is idle.  enabled since Mon Dec 29 04:20:00 2025\n\tForm mounted:\n\tDescription: Büro\n\tLocation: Saal é\n'
        printf 'printer Second disabled since Mon Dec 29 04:20:00 2025 -\n\treason unknown\n' ;;
    *' lpstat -d') echo 'system default destination: Office' ;;
    *' lpstat -o')
        echo 'Front-desk-1            comrade          12288   Mon Dec 29 04:20:00 2025'
        echo 'Office-2                comrade           1024   Mon Dec 29 04:21:00 2025' ;;
    'strike lp '*) echo 'lp: The printer is on strike.' >&2; exit 1 ;;
    'strike lpoptions '*) echo 'lpoptions: Unable to get PPD file for Second: Not Found' >&2 ;;
    *' lpoptions -p '*) printf 'PageSize/Media Size: *A4 Letter\nDuplex/2-Sided Printing: *None DuplexNoTumble\n' ;;
esac
SCRIPT
chmod +x "$CUPS_TEST/tool"
for name in lp lpstat lpoptions cancel; do ln -s tool "$CUPS_TEST/$name"; done
LC_ALL=C.UTF-8 PATH="$CUPS_TEST:$PATH" G_DEBUG=fatal-warnings "$@"
