#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# One part of CI's Vala programs, as CI runs it (.github/workflows/check.yml, the "vala" job, one leg a part): built,
# tested, driven and drawn headless inside redstar-comp, the pictures written to a folder rather than a log. Each part
# is a check.sh section; .github/scripts/changes.sh picks the parts a push touched, and they run side by side.
#   tools/ci-part.sh PART [FOLDER]     FOLDER defaults to screens/PART
# Parts: gtk (the theme, the login screen, the gallery, redstar-comp's window frames), installer, utilities, shell,
# software, council, resources, planner, exchange, archive, atlas, news, weather, quizzes, lessons, whiteboard, folio, sitebuilder, encyclopedia, quotes, theater, models. Needs what CI's Arch container installs, and builds
# redstar-comp first if it isn't built.
set -euo pipefail
cd "$(dirname "$0")/.."
PART="${1:?which part (gtk, installer, utilities, shell, software, council, resources, planner, exchange, archive, atlas, news, weather, quizzes, lessons, whiteboard, folio, sitebuilder, encyclopedia, quotes, theater, models)}"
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
  gtk|installer|utilities|shell|software|council|resources|planner|exchange|archive|atlas|news|weather|quizzes|lessons|whiteboard|folio|sitebuilder|encyclopedia|quotes|theater|models) ;;
  *) echo "ci-part.sh: no part $PART" >&2; exit 2 ;;
esac
# every part but the signed exchange is drawn inside redstar-comp
[ "$PART" = exchange ] || [ -x compositor/build/redstar-comp ] || compositor/build.sh

case "$PART" in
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
  draw gallery-dark $G
  draw gallery-light $G --light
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
    draw util-$p $U/crimson-$p --sample
    draw util-$p-light $U/crimson-$p --sample --light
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

council)
  model apps/council
  apps/council/build.sh
  C=apps/council/build/crimson-council
  for page in overview meeting proposal rules members history; do draw council-$page $C --example --page $page; done
  draw council-meeting-light $C --example --page meeting --light
  draw council-agenda $C --example --page meeting --scroll 0.5
  draw council-agenda-end $C --example --page meeting --scroll 1
  draw council-minutes $C --example --page minutes --scroll 0.6
  CRIMSON_MODELS_HELPER=$PWD/apps/models/test/fake-helper.py draw council-explain-motion $C --example --page proposal --local --scroll 0.4
  CRIMSON_MODELS_HELPER=$PWD/apps/models/test/fake-helper.py draw council-draft-agenda $C --example --page meeting --local --scroll 0.8
  ;;

resources)
  model apps/resources
  apps/resources/build.sh
  for page in overview stock item record count count-sheet count-check equipment equipment-upkeep equipment-capacity periods periods-close periods-closed requests record-request history setup councils; do
    draw resources-$page apps/resources/build/crimson-resources --example --page $page
  done
  draw resources-stock-light apps/resources/build/crimson-resources --example --page stock --light
  ;;

planner)
  model apps/planner
  apps/planner/build.sh
  P=apps/planner/build/crimson-planner
  for page in simple howto overview economy councils reports needs plan quotas results ledger; do draw planner-$page $P --example --page $page; done
  draw planner-results-closed $P --example --page results --period 3 --scroll 1
  draw planner-simple-closing $P --example --page simple --scroll 1
  draw planner-simple-light $P --example --page simple --light
  draw planner-plan-3 $P --example --page plan --period 3
  draw planner-explain $P --example --page plan --period 4 --explain clothing
  CRIMSON_MODELS_HELPER=$PWD/apps/planner/test/fake-helper.py draw planner-explain-locally $P --example --page plan --period 4 \
    --explain clothing --explain-locally
  CRIMSON_MODELS_HELPER=$PWD/apps/planner/test/fake-helper.py draw planner-copilot $P --example --page copilot --copilot
  CRIMSON_MODELS_HELPER=$PWD/apps/planner/test/fake-helper.py draw planner-copilot-note $P --example --page copilot --copilot --scroll 0.5
  CRIMSON_MODELS_HELPER=$PWD/apps/planner/test/fake-helper.py draw planner-copilot-drafts $P --example --page copilot \
    --copilot --scroll 1
  ;;

