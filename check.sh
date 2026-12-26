#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds Crimson Banner OS and runs its automated checks. Plain ./check.sh is the authoritative local run: every check
# whose tools and libraries are installed, each skipped one named with the reason. The same checks run on GitHub for
# every pull request (.github/workflows/check.yml).
#   ./check.sh                     everything that can run here
#   ./check.sh --list              what would run, section by section, and what's missing for the rest
#   ./check.sh --quick             the static and consistency checks only (seconds)
#   ./check.sh --changed [RANGE]   the sections whose files changed: in RANGE (git's A..B), or else since this
#                                  branch left its upstream (or origin/main), with uncommitted and new files
#   ./check.sh --app NAME          one section (planner, utilities, shell, ...: --list names them); can be repeated
#   ./check.sh --only KINDS        only these kinds, comma-separated: static, unit, desktop, ui, screenshot, disk
#   ./check.sh --strict            fail when a check can't run here, rather than skipping it
#   ./check.sh --packages          also build the Arch packages into Crimson Banner's pacman repository (tools/repo.sh;
#                                  signed once tools/repo.sh key has made the key, else unsigned)
# Each check's output goes to .check/ (the last run only) and is shown when it fails, with the command that repeats
# it. A section stops at its first failure; the others still run. .check/summary.tsv records every check's outcome
# and time.
set -uo pipefail
cd "$(dirname "$0")"

usage() { sed -n '3,18p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "check.sh: $1" >&2; echo "(./check.sh --help lists the options)" >&2; exit 2; }

PACKAGES=0 STRICT=0 LIST=0 CHANGED=0 RANGE="" ONLY=""
APPS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --packages) PACKAGES=1 ;;
    --strict) STRICT=1 ;;
    --list) LIST=1 ;;
    --quick) ONLY="static" ;;
    --only) [ $# -gt 1 ] || die "--only needs kinds, such as unit,screenshot"; ONLY="$2"; shift ;;
    --only=*) ONLY="${1#--only=}" ;;
    --app) [ $# -gt 1 ] || die "--app needs a section's name"; APPS+=("$2"); shift ;;
    --app=*) APPS+=("${1#--app=}") ;;
    --changed) CHANGED=1; if [ $# -gt 1 ] && [ "${2#-}" = "$2" ]; then RANGE="$2"; shift; fi ;;
    --changed=*) CHANGED=1; RANGE="${1#--changed=}" ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option $1" ;;
  esac
  shift
done

# ── the kinds of check ──
KINDS_ALL="static unit desktop ui screenshot disk packages"
if [ -n "$ONLY" ]; then
  KINDS=" ${ONLY//,/ } "
  for k in $KINDS; do case " $KINDS_ALL " in *" $k "*) ;; *) die "unknown kind $k (kinds: ${KINDS_ALL% packages})" ;; esac; done
else
  KINDS=" static unit desktop ui screenshot disk "
