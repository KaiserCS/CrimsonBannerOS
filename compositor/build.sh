#!/bin/sh
# Builds redstar-comp into compositor/build/redstar-comp.
# Arch / CachyOS: sudo pacman -S --needed wlroots0.20 libinput wayland-protocols meson ninja xorg-xwayland xcb-util-wm cairo
set -e
cd "$(dirname "$0")"
if ! pkg-config --exists wlroots-0.20 libinput; then
	echo "redstar-comp needs wlroots 0.20 and libinput (Arch/CachyOS: sudo pacman -S wlroots0.20 libinput)" >&2
	exit 1
fi
# a set-up build folder has build.ninja; one a failed setup left behind is set up again
[ -f build/build.ninja ] || { rm -rf build; meson setup build; }
meson compile -C build
echo "built compositor/build/redstar-comp"