exchange)
  # Planner's quotas to Council, Council's decisions back, Resources' requests and periods, signed with a throwaway key
  sh apps/exchange/test.sh
  ;;

archive)
  model apps/archive
  apps/archive/build.sh
  for page in shelf find sources reader; do draw archive-$page apps/archive/build/crimson-archive --sample $page; done
  CRIMSON_MODELS_HELPER=$PWD/apps/models/test/fake-helper.py draw archive-summary apps/archive/build/crimson-archive --sample summary
  draw archive-shelf-light apps/archive/build/crimson-archive --sample shelf --light
  ;;

atlas)
  model apps/atlas
  apps/atlas/build.sh
  for page in map map-search map-street map-route map-measure maps about; do draw atlas-$page apps/atlas/build/crimson-atlas --sample $page; done
  draw atlas-map-day apps/atlas/build/crimson-atlas --sample map-street --palette day --light
  ;;

news)
  model apps/news
  apps/news/build.sh
  for page in front unread all saved feeds empty; do draw news-$page apps/news/build/crimson-news --sample $page; done
  draw news-unread-light apps/news/build/crimson-news --sample unread --light
  ;;

weather)
  model apps/weather
  apps/weather/build.sh
  # the example week (made up: nothing fetched), each page, light, metric, and a place whose forecast couldn't come
  for page in place night alerts add settings about offline; do draw weather-$page apps/weather/build/crimson-weather --sample $page; done
  draw weather-place-light apps/weather/build/crimson-weather --sample place --light --metric
  draw weather-narrow apps/weather/build/crimson-weather --sample place --size 460x1200
  draw weather-alerts-narrow apps/weather/build/crimson-weather --sample alerts --light --size 460x1200
  ;;

quizzes)
  model apps/quizzes
  apps/quizzes/build.sh
  Q=apps/quizzes/build/crimson-quizzes
  for page in questions question practise answer present presenting present-answer print; do draw quizzes-$page $Q --example --page $page; done
  draw quizzes-list $Q
  draw quizzes-question-light $Q --example --page question --light
  draw quizzes-narrow $Q --example --page question --size 420x760
  ;;

lessons)
  model apps/lessons
  apps/lessons/build.sh
  L=apps/lessons/build/crimson-lessons
  for page in courses course session dates print; do draw lessons-$page $L --example --page $page; done
  draw lessons-session-end $L --example --page session --scroll 1
  draw lessons-session-light $L --example --page session --light
  draw lessons-narrow $L --example --page session --size 420x760
  ;;

whiteboard)
  model apps/whiteboard
  apps/whiteboard/build.sh
  B=apps/whiteboard/build/crimson-whiteboard
  draw whiteboard-list $B
  draw whiteboard-board $B --example
  for page in timer dark full; do draw whiteboard-$page $B --example --page $page; done
  draw whiteboard-light $B --example --light
  draw whiteboard-narrow $B --example --page timer --size 420x760
  ;;

folio)
  # CI's container may allow no user namespaces, or none with a /proc of its own; the reader then runs without bubblewrap, as in its tests
  bwrap --unshare-all --ro-bind / / --proc /proc --dev /dev --tmpfs /tmp true 2>/dev/null || export CRIMSON_FOLIO_SANDBOX=off
  model apps/folio
  apps/folio/build.sh
  F=apps/folio/build/crimson-folio
  draw folio-home $F
  draw folio-read $F --example
  for page in comments sign pages redact find bookmarks signature details; do draw folio-$page $F --example --page $page; done
  draw folio-light $F --example --page comments --light
  draw folio-narrow $F --example --page sign --size 420x760
  draw folio-pages-narrow $F --example --page pages --light --size 420x760
  ;;

