#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# check.sh --changed: which sections a change selects (ROADMAP.md, P1). Each case gives changed files, through
# CHECK_FILES in place of git's, and the sections that must run; any other section running is a failure too.
# Run by ./check.sh.
set -uo pipefail
cd "$(dirname "$0")/.."
# every program built on crimson-gtk: the desktop's, and each of our own apps by its checks.sh
OURS=$(for f in apps/*/checks.sh; do f=${f#apps/}; echo "${f%/checks.sh}"; done | tr '
' ' ')
GTK="gtk browser installer utilities shell software $OURS"
fails=0

expect() {  # expect WHAT "FILES..." "SECTIONS..."
  local what=$1 files want got
  files=$(printf '%s\n' $2)
  want=$(printf '%s\n' $3 | sed '/^$/d' | sort | tr '\n' ' ')
  got=$(CHECK_FILES="$files" ./check.sh --changed --list | grep -E '^[a-z-]+  ' | cut -d' ' -f1 | sort | tr '\n' ' ')
  if [ "$got" = "$want" ]; then
    echo "ok: $what"
  else
    echo "FAIL: $what"; echo "  want: $want"; echo "  got:  $got"
    fails=$((fails + 1))
  fi
}

ALL=$(./check.sh --list | grep -E '^[a-z-]+  ' | cut -d' ' -f1 | tr '\n' ' ')

expect "one app: Council's window" "apps/council/src/window.vala" "council exchange"
expect "one app: Planner, whose tests take in Resources' files" "apps/planner/src/engine.vala" "planner exchange"
expect "Resources, read by Planner's tests" "apps/resources/src/store.vala" "resources planner exchange"
expect "the shared theme" "crimson-gtk/theme.vala" "$GTK"
expect "a style sheet, which the theme's own tests read" "crimson-gtk/data/deck.css" "gtk shell"
expect "a style sheet with a program's own change" "crimson-gtk/data/deck.css apps/news/src/feed.vala" "gtk shell news"
expect "a theme pack" "crimson-gtk/data/themes/harbour.cbtheme" "gtk shell packaging"
expect "the list of style sheets, compiled into every program" "crimson-gtk/data/crimson-gtk.gresource.xml" "$GTK"
expect "what draws every program's pictures" "crimson-gtk/test/headless.sh" "$GTK"
expect "the screenshot validator" "crimson-gtk/test/render.py" "$GTK checks"
expect "the session readiness probe" "shell/test/wait-window.py" "shell checks"
expect "an app's picture" "assets/apps/files.png" "gtk installer utilities shell software"
expect "shared storage" "crimson-core/storage.vala" "core council resources planner exchange utilities shell software news weather"
expect "shared diagnostics" "crimson-core/errors.vala" "core council resources planner exchange utilities shell software news weather"
expect "document versions" "crimson-core/documents.vala" "core council resources planner exchange utilities news weather"
expect "shared recovery" "crimson-core/recovery.vala" "core council resources planner exchange utilities shell software news weather"
expect "shared command runner" "crimson-core/commands.vala" "core shell utilities software browser folio lessons quizzes whiteboard models"
expect "shared update discovery" "crimson-core/updates.vala" "core shell utilities software"
expect "PackageKit discovery" "crimson-core/packagekit.vala" "core shell utilities software"
expect "sound" "crimson-core/sound.vala" "core shell utilities software models"
expect "shared printing" "crimson-core/printing.vala" "core utilities browser folio lessons quizzes whiteboard"
expect "downloads" "crimson-core/network.vala" "core news weather"
expect "linked Core build" "crimson-core/meson.build" "core council resources planner shell utilities software news weather browser folio lessons quizzes whiteboard models"
expect "Core options" "crimson-core/meson_options.txt" "core council resources planner shell utilities software news weather browser folio lessons quizzes whiteboard models"
expect "the core tests alone" "crimson-core/test/storage.vala" "core"
expect "the signed exchange" "apps/exchange/signed.vala" "council resources planner exchange"
expect "Models' client, compiled into the apps that ask a model" "apps/models/client/helper.vala" "models shell council planner utilities archive browser"
expect "Assistant system commands" "apps/models/src/system.vala" "models shell"
expect "Local app commands" "apps/models/src/desktop.vala" "models shell"
expect "Weather answers and live tiles" "apps/weather/src/forecast.vala" "weather models shell"
expect "Weather's kept alerts, read by Voice Assistant" "apps/weather/src/alerts.vala" "weather models shell"
expect "Weather's painted skies, on its live tile too" "apps/weather/src/skyart.vala" "weather shell"
expect "Voice Assistant in Models and the taskbar" "apps/models/src/speech.vala" "models shell"
expect "the installer's window, not its disk work" "installer/src/window.vala" "installer"
expect "the installer's disk selection UI test" "installer/test/diskpage.vala" "installer"
expect "the installer's disk work" "installer/crimson-install-system" "installer-disk packaging"
expect "the loop-disk test" "installer/test/backend.sh" "installer-disk"
expect "packaging" "packaging/arch/PKGBUILD" "version packaging"
expect "an app's package" "apps/planner/PKGBUILD" "planner exchange publishing apps"
expect "documentation alone, in an app too" "README.md ROADMAP.md apps/planner/README.md apps/models/PLAN.md" "docs apps"
expect "documentation outside a component" "INSTALLATION.md ROADMAP.md DESIGN.md" "docs"
expect "the principles, documentation that is checked" "PRINCIPLES.md" "principles docs"
expect "the checks themselves" "check.sh" "$ALL"
expect "the version" "VERSION" "$ALL"
expect "the compositor, which the browser's self-test runs in" "compositor/src/output.c" "compositor browser"
expect "Settings, which Software's accessibility test opens" "utilities/src/settings-power.vala" "utilities shell software"
expect "the office accessibility test, which is the utilities'" "shell/test/office-accessibility.py" "shell utilities"
expect "the test of Music's pages, which is the utilities'" "shell/test/music-pages.py" "shell utilities"
expect "the key presser the accessibility tests type with" "shell/test/keys.c" "shell utilities software"
expect "the desktop, which opens Files" "utilities/src/files.vala" "utilities shell"
expect "one app: News's feeds" "apps/news/src/feed.vala" "news"
expect "one app: Quizzes' practice" "apps/quizzes/src/practice.vala" "quizzes"
expect "one app: Lessons' packs" "apps/lessons/src/pack.vala" "lessons"
expect "one app: Whiteboard's canvas" "apps/whiteboard/src/canvas.vala" "whiteboard"
expect "one app: Folio's writer" "apps/folio/src/writer.vala" "folio"
expect "one app: Site Builder's pages" "apps/sitebuilder/src/writer.vala" "sitebuilder"
expect "the homepage template, which Site Builder takes its look from" "browser/templates/homepage/style.css" "browser sitebuilder"
expect "what plays sound and video in a site, which Site Builder shares" "browser/data/site-media.js" "browser sitebuilder theater"
expect "and where it gets them" "browser/src/media-door.vala" "browser sitebuilder"
expect "one app: Encyclopedia's reader" "apps/encyclopedia/src/zim.vala" "encyclopedia"
expect "one app: Daily Quotes' quotations" "apps/quotes/data/quotes.json" "quotes"
expect "Daily Quotes' choice of the day, on its live tile too" "apps/quotes/src/quotes.vala" "quotes shell"
expect "the pages the learning apps print on" "apps/learning/pages.vala" "quizzes lessons"
expect "Theater Mode's web page control" "apps/theater/data/couch.js" "theater"
expect "Theater Mode's shared playback controls" "utilities/src/playbackmodel.vala" "utilities shell theater"
expect "Theater Mode's shared configuration folder" "utilities/src/paths.vala" "utilities shell theater"
expect "Notes' private model" "utilities/src/notesmodel.vala" "utilities shell"
expect "Video's player, which Theater Mode plays through too" "utilities/src/videoplayer.vala" "utilities shell theater"
expect "Crimson Online's ad blocker, which Theater Mode uses too" "browser/src/adblock.c" "browser theater"
expect "what runs Cordon, there too" "browser/src/extensions.vala" "browser theater"
expect "Crimson Online's window alone" "browser/src/window.vala" "browser"
expect "Weather's package" "apps/weather/PKGBUILD" "weather publishing apps"
expect "how one app is checked" "apps/news/checks.sh" "news apps checks"
for app in $OURS; do expect "one app, by its own folder: $app" "apps/$app/src/a-new-file.vala" "$app$(case $app in council|resources|planner) echo " exchange" ;; esac)$([ "$app" = resources ] && echo " planner")"; done

[ "$fails" = 0 ] && echo "check.sh --changed: all passed" || { echo "check.sh --changed: $fails failed"; exit 1; }