fi
[ "$PACKAGES" = 1 ] && KINDS="$KINDS packages "
selected() { [ "$1" = build ] || case "$KINDS" in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

# ── the sections: name, the kinds of check in it, its title, and the files it checks (for --changed) ──
SECTIONS=()
declare -A TITLE SKINDS PATHS
section() { SECTIONS+=("$1"); SKINDS[$1]=" $2 "; TITLE[$1]=$3; PATHS[$1]=$4; }
# what every GTK program is built with
GTK_SHARED='^(crimson-gtk/|vapi/)'
# of those, the files no other program's checks depend on: the style sheets (crimson-gtk's own tests read every rule, and
# the desktop is drawn with them), the theme packs, the gallery and tools, and their tests. They select only the gtk,
# shell and packaging sections; any other file in crimson-gtk/, a new one too, selects every program
GTK_OWN='^crimson-gtk/(data/([^/]+\.css$|squeekboard/|themes/)|(gallery|make-theme|theme-tool)\.vala$|test/[^/]+\.(vala|c)$)'
# the pictures and sounds in assets/, and the programs built with them
ASSETS='^assets/'
section version     "static"                  "Version (VERSION, tools/version.sh)"            '^(VERSION$|tools/(version|release|test-version)\.sh$|packaging/arch/PKGBUILD$)'
section greeter-scripts "static unit"         "Login screen scripts (packaging/greeter)"       '^(packaging/greeter/|tools/test-greeter\.sh$)'
section publishing  "static unit"             "Publishing apps, updates and ISOs"             '^(tools/|browser/hub/|intranet/|\.github/scripts/iso-|packaging/crimson-(apps-)?repo$|apps/[^/]+/PKGBUILD$)'
section models      "unit screenshot"         "Models (apps/models)"                           "$GTK_SHARED|^apps/models/|^apps/weather/src/(forecast|alerts)\.vala$"
section principles  "static unit"             "Principles and the network's settings"         '^(PRINCIPLES\.md$|tools/test-principles\.sh$|packaging/network/)'
section docs        "static"                  "Guides (every .md file)"                      '(\.md|^tools/test-links\.py)$'
section icons       "static"                  "Icon theme (icons/CrimsonBanner)"               '^(icons/|tools/test-icon-theme\.sh$)'
section compositor  "desktop"                 "Wayland compositor (compositor/)"               '^compositor/'
section browser     "unit desktop"            "Crimson Online (browser/)"                      "$GTK_SHARED|^(browser/|compositor/|apps/models/(client/|helper\.py$))"
section gtk         "unit ui screenshot"      "GTK theme and login screen (crimson-gtk/, greeter/)" "$GTK_SHARED|$ASSETS|^greeter/"
section installer   "unit ui screenshot"      "Installer (installer/)"                         "$GTK_SHARED|$ASSETS|^installer/(src/|data/|meson\.build$|build\.sh$|test/(ui-flow\.sh|unit\.vala)$)"
section installer-disk "disk"                 "Installer's disk work (crimson-install-system)" '^installer/(crimson-install-system|test/backend\.sh)$'
section utilities   "unit screenshot"         "Utilities (utilities/)"                         "$GTK_SHARED|$ASSETS|^(utilities|apps/models/client)/|^shell/test/(office-accessibility\.py|music-pages\.py|keys\.c)$"
section shell       "unit desktop"            "Desktop (shell/)"                               "$GTK_SHARED|$ASSETS|^(shell/|utilities/|apps/quotes/src/quotes\.vala$|apps/weather/src/(forecast|alerts|skyart)\.vala$|apps/models/(client/helper|src/(assistant|desktop|system|speech|microphone))\.vala$)"
section council     "unit screenshot"         "Council (apps/council)"                         "$GTK_SHARED|^apps/(council|exchange|models/client)/"
section resources   "unit screenshot"         "Resources (apps/resources)"                     "$GTK_SHARED|^apps/(resources|exchange)/"
section planner     "unit screenshot"         "Planner (apps/planner)"                         "$GTK_SHARED|^apps/(planner|exchange|resources|models/client)/"
section exchange    "unit"                    "Signed files between the apps (apps/exchange)"  '^apps/(exchange|planner|resources|council)/'
section archive     "unit screenshot"         "People's Archive (apps/archive)"                "$GTK_SHARED|^apps/(archive|models/client)/"
section atlas       "unit screenshot"         "Atlas (apps/atlas)"                             "$GTK_SHARED|^apps/atlas/"
section news        "unit screenshot"         "News (apps/news)"                               "$GTK_SHARED|^apps/news/"
section weather     "unit screenshot"         "Weather (apps/weather)"                         "$GTK_SHARED|^apps/weather/"
section quizzes     "unit screenshot"         "Quizzes (apps/quizzes)"                         "$GTK_SHARED|^apps/(quizzes|learning)/"
section lessons     "unit screenshot"         "Lessons (apps/lessons)"                         "$GTK_SHARED|^apps/(lessons|learning)/"
section whiteboard  "unit screenshot"         "Whiteboard (apps/whiteboard)"                   "$GTK_SHARED|^apps/whiteboard/"
section folio       "unit screenshot"         "Folio (apps/folio)"                             "$GTK_SHARED|^apps/folio/"
section sitebuilder "unit ui screenshot"      "Site Builder (apps/sitebuilder)"                "$GTK_SHARED|^apps/sitebuilder/|^browser/templates/homepage/|^browser/(data/site-media\.js|src/media-door\.vala)$"
section encyclopedia "unit ui screenshot"     "Encyclopedia (apps/encyclopedia)"               "$GTK_SHARED|^apps/encyclopedia/"
section quotes      "unit screenshot"         "Daily Quotes (apps/quotes)"                     "$GTK_SHARED|^apps/quotes/"
section theater     "unit ui screenshot"      "Theater Mode (apps/theater)"                    "$GTK_SHARED|^apps/theater/|^utilities/src/(model|videomodel|musicmodel|videoplayer|mpris)\.vala$|^browser/(vapi/|data/|src/(playback\.vala|(store|util|adblock|filters)\.[ch])$)"
section software    "unit screenshot"         "Software (software/)"                           "$GTK_SHARED|$ASSETS|^software/|^utilities/src/settings|^shell/test/(app-accessibility\.py|keys\.c)$"
section sounds      "unit"                    "System sounds (tools/make-sounds.py)"           '^(assets/sounds/|tools/make-sounds\.py$)'
section checks      "unit"                    "check.sh's selection of sections"              '^(check\.sh|tools/test-check-selection\.sh)$'
section packaging   "static packages"         "Arch packaging"                                 '^(packaging/|iso/|install-arch\.sh$|tools/(repo|iso)\.sh$|installer/crimson-install-system$|\.github/scripts/iso-|crimson-gtk/data/themes/)'

# ── which sections ──
declare -A WANT
if [ ${#APPS[@]} -eq 0 ] && [ "$CHANGED" = 0 ]; then
  for s in "${SECTIONS[@]}"; do WANT[$s]=1; done
fi
for a in "${APPS[@]}"; do
  [ -n "${TITLE[$a]+x}" ] || die "no section $a (sections: ${SECTIONS[*]})"
  WANT[$a]=1
done
if [ "$CHANGED" = 1 ]; then
  if [ -z "$RANGE" ]; then
    base=$(git merge-base HEAD '@{upstream}' 2>/dev/null || git merge-base HEAD origin/main 2>/dev/null || git rev-parse HEAD)
    RANGE="$base..HEAD"
  fi
  readable=1
  if [ -n "${CHECK_FILES+x}" ]; then
    # the changed files given, one a line, in place of git's (tools/test-check-selection.sh)
    files=$CHECK_FILES
    RANGE="given"
  elif files=$(git diff --name-only "$RANGE" 2>/dev/null); then
    files=$(printf '%s\n%s\n%s\n' "$files" "$(git diff --name-only HEAD)" "$(git ls-files --others --exclude-standard)")
  else
    readable=0
  fi
  if [ "$readable" = 0 ]; then
    echo "check.sh: can't read the range $RANGE, so everything is checked"
    for s in "${SECTIONS[@]}"; do WANT[$s]=1; done
  else
    files=$(printf '%s\n' "$files" | sort -u | sed '/^$/d')
    echo "Changed ($RANGE, with what isn't committed):"
    printf '%s\n' "${files:-(nothing)}" | sed 's/^/  /' | head -n 40
    if printf '%s\n' "$files" | grep -qE '^(check\.sh|VERSION)$'; then
      echo "check.sh or VERSION changed, so everything is checked"
      for s in "${SECTIONS[@]}"; do WANT[$s]=1; done
    else
      # documentation selects only the check of its links, wherever it is, except the principles, which have their own
      code=$(printf '%s\n' "$files" | grep -vE '\.md$'; printf '%s\n' "$files" | grep -E '^PRINCIPLES\.md$')
      shared=$(printf '%s\n' "$code" | grep -vE "$GTK_OWN")
      for s in "${SECTIONS[@]}"; do
        case "$s" in gtk|shell|packaging) those=$code ;; docs) those=$files ;; *) those=$shared ;; esac
        printf '%s\n' "$those" | grep -qE "${PATHS[$s]}" && WANT[$s]=1
      done
    fi
  fi
