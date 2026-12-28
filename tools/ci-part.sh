#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# One part of CI's Vala programs, as CI runs it (.github/workflows/check.yml, the "vala" job, one leg a part): built,
# tested, driven and drawn headless inside redstar-comp, the pictures written to a folder rather than a log. Each part
# is a check.sh section; .github/scripts/changes.sh picks the parts a push touched, and they run side by side.
#   tools/ci-part.sh PART [FOLDER]     FOLDER defaults to screens/PART
# Parts: gtk (the theme, the login screen, the gallery, redstar-comp's window frames), installer, utilities, shell,
# software, core, exchange, and each of our own apps by its folder's name, whose steps are ci_part in its checks.sh
# (apps/README.md, "Its checks"). Needs what CI's Arch container installs, and builds redstar-comp first if it isn't built.
set -euo pipefail
cd "$(dirname "$0")/.."
PART="${1:?which part (gtk, installer, utilities, shell, software, core, exchange, or an app in apps/)}"
OUT="${2:-screens/$PART}"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

# every picture is drawn on a wall clock that starts at the same moment (tools/visual/fixed-clock.c), so the clocks,
# calendars and "Today 09:12"s in them come out the same on every run
CLOCK_LIB="$(mktemp -d)/fixed-clock.so"
cc -shared -fPIC -O2 -o "$CLOCK_LIB" tools/visual/fixed-clock.c -ldl
fixed_clock() { LD_PRELOAD="$CLOCK_LIB" CRIMSON_FIXED_TIME=1797689700 "$@"; }   # Sat 19 Dec 2026, 14:15 UTC
# draw NAME PROGRAM ARGS...: a picture of PROGRAM, headless inside redstar-comp, to FOLDER/NAME.png
draw() { local name=$1; shift; fixed_clock crimson-gtk/test/headless.sh "$OUT/$name.png" "$@"; }
# model DIR: a component's model built without GTK, and its tests
model() {
  [ -f "$1/build-model/build.ninja" ] || { rm -rf "$1/build-model"; meson setup "$1/build-model" "$1" -Dapp=false; }
  meson compile -C "$1/build-model"
  meson test -C "$1/build-model" --print-errorlogs
}
# utility_targets TARGET...: only these of the utilities, for the parts that open one (the desktop, Software)
utility_targets() {
  [ -f utilities/build/build.ninja ] || { rm -rf utilities/build; meson setup utilities/build utilities; }
  meson compile -C utilities/build "$@"
}

# key_presser: shell/build/keys, which crimson-gtk/test/in-compositor.sh lets type into redstar-comp (the
# accessibility tests drive programs with it); only that of the desktop, for the parts that don't build all of it
key_presser() {
  [ -f shell/build/build.ninja ] || { rm -rf shell/build; meson setup shell/build shell; }
  meson compile -C shell/build keys
}

case "$PART" in
  core|gtk|installer|utilities|shell|software|exchange) ;;
  *) [[ $PART =~ ^[a-z0-9-]+$ && -f apps/$PART/checks.sh ]] || { echo "ci-part.sh: no part $PART" >&2; exit 2; } ;;
esac
# Core and signed exchange tests run without a graphical session.
[[ $PART = core || $PART = exchange ]] || [ -x compositor/build/redstar-comp ] || compositor/build.sh

case "$PART" in
core)
  crimson-core/build.sh
  meson test -C crimson-core/build --print-errorlogs
  ;;
gtk)
  crimson-gtk/build.sh
  greeter/build.sh
  meson test -C crimson-gtk/build --print-errorlogs
  meson test -C greeter/build --print-errorlogs
  # the login screen's keyboard navigation and password privacy over AT-SPI
  mkdir -p /usr/local/share/wayland-sessions
  printf '[Desktop Entry]\nName=Test\nExec=true\nType=Application\n' > /usr/local/share/wayland-sessions/crimson-test.desktop
  CRIMSON_TEST_XVFB=1 GTK_A11Y=atspi GSK_RENDERER=cairo timeout 45 xvfb-run -a dbus-run-session -- \
    python greeter/test/accessibility.py greeter/build/crimson-login
  unlink /usr/local/share/wayland-sessions/crimson-test.desktop
  # the window frames redstar-comp draws (two windows, the second active), pictured with grim
  fixed_clock compositor/test/frames-shot.sh "$OUT/frames.png"
  # the theme folder read by GTK 4 and GTK 3 themselves (inside redstar-comp, for a display)
  crimson-gtk/test/in-compositor.sh env GTK_A11Y=none dbus-run-session -- meson test -C crimson-gtk/build --print-errorlogs
  fixed_clock greeter/test/run-screenshot.sh "$OUT/login.png"
  # the gallery, dark and light; then as any other program gets it: GTK's installed "Crimson Banner" theme, none of
  # our own styling; and a main menu and a drop-down drawn on their own
  G=crimson-gtk/build/crimson-gtk-gallery
  fixed_clock crimson-gtk/test/headless.sh --pair "$OUT/gallery-dark.png" "$OUT/gallery-light.png" "$G"
  cp -r crimson-gtk/build/theme-for-tests /usr/share/themes/CrimsonBanner
  draw gallery-other $G --as-other-program
  draw gallery-other-light $G --as-other-program --light
  draw gallery-menu-window $G --as-other-program --menu "$OUT/gallery-menu.png"
  draw gallery-menu-window2 $G --as-other-program --light --menu "$OUT/gallery-menu-light.png"
  draw gallery-menu-window3 $G --menu "$OUT/gallery-menu-ours.png"
  draw gallery-drop-window $G --dropdown "$OUT/gallery-dropdown.png"
  draw gallery-drop-window2 $G --light --dropdown "$OUT/gallery-dropdown-light.png"
  draw gallery-drop-window3 $G --as-other-program --dropdown "$OUT/gallery-dropdown-other.png"
  ;;

