#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Reject an explicit bad file before GTK, automatic selection or imports.
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work" XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/data"
unset DISPLAY WAYLAND_DISPLAY
app=$1
file="$work/private-name.json"
reject() {
    status=0
    "$app" "$file" >"$work/out" 2>"$work/err" || status=$?
    test "$status" = 1
    test ! -s "$work/out"
    printf "Couldn't open the document. %s\n" "$1" | cmp - "$work/err"
    test ! -e "$HOME/Documents"
    test ! -e "$XDG_CONFIG_HOME"
}
reject "Check the file location and reconnect the drive if needed."
printf '{"private-content":' > "$file"
reject "Check the document format or try a backup copy."
printf '{}\000private-content' > "$file"
reject "Choose a UTF-8 file without embedded zero bytes."
key=version
if [ "${app##*/}" = crimson-council ]; then key=format_version; fi
for version in 999 4294967297 '"1"' 1.5 null; do
    printf '{"format":"%s","%s":%s,"products":[]}' "${app##*/}" "$key" "$version" > "$file"
    cp "$file" "$work/original"
    case "$version" in
        999|4294967297) reject "A newer version wrote this file. Update the application to open it." ;;
        *) reject "The document version is invalid. Check the original or try a backup copy." ;;
    esac
    cmp "$work/original" "$file"
done
if [ "${app##*/}" = crimson-planner ]; then
    mkdir -p "$HOME/Documents/Plans"
    cp "$file" "$HOME/Documents/Plans/recent.plan.json"
    status=0
    "$app" --take-in "$work/report.csv" >"$work/out" 2>"$work/import-err" || status=$?
    test "$status" = 1
    cmp "$work/err" "$work/import-err"
    cmp "$file" "$HOME/Documents/Plans/recent.plan.json"
fi