fi

# a section runs when it's wanted and has a kind of check that's selected
runs() {
  [ -n "${WANT[$1]+x}" ] || return 1
  local k
  for k in ${SKINDS[$1]}; do selected "$k" && return 0; done
  return 1
}

# ── recording ──
LOGS=.check
if [ "$LIST" = 0 ]; then
  rm -rf "$LOGS"
  mkdir -p "$LOGS"
  printf 'outcome\tseconds\tsection\tcheck\tnote\n' > "$LOGS/summary.tsv"
fi
if [ -t 1 ]; then GREEN=$'\033[32m' RED=$'\033[31m' DIM=$'\033[2m' OFF=$'\033[0m'; else GREEN="" RED="" DIM="" OFF=""; fi
N=0 PASSED=0 FAILED=0 SKIPPED=0
FAILURES=() SKIPS=()
SEC="" SEC_FAILED=""
STARTED=$EPOCHREALTIME

seconds() { awk -v a="$1" -v b="$EPOCHREALTIME" 'BEGIN { printf "%.1f", b - a }'; }
slug() { printf '%s' "$1" | tr -c 'A-Za-z0-9' '-' | tr -s '-' | cut -c1-60; }
# a command as it's typed again: plain words as they are, anything else in single quotes
quoted() {
  local q="" a
  for a in "$@"; do
    if [[ $a =~ ^[A-Za-z0-9_./=:,+@%-]+$ ]]; then q+="$a "; else q+="'${a//\'/\'\\\'\'}' "; fi
  done
  printf '%s' "${q% }"
}
record() {  # record OUTCOME SECONDS CHECK NOTE
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$SEC" "$3" "$4" >> "$LOGS/summary.tsv"
}

skip() {  # skip WHAT REASON: a check, or a whole section, that can't run here
  if [ "$LIST" = 1 ]; then printf '    %s(skipped here: %s)%s\n' "$DIM" "$2" "$OFF"; return 0; fi
  SKIPPED=$((SKIPPED + 1))
  SKIPS+=("${TITLE[$SEC]}: $1 — $2")
  record skipped 0 "$1" "$2"
  printf '  %s– %s: skipped, %s%s\n' "$DIM" "$1" "$2" "$OFF"
}