installer)
  installer/build.sh
  meson test -C installer/build --print-errorlogs
  installer/test/ui-flow.sh installer/build
  for page in region disk keep-windows alongside encrypted manual manual-review manual-change account review installing done failed; do
    draw installer-$page installer/build/crimson-installer --sample $page
  done
  ;;

utilities)
  utilities/build.sh
  meson test -C utilities/build --print-errorlogs
  U=utilities/build
  export CRIMSON_AVATARS="$PWD/assets/avatars"   # Settings → Account's pictures to choose from
  for p in calculator clock notes voice-memos image-viewer paint settings camera screenshot screen-recorder calendar task-manager disks unpack studio sheets slides breaker minefield pong blocks chess mahjongg gems; do
    fixed_clock crimson-gtk/test/headless.sh --pair "$OUT/util-$p.png" "$OUT/util-$p-light.png" "$U/crimson-$p" --sample
  done
  draw util-unpack-empty $U/crimson-unpack
  draw util-specifications $U/crimson-task-manager --sample crimson-task-manager:specifications
  # Settings' routes take encoded page names, including on a fresh start
  for p in 'Wi-Fi%20%26%20Network' VPN 'Software%20Updates' About Taskbar 'Windows%20%26%20desktops' Notifications Tablet%20mode Displays Sound Mouse 'Power%20%26%20battery' Users Account Printers Bluetooth 'Crimson%20Online'; do
    draw "settings-${p//%20/-}" $U/crimson-settings --sample "crimson-settings:$p"
  done
  # Terminal: tabs and a split, the find bar, the profiles window, and light
  for s in window find profiles; do draw term-$s $U/crimson-terminal --sample $s; done
  draw term-light $U/crimson-terminal --sample window --light
  # Messenger: its conversations, the members' directory, the network, and joining (sample people, no network)
  for s in chats directory network first; do draw msg-$s $U/crimson-messenger --sample $s; done
  draw msg-light $U/crimson-messenger --sample chats --light
  # Video: playing, the playlist open, nothing open (Carry on watching), full screen (sample frames, no media)
  for s in playing playlist empty fullscreen; do draw video-$s $U/crimson-video --sample $s; done
  # Music: the shelf, an album, the deck, podcasts, adding one, the mini deck (sample albums, no sound or network)
  for s in shelf album deck podcasts add mini; do draw music-$s $U/crimson-music --sample $s; done
  key_presser
  crimson-gtk/test/in-compositor.sh env -u NO_AT_BRIDGE GTK_A11Y=atspi GSETTINGS_BACKEND=memory \
    dbus-run-session -- python shell/test/office-accessibility.py utilities/build
  crimson-gtk/test/in-compositor.sh env -u NO_AT_BRIDGE GTK_A11Y=atspi GSETTINGS_BACKEND=memory \
    dbus-run-session -- python shell/test/music-pages.py utilities/build
  # Writer: the minutes on real pages (a word spelt wrong), a letter all selected, a landscape page with the Layout menu, the start page, find in a table, Save as; and light
  for s in doc letter layout start find save; do draw writer-$s $U/crimson-writer --sample $s; done
  draw writer-light $U/crimson-writer --sample doc --light
  # Writer: a local model's revision to look over (Models' stand-in helper)
  CRIMSON_MODELS_HELPER=$PWD/apps/models/test/fake-helper.py FAKE_HELPER_ANSWER=$PWD/utilities/test/revision-answer.json \
    draw writer-revise $U/crimson-writer --sample revise
  # Wallpapers: found online (sample results, no network) and my own
  for s in online local; do draw wall-$s $U/crimson-wallpaper --sample $s; done
  draw wall-light $U/crimson-wallpaper --sample online --light
  # the shell's panels (the sidebar, clipboard, emoji, power) and the password prompt (sample data)
  for p in sidebar clipboard emoji power; do draw panels-$p $U/crimson-panels $p --sample; done
  draw panels-light $U/crimson-panels sidebar --sample --light
  draw panels-outputs $U/crimson-panels sidebar --sample --outputs
  # and what's playing, for real: a stand-in player with a video's wide still leaves the title its room
  crimson-gtk/test/in-compositor.sh env -u NO_AT_BRIDGE GTK_A11Y=atspi GSETTINGS_BACKEND=memory \
    dbus-run-session -- python utilities/test/now-playing.py $U/crimson-panels "$OUT/panels-now-playing.png"
  draw polkit $U/crimson-polkit-agent --sample
  # Welcome: each of its pages
  for s in hello look comfort windows browser shortcuts; do draw welcome-$s $U/crimson-welcome --sample $s; done
  # Files: its views, the Trash, a search, renaming many, connecting, narrow, and light
  for s in list grid columns split trash search rename connect narrow ask preview; do draw files-$s $U/crimson-files --sample $s; done
  draw files-light $U/crimson-files --sample list --light
  # The file chooser every program gets: opening, pictures, saving and folders, and light; then asked over D-Bus, as
  # the desktop portal asks it
  for s in open pictures save folder; do draw chooser-$s $U/crimson-file-chooser --sample $s; done
  draw chooser-light $U/crimson-file-chooser --sample save --light
  crimson-gtk/test/in-compositor.sh env -u NO_AT_BRIDGE GTK_A11Y=atspi GSETTINGS_BACKEND=memory \
    dbus-run-session -- python utilities/test/file-chooser.py $U/crimson-file-chooser
  # The print prompt: a document, a program's choices, no printers, and light; then asked over D-Bus the same way, with
  # stand-ins for CUPS's tools
  for s in document choices none; do draw print-$s $U/crimson-print --sample $s; done
  draw print-light $U/crimson-print --sample document --light
  crimson-gtk/test/in-compositor.sh env -u NO_AT_BRIDGE GTK_A11Y=atspi GSETTINGS_BACKEND=memory \
    dbus-run-session -- python utilities/test/print.py $U/crimson-print
  ;;

