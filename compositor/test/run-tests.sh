#!/bin/sh
# Runs redstar-comp on wlroots' virtual screen (no monitor or GPU needed) with two test clients:
#   comptest    an X11 client (through Xwayland, like the Red Star shell): frames, placement, work area, snapping…
#   nativetest  a native Wayland window, checked through the shell's connection (taskbar list, commands, positions)
#   titlebar-shot  the title bars drawn on their own (titlebar.c, without wlroots)
#   blurtest    the softened background behind glass (glassblur.c), in a scene of its own
#   inputtest   a virtual keyboard and mouse: Alt+Tab and the other shortcuts, menus closing on outside clicks,
#               title-bar double-click and buttons, menus that reach past their window
#   edgetest    faults that ended the session or got in the way: menus, locking, X11 windows shown again, an unplugged screen
#   pentouchtest  a simulated pen tablet and touchscreen: as themselves, as a mouse, and at the lock screen
#   compositor/test/run-tests.sh [path/to/redstar-comp]
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
COMP="${1:-$HERE/../build/redstar-comp}"
[ -x "$COMP" ] || { echo "build redstar-comp first (compositor/build.sh)" >&2; exit 1; }
WORK="$(mktemp -d)"
chmod 700 "$WORK"
trap 'rm -rf "$WORK"' EXIT

gcc -O2 -Wall -Wextra -Werror -o "$WORK/comptest" "$HERE/comptest.c" -lX11
WP="$(pkg-config --variable=pkgdatadir wayland-protocols)"
for x in "$WP/stable/xdg-shell/xdg-shell.xml" "$WP/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml" "$WP/unstable/xdg-foreign/xdg-foreign-unstable-v2.xml"; do
	n="$(basename "$x" .xml)"
	wayland-scanner client-header "$x" "$WORK/$n-client-protocol.h"
	wayland-scanner private-code "$x" "$WORK/$n-protocol.c"