# check KIND NAME COMMAND...: run one check, its output captured; exit status 77 means it can't run here
check() {
  local kind=$1 name=$2; shift 2
  selected "$kind" || return 0
  if [ "$LIST" = 1 ]; then printf '    %-10s %s\n' "$kind" "$name"; return 0; fi
  if [ -n "$SEC_FAILED" ]; then skip "$name" "after \"$SEC_FAILED\" failed"; return 1; fi
  N=$((N + 1))
  local log start code t
  log="$LOGS/$(printf '%03d' "$N")-$(slug "$SEC-$name").log"
  start=$EPOCHREALTIME
  "$@" > "$log" 2>&1 < /dev/null
  code=$?
  t=$(seconds "$start")
  if [ "$code" = 0 ]; then
    PASSED=$((PASSED + 1))
    record passed "$t" "$name" ""
    printf '  %s✔%s %s %s%s s%s\n' "$GREEN" "$OFF" "$name" "$DIM" "$t" "$OFF"
    return 0
  fi
  if [ "$code" = 77 ]; then
    skip "$name" "$(grep -v '^\s*$' "$log" | tail -n 1)"
    return 1
  fi
  FAILED=$((FAILED + 1))
  SEC_FAILED=$name
  local again
  again=$(quoted "$@")
  FAILURES+=("${TITLE[$SEC]}: $name|$again|$log")
  record failed "$t" "$name" "$again"
  printf '  %s✘ %s%s %s(exit %s, %s s)%s\n' "$RED" "$name" "$OFF" "$DIM" "$code" "$t" "$OFF"
  tail -n 60 "$log" | sed 's/^/      /'
  printf '      %sRepeat: %s%s\n      %sOutput: %s%s\n' "$DIM" "$again" "$OFF" "$DIM" "$log" "$OFF"
  return 1
}

# requires REASON CONDITION...: the section runs only where CONDITION holds; otherwise it's skipped with REASON
requires() {
  local reason=$1; shift
  "$@" && return 0
  skip "the whole section" "$reason"
  [ "$LIST" = 1 ]
}