shell)
  # its services against its settings files and redstar-comp's lines; Start and the taskbar drawn; then crimson-shell
  # for real inside redstar-comp, with Files and Calculator open, Alt+Tab held, Task View and a search in Start
  shell/build.sh
  meson test -C shell/build --print-errorlogs
  # Also verify the build without GTK on full runs and shell dependency changes.
  if [ "${CHECK_SHELL_MODEL:-false}" = true ]; then model shell; fi
  utility_targets crimson-panels crimson-files crimson-calculator
  XDG_DATA_DIRS="$PWD/shell/test/fixtures:/usr/share" crimson-gtk/test/in-compositor.sh \
    env -u NO_AT_BRIDGE GTK_A11Y=atspi dbus-run-session -- python shell/test/accessibility.py \
    shell/build/crimson-shell utilities/build/crimson-panels
  crimson-gtk/test/in-compositor.sh dbus-run-session -- shell/test/wake-word.sh "$PWD/shell/build/crimson-shell" \
    "$OUT/shell-wake-word.png"
  XDG_DATA_DIRS="$PWD/shell/test/fixtures:/usr/share" draw shell-start shell/build/crimson-shell
  crimson-gtk/test/in-compositor.sh shell/test/in-session.sh "$OUT/shell-session.png" "$PWD/shell/build/crimson-shell" \
    "$PWD/utilities/build/crimson-files" "$PWD/utilities/build/crimson-calculator"
  # the same with Writer and Calculator, whose samples come out the same every run (Files' list fills in as it reads
  # the folder, so a picture can catch it half done), dark and light
  utility_targets crimson-writer
  for look in Dark Light; do
    CRIMSON_SESSION_THEME=$look fixed_clock crimson-gtk/test/in-compositor.sh shell/test/in-session.sh \
      "$OUT/desktop-${look,,}.png" "$PWD/shell/build/crimson-shell" "$PWD/utilities/build/crimson-writer" \
      "$PWD/utilities/build/crimson-calculator"
  done
  ;;

software)
  model software
  software/build.sh
  utility_targets crimson-settings
  key_presser
  crimson-gtk/test/in-compositor.sh env -u NO_AT_BRIDGE GTK_A11Y=atspi dbus-run-session -- \
    python shell/test/app-accessibility.py utilities/build/crimson-settings software/build/crimson-software
  for p in explore crimson categories category installed updates updating search program package busy not-free aur-detail review narrow; do
    draw sw-$p software/build/crimson-software --sample $p
  done
  for p in detail explore updates; do draw sw-$p-light software/build/crimson-software --sample $p --light; done
  ;;

exchange)
  # Planner's quotas to Council, Council's decisions back, Resources' requests and periods, signed with a throwaway key
  sh apps/exchange/test.sh
  ;;

*)
  # shellcheck source=/dev/null
  . "apps/$PART/checks.sh"
  ci_part
  ;;
esac
echo "$PART: passed; $(find "$OUT" -name '*.png' | wc -l) pictures in $OUT"