sitebuilder)
  model apps/sitebuilder
  apps/sitebuilder/build.sh
  # (CI's container allows no user namespaces for WebKit's sandbox, and its virtual screen has no graphics card)
  B="/usr/bin/env WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 WEBKIT_DISABLE_DMABUF_RENDERER=1 apps/sitebuilder/build/crimson-sitebuilder"
  # the page typed on in the real window
  apps/sitebuilder/test/run.sh
  draw sitebuilder-list $B
  for page in part site page2 new try publish; do draw sitebuilder-$page $B --example --page $page; done
  draw sitebuilder-light $B --example --page part --light
  draw sitebuilder-narrow $B --example --page part --size 420x760
  ;;

encyclopedia)
  # WebKit's own sandbox needs user namespaces, which CI's container may not allow
  export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
  model apps/encyclopedia
  apps/encyclopedia/build.sh
  crimson-gtk/test/in-compositor.sh apps/encyclopedia/build/view-test
  apps/encyclopedia/build/make-example "$OUT/example.zim"
  E="apps/encyclopedia/build/crimson-encyclopedia --sample $OUT/example.zim"
  for page in home saved get about none; do draw encyclopedia-$page $E --page $page; done
  draw encyclopedia-article $E --page article --article Printing_press
  draw encyclopedia-search $E --page search --search paper
  draw encyclopedia-light $E --page article --article Printing_press --light
  draw encyclopedia-narrow $E --page article --article Printing_press --size 420x760
  rm "$OUT/example.zim"
  ;;

quotes)
  model apps/quotes
  apps/quotes/build.sh
  Q=apps/quotes/build/crimson-quotes
  # a short quotation, and a long one where there's little room
  draw quotes-day $Q --date 2027-01-09
  draw quotes-light $Q --date 2027-01-09 --light
  draw quotes-long $Q --date 2027-01-11
  draw quotes-narrow $Q --date 2027-01-11 --size 400x620
  ;;

theater)
  model apps/theater
  apps/theater/build.sh
  T=apps/theater/build/crimson-theater
  # couch.js in a real page, then the walls gone round with the arrows
  crimson-gtk/test/in-compositor.sh env GTK_A11Y=none WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 \
    dbus-run-session -- meson test -C apps/theater/build --print-errorlogs
  apps/theater/test/navigate.sh
  # the example library (posters drawn by the program: nothing read or fetched), each page, and other screens' shapes
  for page in home films shows show music album pictures web directory settings found options keyboard film empty; do
    draw theater-$page $T --sample $page --size 1280x720
  done
  draw theater-home-4-3 $T --sample home --size 800x600
  ;;

models)
  model apps/models
  apps/models/build.sh
  M=apps/models/build/crimson-models
  F=$PWD/apps/models/test/fake-helper.py
  # a stand-in helper describes a library and writes the answers: no model, no network
  CRIMSON_MODELS_HELPER=$F draw models-library $M --page library
  CRIMSON_MODELS_HELPER=$F draw models-library-light $M --page library --light
  CRIMSON_MODELS_HELPER=$F draw models-downloading $M --page library --download Qwen3.5-4B-Q4_K_M
  CRIMSON_MODELS_HELPER=$F FAKE_HELPER=empty draw models-empty $M --page library
  CRIMSON_MODELS_HELPER=$F draw models-ask $M --page ask --sample answers
  CRIMSON_MODELS_HELPER=$F draw models-ask-stopped $M --page ask --sample stopped
  CRIMSON_MODELS_HELPER=$F draw models-conversation $M --page ask --sample conversation
  CRIMSON_MODELS_HELPER=$F FAKE_HELPER=no-runtime draw models-ask-missing $M --page ask
  CRIMSON_MODELS_HELPER=$F draw models-asking $M --page ask --ask "Why does a plan keep a stock buffer?"
  CRIMSON_MODELS_HELPER=$F draw models-assistant $M --page assistant
  CRIMSON_MODELS_HELPER=$F FAKE_HELPER=no-runtime draw models-assistant-missing $M --page assistant --light
  CRIMSON_MODELS_HELPER=$F draw models-how $M --page how
  ;;

*) echo "ci-part.sh: no part $PART" >&2; exit 2 ;;
esac
echo "$PART: passed; $(find "$OUT" -name '*.png' | wc -l) pictures in $OUT"