has_pkgs() { pkg-config --exists "$@" 2>/dev/null; }
# needs_pkgs PKG...: a section's libraries, by pkg-config name, with a version where one is needed ('nettle >= 4.0');
# the section is skipped, naming those missing, unless all are there
needs_pkgs() {
  local missing=() p
  for p in "$@"; do pkg-config --exists "$p" 2>/dev/null || missing+=("$p"); done
  [ ${#missing[@]} -eq 0 ] && return 0
  local list
  list=$(printf '%s, ' "${missing[@]}")
  skip "the whole section" "pkg-config can't find ${list%, }"
  [ "$LIST" = 1 ]
}
has() { local c; for c in "$@"; do command -v "$c" > /dev/null 2>&1 || return 1; done; }
COMP=compositor/build/redstar-comp
COMP_BROKEN=""
# with_comp KIND WHAT: whether the checks of that kind that need redstar-comp can run (a skip says why not)
with_comp() {
  selected "$1" || return 1
  [ "$LIST" = 1 ] && return 0
  if [ -n "$COMP_BROKEN" ]; then skip "$2" "redstar-comp didn't build"; return 1; fi
  if [ ! -x "$COMP" ]; then skip "$2" "it's drawn inside redstar-comp, which isn't built (the compositor section builds it)"; return 1; fi
  return 0
}
# shot NAME PROGRAM ARGS...: a program drawn headless inside redstar-comp
shot() { local name=$1; shift; check screenshot "$name" crimson-gtk/test/headless.sh "$LOGS/screen.png" "$@"; }
# build_and_test NAME DIR: a Meson component built with its build.sh, then its tests
build_and_test() {
  check build "$1: build" "$2/build.sh" || return 1
  check unit "$1: tests" meson test -C "$2/build" --print-errorlogs
}
GTK_NEEDS="it needs Vala, GTK 4, json-glib and meson — Arch/CachyOS: pacman -S vala gtk4 json-glib meson"
gtk_ok() { has_pkgs gtk4 json-glib-1.0 && has valac meson; }
WEB_NEEDS="it needs libsoup3, libxml2 and libarchive — Arch/CachyOS: pacman -S libsoup3 libxml2 libarchive"
web_ok() { gtk_ok && has_pkgs libsoup-3.0 libxml-2.0 libarchive; }
FEEDS_NEEDS="it needs libsoup3 and libxml2 — Arch/CachyOS: pacman -S libsoup3 libxml2"
feeds_ok() { gtk_ok && has_pkgs libsoup-3.0 libxml-2.0; }

# ── the checks, section by section ──
sec_version() {
  check static "tools/test-version.sh" tools/test-version.sh
  check static "the PKGBUILD's pkgver is VERSION" bash -c '[ "$(sed -n "s/^pkgver=//p" packaging/arch/PKGBUILD)" = "$(tools/version.sh --base)" ] || { echo "packaging/arch/PKGBUILD'"'"'s pkgver isn'"'"'t VERSION ($(tools/version.sh --base)): tools/release.sh sets both"; exit 1; }'
}

sec_greeter-scripts() {
  check static "crimson-greeter, crimson-greeter-setup and the Switch user scripts parse" bash -c 'sh -n packaging/greeter/crimson-greeter && bash -n packaging/greeter/crimson-greeter-setup && sh -n packaging/greeter/crimson-greeter-switch && sh -n packaging/greeter/crimson-switch-user'
  check unit "tools/test-greeter.sh" tools/test-greeter.sh
}

sec_publishing() {
  check static "the publishing, ISO and repository scripts parse" bash -c 'for f in .github/scripts/iso-install-test.sh .github/scripts/iso-snapshot-test.sh .github/scripts/iso-recovery-guest.sh .github/scripts/iso-live-restore.sh tools/publish-app.sh tools/publish-os.sh tools/publish-hub.sh tools/lib/gh-release.sh tools/lib/portable.sh packaging/crimson-repo tools/split-iso.sh; do bash -n "$f" || exit 1; done; sh -n packaging/crimson-apps-repo && sh -n tools/merge-iso.sh'
  check static "every app's PKGBUILD parses" bash -c 'for f in apps/*/PKGBUILD; do bash -n "$f" || exit 1; done'
  check unit "tools/test-install-updates.sh" bash tools/test-install-updates.sh
  check unit "tools/test-signing-key.sh" tools/test-signing-key.sh
  check unit "tools/test-root-recovery.sh" tools/test-root-recovery.sh
  check unit "tools/test-release-gate.py" python3 tools/test-release-gate.py
  if has openssl; then check unit "the intranet hub's listing (tools/test-intranet-hub.py)" python3 tools/test-intranet-hub.py
  else skip "the intranet hub's listing" "it needs openssl"; fi
  check unit "tools/test-ext4-recovery.py" python3 tools/test-ext4-recovery.py
  check unit "tools/test-update-space.py" python3 tools/test-update-space.py
  check unit "tools/test-hardware-report.py" python3 tools/test-hardware-report.py
  check unit "tools/test-publish-app.sh" tools/test-publish-app.sh
  check unit "packages for any processor (tools/test-portable.sh)" tools/test-portable.sh
  check unit "ISOs split and joined (tools/test-split-iso.sh)" tools/test-split-iso.sh
}

sec_models() {
  # the helper is Python's standard library: its tests run anywhere, before the window's build
  check unit "downloads, imports and answers (test_models.py)" python3 -B apps/models/test_models.py
  check unit "the helper against a stand-in llama-server (test_helper.py)" python3 -B apps/models/test_helper.py
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Models" apps/models || return 0
  if with_comp screenshot "Models drawn"; then
    CRIMSON_MODELS_HELPER="$PWD/apps/models/test/fake-helper.py" shot "the library drawn, with a stand-in helper" \
      apps/models/build/crimson-models --page library
    CRIMSON_MODELS_HELPER="$PWD/apps/models/test/fake-helper.py" shot "answers drawn, with a stand-in helper" \
      apps/models/build/crimson-models --page ask --sample answers
  fi
}

sec_principles() {
  check static "PRINCIPLES.md's scores, tables and review dates (tools/test-principles.sh)" tools/test-principles.sh
  check unit "the Crimson Banner network's settings (packaging/network/test.sh)" packaging/network/test.sh
}

sec_docs() {
  check static "the guides' links lead somewhere (tools/test-links.py)" python3 tools/test-links.py
}

sec_icons() {
  check static "the icon theme is whole (tools/test-icon-theme.sh)" tools/test-icon-theme.sh
}

sec_compositor() {
  requires "it needs wlroots 0.20, meson and Xwayland — Arch/CachyOS: pacman -S wlroots0.20 meson xorg-xwayland" \
    eval 'has_pkgs wlroots-0.20 && has meson Xwayland' || return 0
  check build "redstar-comp: build" compositor/build.sh || { COMP_BROKEN=1; return 0; }
  check desktop "the three test clients (compositor/test/run-tests.sh)" compositor/test/run-tests.sh
}

sec_browser() {
  requires "it needs Vala, WebKitGTK 6.0, GTK 4, json-glib, libsoup 3, libfido2, libsecret and meson — Arch/CachyOS: pacman -S vala webkitgtk-6.0 gtk4 json-glib libsoup3 libfido2 libsecret meson" \
    eval 'has_pkgs webkitgtk-6.0 gtk4 json-glib-1.0 libsoup-3.0 libfido2 libsecret-1 && has valac meson' || return 0
  build_and_test "Crimson Online" browser || return 0
  if has gnome-keyring-daemon dbus-run-session; then
    check build "saved passwords in a real keyring (browser/test/keyring.sh)" browser/test/keyring.sh
  else skip "saved passwords in a real keyring" "it needs gnome-keyring and dbus — Arch/CachyOS: pacman -S gnome-keyring dbus"; fi
  with_comp desktop "the browser's self-test" && check desktop "the browser's self-test (browser/test/run-selftest.sh)" browser/test/run-selftest.sh
  if has xvfb-run xdotool dbus-run-session && python3 -c 'import gi; gi.require_version("Atspi", "2.0")' 2>/dev/null; then
    check desktop "the browser with a screen reader (browser/test/screen-reader.sh)" browser/test/screen-reader.sh
  else skip "the browser with a screen reader" "it needs xvfb-run, xdotool, dbus and Python's Atspi — Arch/CachyOS: pacman -S xorg-server-xvfb xdotool python-gobject at-spi2-core"; fi
}

sec_gtk() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "crimson-gtk" crimson-gtk
  with_comp ui "the theme read by GTK 4 and GTK 3" \
    && check ui "the theme read by GTK 4 and GTK 3 (inside redstar-comp)" crimson-gtk/test/in-compositor.sh env GTK_A11Y=none dbus-run-session -- meson test -C crimson-gtk/build --print-errorlogs
  SEC_FAILED=""
  build_and_test "crimson-login" greeter || return 0
  with_comp screenshot "crimson-login's preview" \
    && check screenshot "crimson-login's preview drawn" greeter/test/run-screenshot.sh "$LOGS/screen.png"
}

sec_installer() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "crimson-installer" installer || return 0
  if with_comp ui "every page driven"; then
    check ui "every page driven, with a stand-in for crimson-install-system (installer/test/ui-flow.sh)" installer/test/ui-flow.sh installer/build
  fi
  if with_comp screenshot "the installer's pages drawn"; then
    for page in region disk alongside encrypted manual manual-review manual-change account review installing done failed; do
      shot "page $page drawn" installer/build/crimson-installer --sample $page
    done
  fi
}