done
gcc -O2 -Wall -Wextra -Werror -I"$WORK" -o "$WORK/nativetest" "$HERE/nativetest.c" "$WORK"/*-protocol.c $(pkg-config --cflags --libs wayland-client)
gcc -O2 -Wall -Wextra -Werror -I"$WORK" -o "$WORK/inputtest" "$HERE/inputtest.c" "$WORK"/*-protocol.c $(pkg-config --cflags --libs wayland-client xkbcommon)
mkdir "$WORK/tablet"
wayland-scanner client-header "$WP/stable/tablet/tablet-v2.xml" "$WORK/tablet/tablet-v2-client-protocol.h"
wayland-scanner private-code "$WP/stable/tablet/tablet-v2.xml" "$WORK/tablet/tablet-v2.c"
gcc -O2 -Wall -Wextra -Werror -I"$WORK" -I"$WORK/tablet" -o "$WORK/pentouchtest" "$HERE/pentouchtest.c" "$WORK/tablet/tablet-v2.c" "$WORK"/xdg-*-protocol.c \
	$(pkg-config --cflags --libs wayland-client) -lm
gcc -O2 -Wall -Wextra -Werror -o "$WORK/refreshprobe" "$HERE/refreshprobe.c" $(pkg-config --cflags --libs wayland-client)
for proto in ext-image-capture-source ext-image-copy-capture ext-foreign-toplevel-list; do
	xml="$WP/staging/$proto/$proto-v1.xml"
	wayland-scanner client-header "$xml" "$WORK/$proto.h"
	wayland-scanner private-code "$xml" "$WORK/$proto.c"
done
lock="$WP/staging/ext-session-lock/ext-session-lock-v1.xml"
wayland-scanner client-header "$lock" "$WORK/ext-session-lock-v1-client-protocol.h"
wayland-scanner private-code "$lock" "$WORK/lock.c"
gcc -O2 -Wall -Wextra -Werror -I"$WORK" -o "$WORK/locktest" "$HERE/locktest.c" "$WORK/lock.c" "$WORK"/ext-*.c -lX11 $(pkg-config --cflags --libs wayland-client)
wayland-scanner client-header "$HERE/../protocols/wlr-layer-shell-unstable-v1.xml" "$WORK/wlr-layer-shell.h"
wayland-scanner private-code "$HERE/../protocols/wlr-layer-shell-unstable-v1.xml" "$WORK/wlr-layer-shell.c"
wayland-scanner client-header "$WP/unstable/text-input/text-input-unstable-v3.xml" "$WORK/text-input-unstable-v3.h"
wayland-scanner private-code "$WP/unstable/text-input/text-input-unstable-v3.xml" "$WORK/text-input.c"
gcc -O2 -Wall -Wextra -Werror -I"$WORK" -o "$WORK/edgetest" "$HERE/edgetest.c" "$WORK/text-input.c" "$WORK/wlr-layer-shell.c" "$WORK"/xdg-*-protocol.c "$WORK"/ext-*.c \
	-lX11 $(pkg-config --cflags --libs wayland-client xkbcommon)
# a second redstar-comp as a window inside the first (like the AppImage on KDE), with the probe inside it
cat > "$WORK/nested.sh" <<NESTED
#!/bin/sh
host="\$REDSTAR_COMP_SOCKET"
unset DISPLAY REDSTAR_COMP_SOCKET WLR_BACKENDS   # else it would be another headless one, not a window
"$COMP" -- "$WORK/refreshprobe" 2>"$WORK/nested.log" || exit
# …and as an ordinary window that's resized
REDSTAR_TEST_HOST_SOCKET="\$host" exec "$COMP" -w -- "$WORK/refreshprobe" 2>>"$WORK/nested.log"
NESTED
chmod +x "$WORK/nested.sh"

mkdir -p "$WORK/runtime" "$WORK/config"
chmod 700 "$WORK/runtime"
unset DISPLAY WAYLAND_DISPLAY
export XDG_RUNTIME_DIR="$WORK/runtime" XDG_CONFIG_HOME="$WORK/config"
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 WLR_HEADLESS_OUTPUTS=1 REDSTAR_SHADOWS=1 REDSTAR_TEST_HOTPLUG=1
status=0
# the title bars drawn on their own (titlebar.c, no wlroots): drawn, as big as asked, rounded at the top
gcc -std=c11 -O2 -Wall -Wextra -Werror -o "$WORK/titlebar-shot" "$HERE/titlebar-shot.c" "$HERE/../titlebar.c" \
	$(pkg-config --cflags --libs cairo cairo-ft fontconfig) -lm
"$WORK/titlebar-shot" "$WORK/titlebars.png" || exit 1
echo "--- behind glass ---"
gcc -std=c11 -D_POSIX_C_SOURCE=200809L -DWLR_USE_UNSTABLE -O2 -Wall -Wextra -Werror -o "$WORK/blurtest" "$HERE/blurtest.c" "$HERE/../glassblur.c" \
	$(pkg-config --cflags --libs wlroots-0.20 wayland-server pixman-1 libdrm) -lm
timeout 60 "$WORK/blurtest" || exit 1
REDSTAR_TEST_CAPTURE="$WORK/locktest" WLR_HEADLESS_OUTPUTS=2 timeout 20 "$COMP" -- "$WORK/locktest" 2>"$WORK/lock.log" || { tail -40 "$WORK/lock.log"; exit 1; }
timeout 60 "$COMP" -- "$WORK/pentouchtest" 2>"$WORK/pentouch.log" || { tail -40 "$WORK/pentouch.log"; exit 1; }
echo "--- edges ---"
REDSTAR_TRUSTED_INPUT="$WORK/edgetest" REDSTAR_TEST_CAPTURE="$WORK/edgetest" timeout 60 "$COMP" -- "$WORK/edgetest" 2>"$WORK/edge.log" || { tail -40 "$WORK/edge.log"; exit 1; }
# exec keeps the session PID for the native client that tests shell-only thumbnails.
REDSTAR_TRUSTED_INPUT="$WORK/inputtest" timeout 150 "$COMP" -- sh -c '"$1" && echo "--- keyboard and mouse ---" && "$3" && echo "--- nested (a window on another desktop) ---" && "$4" && echo "--- native Wayland window ---" && exec "$2"' \
	sh "$WORK/comptest" "$WORK/nativetest" "$WORK/inputtest" "$WORK/nested.sh" \
	2>"$WORK/comp.log" || status=$?
# a GPU renderer that can't be made (like GL on a VM without 3D graphics): redstar-comp falls back to drawing in
# software. Asking for Vulkan where there's no Vulkan driver makes wlroots fail the same way.
if [ "$status" = 0 ]; then
	WLR_RENDERER=vulkan timeout 30 "$COMP" -- true 2>"$WORK/fallback.log" || true
	if grep -q "drawing in software" "$WORK/fallback.log"; then
		if grep -q "no renderer" "$WORK/fallback.log"; then
			echo "FAIL the software fallback didn't start"; tail -n 20 "$WORK/fallback.log"; status=1
		else echo "ok   software drawing when GPU drawing isn't available"; fi
	elif grep -q "no renderer" "$WORK/fallback.log"; then
		echo "FAIL no software fallback for the renderer"; tail -n 20 "$WORK/fallback.log"; status=1
	else echo "skip software fallback (Vulkan works here, so there's nothing to fall back from)"; fi
fi
if [ "$status" != 0 ]; then
	echo "---- redstar-comp log ----"
	tail -n 60 "$WORK/comp.log"
	[ -s "$WORK/nested.log" ] && { echo "---- nested redstar-comp log ----"; tail -n 30 "$WORK/nested.log"; }
fi
exit "$status"
