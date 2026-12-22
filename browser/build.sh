#!/bin/sh
# Builds Crimson Online into browser/build/redstar-online.
# Arch / CachyOS: sudo pacman -S --needed vala webkitgtk-6.0 gtk4 json-glib libsoup3 libfido2 meson ninja
set -e
cd "$(dirname "$0")"
if ! command -v valac >/dev/null 2>&1 || ! pkg-config --exists webkitgtk-6.0 gtk4 json-glib-1.0 libsoup-3.0 libfido2; then
	echo "Crimson Online needs Vala, WebKitGTK 6.0, GTK 4, json-glib, libsoup 3 and libfido2 (Arch/CachyOS: sudo pacman -S vala webkitgtk-6.0 gtk4 json-glib libsoup3 libfido2)" >&2
	exit 1
fi
# a set-up build folder has build.ninja; one a failed setup left behind is set up again
[ -f build/build.ninja ] || { rm -rf build; meson setup build; }
meson compile -C build
echo "built browser/build/redstar-online"
if ! command -v gst-inspect-1.0 >/dev/null 2>&1 || ! gst-inspect-1.0 autoaudiosink >/dev/null 2>&1; then
	echo "note: for sound and video in pages install GStreamer's plugins (Arch/CachyOS: sudo pacman -S gst-plugins-good gst-plugins-bad gst-libav)"
fi