# crimson-install-system, the installer's root half, on loop disks: its own section, as it needs root and real
# filesystems, and only a change to it or its test runs it
sec_installer-disk() {
  if [ "$(id -u)" = 0 ] || [ "$LIST" = 1 ]; then
    check disk "crimson-install-system on loop disks (installer/test/backend.sh)" installer/test/backend.sh
  else
    skip "crimson-install-system on loop disks" "it needs root — sudo installer/test/backend.sh"
  fi
}

UTILITIES="calculator clock notes voice-memos image-viewer camera screenshot screen-recorder calendar task-manager disks settings files file-chooser print unpack studio wallpaper messenger video music writer sheets slides breaker minefield pong blocks chess mahjongg gems"
sec_utilities() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  needs_pkgs 'nettle >= 4.0' 'hogweed >= 4.0' libxml-2.0 libarchive 'vte-2.91-gtk4 >= 0.76' 'gstreamer-1.0 >= 1.20' \
    gstreamer-app-1.0 gstreamer-video-1.0 gstreamer-pbutils-1.0 libspelling-1 polkit-gobject-1 polkit-agent-1 libsoup-3.0 \
    gdk-pixbuf-2.0 || return 0
  build_and_test "the utilities" utilities || return 0
  if with_comp screenshot "each utility drawn"; then
    for p in $UTILITIES; do shot "crimson-$p drawn" utilities/build/crimson-$p --sample; done
  fi
}

sec_shell() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "crimson-shell" shell || return 0
  if with_comp desktop "crimson-shell in a session"; then
    if ! has grim && [ "$LIST" = 0 ]; then skip "crimson-shell in a session" "it needs grim — Arch/CachyOS: pacman -S grim"
    elif [ ! -x utilities/build/crimson-files ] && [ "$LIST" = 0 ]; then skip "crimson-shell in a session" "it opens Files, which isn't built (the utilities section builds it)"
    else
      check desktop "crimson-shell in a session, with Files open (shell/test/in-session.sh)" crimson-gtk/test/in-compositor.sh \
        shell/test/in-session.sh "$LOGS/screen.png" "$PWD/shell/build/crimson-shell" "$PWD/utilities/build/crimson-files"
    fi
  fi
}

sec_council() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Council" apps/council || return 0
  with_comp screenshot "Council drawn" && {
    shot "the meeting page drawn" apps/council/build/crimson-council --example --page meeting
    CRIMSON_MODELS_HELPER="$PWD/apps/models/test/fake-helper.py" shot "a motion explained, with a stand-in helper" \
      apps/council/build/crimson-council --example --page proposal --local --scroll 0.4
  }
}

sec_resources() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Resources" apps/resources || return 0
  if with_comp screenshot "Resources drawn"; then
    for page in record periods requests; do shot "the $page page drawn" apps/resources/build/crimson-resources --example --page $page; done
  fi
}

sec_planner() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Planner" apps/planner || return 0
  if with_comp screenshot "Planner drawn"; then
    shot "the plan page drawn" apps/planner/build/crimson-planner --example --page plan
    shot "How was this calculated? drawn" apps/planner/build/crimson-planner --example --page plan --period 4 --explain clothing
    CRIMSON_MODELS_HELPER="$PWD/apps/planner/test/fake-helper.py" shot "the copilot drawn, with a stand-in helper" \
      apps/planner/build/crimson-planner --example --page copilot --copilot --scroll 1
  fi
}

sec_exchange() {
  requires "it needs gpg — Arch/CachyOS: pacman -S gnupg" has gpg || return 0
  check unit "Planner, Council and Resources' signed files, with a throwaway key (apps/exchange/test.sh)" sh apps/exchange/test.sh
}

sec_archive() {
  requires "$WEB_NEEDS" web_ok || return 0
  build_and_test "People's Archive" apps/archive || return 0
  with_comp screenshot "People's Archive drawn" && shot "the shelf drawn" apps/archive/build/crimson-archive --sample shelf
}

sec_atlas() {
  requires "$WEB_NEEDS" web_ok || return 0
  build_and_test "Atlas" apps/atlas || return 0
  with_comp screenshot "Atlas drawn" && shot "the map drawn" apps/atlas/build/crimson-atlas --sample map
}

sec_news() {
  requires "$FEEDS_NEEDS" feeds_ok || return 0
  build_and_test "News" apps/news || return 0
  with_comp screenshot "News drawn" && shot "the articles drawn" apps/news/build/crimson-news --sample unread
}

sec_weather() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  needs_pkgs libsoup-3.0 || return 0
  build_and_test "Weather" apps/weather || return 0
  with_comp screenshot "Weather drawn" && shot "the example week drawn" apps/weather/build/crimson-weather --sample place
}

sec_quizzes() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Quizzes" apps/quizzes || return 0
  with_comp screenshot "Quizzes drawn" && shot "a card drawn" apps/quizzes/build/crimson-quizzes --example --page answer
}

sec_lessons() {
  requires "it needs Vala, GTK 4, json-glib, libarchive and meson — Arch/CachyOS: pacman -S vala gtk4 json-glib libarchive meson" \
    eval 'gtk_ok && has_pkgs json-glib-1.0 libarchive' || return 0
  build_and_test "Lessons" apps/lessons || return 0
  with_comp screenshot "Lessons drawn" && shot "a session drawn" apps/lessons/build/crimson-lessons --example --page session
}

sec_whiteboard() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Whiteboard" apps/whiteboard || return 0
  with_comp screenshot "Whiteboard drawn" && shot "a board drawn" apps/whiteboard/build/crimson-whiteboard --example
}

sec_folio() {
  requires "it needs Vala, GTK 4, json-glib, poppler-glib, qpdf 11, bubblewrap and meson — Arch/CachyOS: pacman -S vala gtk4 json-glib poppler-glib qpdf bubblewrap meson" \
    eval 'gtk_ok && has_pkgs json-glib-1.0 poppler-glib && command -v qpdf >/dev/null && command -v bwrap >/dev/null' || return 0
  build_and_test "Folio" apps/folio || return 0
  with_comp screenshot "Folio drawn" && shot "a commented PDF drawn" apps/folio/build/crimson-folio --example --page comments
}

sec_sitebuilder() {
  requires "it needs Vala, GTK 4, WebKitGTK 6.0, json-glib and meson — Arch/CachyOS: pacman -S vala gtk4 webkitgtk-6.0 json-glib meson" \
    eval 'gtk_ok && has_pkgs webkitgtk-6.0 json-glib-1.0' || return 0
  build_and_test "Site Builder" apps/sitebuilder || return 0
  with_comp ui "Site Builder typed on" && check ui "a site made by typing on its pages (apps/sitebuilder/test/run.sh)" apps/sitebuilder/test/run.sh
  with_comp screenshot "Site Builder drawn" && shot "a site being made drawn" /usr/bin/env WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 WEBKIT_DISABLE_DMABUF_RENDERER=1 apps/sitebuilder/build/crimson-sitebuilder --example --page part
}

sec_encyclopedia() {
  requires "it needs Vala, GTK 4, WebKitGTK 6.0, json-glib, libsoup 3, Zstandard, Xapian and meson — Arch/CachyOS: pacman -S vala gtk4 webkitgtk-6.0 json-glib libsoup3 zstd xapian-core meson" \
    eval 'gtk_ok && has_pkgs webkitgtk-6.0 json-glib-1.0 libsoup-3.0 libzstd xapian-core' || return 0
  build_and_test "Encyclopedia" apps/encyclopedia || return 0
  local B=apps/encyclopedia/build
  with_comp ui "Encyclopedia's articles shown" && check ui "an article shown, and shut in (inside redstar-comp)" \
    crimson-gtk/test/in-compositor.sh env GTK_A11Y=none WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 $B/view-test
  if with_comp screenshot "Encyclopedia drawn"; then
    check screenshot "an example encyclopedia written" $B/make-example "$LOGS/example.zim"
    WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 shot "an article drawn" $B/crimson-encyclopedia --sample "$LOGS/example.zim" --page article --article Printing_press
  fi
}

sec_quotes() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Daily Quotes" apps/quotes || return 0
  with_comp screenshot "Daily Quotes drawn" && shot "a day drawn" apps/quotes/build/crimson-quotes --date 2027-01-09
}

sec_theater() {
  requires "it needs Vala, GTK 4, WebKitGTK 6.0, GStreamer, json-glib, libsoup 3 and meson — Arch/CachyOS: pacman -S vala gtk4 webkitgtk-6.0 gstreamer gst-plugins-base-libs json-glib libsoup3 meson" \
    eval 'gtk_ok && has_pkgs webkitgtk-6.0 gstreamer-1.0 gstreamer-app-1.0 gstreamer-video-1.0 json-glib-1.0 libsoup-3.0' || return 0
  build_and_test "Theater Mode" apps/theater || return 0
  if with_comp ui "Theater Mode driven"; then
    check ui "a web page gone round with the arrows (inside redstar-comp)" crimson-gtk/test/in-compositor.sh \
      env GTK_A11Y=none WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 dbus-run-session -- meson test -C apps/theater/build --print-errorlogs
    check ui "its walls gone round with the arrows (apps/theater/test/navigate.sh)" apps/theater/test/navigate.sh
  fi
  with_comp screenshot "Theater Mode drawn" && shot "the example library drawn" apps/theater/build/crimson-theater --sample home
}

sec_software() {
  requires "$WEB_NEEDS" web_ok || return 0
  build_and_test "Software" software || return 0
  if with_comp screenshot "Software drawn"; then
    for page in explore installed updates detail; do shot "the $page page drawn" software/build/crimson-software --sample $page; done
  fi
}

sec_checks() {
  check unit "the sections a change selects (tools/test-check-selection.sh)" tools/test-check-selection.sh
}

sec_sounds() {
  check unit "the sounds in assets/sounds are what the script makes" python3 tools/make-sounds.py --check
}

sec_packaging() {
  check static "the PKGBUILDs, repository, ISO and live scripts parse" bash -c 'bash -n packaging/arch/PKGBUILD && bash -n tools/repo.sh && bash -n install-arch.sh && bash -n tools/iso.sh && for f in iso/pkgs/*/PKGBUILD .github/scripts/iso-*.sh installer/crimson-install-system; do bash -n "$f" || exit 1; done && for f in crimson-live-cleanup crimson-install crimson-install-advanced crimson-os-release crimson-live-test; do sh -n "iso/profile/airootfs/usr/local/bin/$f" || exit 1; done'
  check static "the Firefox theme and its policies (packaging/firefox/test.sh)" packaging/firefox/test.sh
  if selected packages; then
    if ! has makepkg && [ "$LIST" = 0 ]; then
      skip "the Arch packages" "building them needs makepkg, on an Arch-based system"
    elif [ -f "$(tools/repo.sh where 2>/dev/null)/signing-key" ] || [ -n "${REDSTAR_REPO_KEY:-}" ]; then
      check packages "the Arch packages built and signed (tools/repo.sh build)" tools/repo.sh build \
        && check packages "the repository's signatures (tools/repo.sh check)" tools/repo.sh check
    else
      check packages "the Arch packages built, unsigned (tools/repo.sh build --unsigned)" tools/repo.sh build --unsigned
    fi
  fi
}

# ── run ──
ran=0
for s in "${SECTIONS[@]}"; do
  runs "$s" || continue
  ran=$((ran + 1))
  SEC=$s SEC_FAILED=""
  if [ "$LIST" = 1 ]; then printf '%s  %s%s%s\n' "$s" "$DIM" "${TITLE[$s]}" "$OFF"; else echo "==> ${TITLE[$s]}"; fi
  "sec_$s"
done

if [ "$LIST" = 1 ]; then
  [ "$ran" = 0 ] && echo "Nothing is selected."
  [ "$PACKAGES" = 0 ] && printf '%s(--packages adds the Arch packages)%s\n' "$DIM" "$OFF"
  exit 0
fi
[ "$ran" = 0 ] && echo "Nothing to check: no section is selected."

total=$(seconds "$STARTED")
echo
echo "Summary: $PASSED passed, $FAILED failed, $SKIPPED skipped, in ${total} s (each check's time is in $LOGS/summary.tsv)"
if [ ${#SKIPS[@]} -gt 0 ]; then
  echo "Skipped here:"
  for s in "${SKIPS[@]}"; do echo "  – $s"; done
fi
if [ "$PASSED" -gt 0 ]; then
  echo "Slowest:"
  tail -n +2 "$LOGS/summary.tsv" | awk -F'\t' '$1 == "passed" || $1 == "failed"' | sort -t$'\t' -k2,2 -rn | head -n 5 \
    | awk -F'\t' '{ printf "  %6s s  %s: %s\n", $2, $3, $4 }'
fi
if [ ${#FAILURES[@]} -gt 0 ]; then
  echo "${RED}Failed:${OFF}"
  for f in "${FAILURES[@]}"; do
    IFS='|' read -r what again log <<< "$f"
    printf '  ✘ %s\n      Repeat: %s\n      Output: %s\n' "$what" "$again" "$log"
  done
  exit 1
fi
if [ "$STRICT" = 1 ] && [ "$SKIPPED" -gt 0 ]; then
  echo "${RED}--strict: $SKIPPED check(s) couldn't run here.${OFF}"
  exit 1
fi
echo "${GREEN}All selected checks passed.${OFF}"
