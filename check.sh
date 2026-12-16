#!/usr/bin/env bash
# Builds Crimson Banner OS and runs every automated check.
#   ./check.sh             the general checks, then every part whose libraries are installed: the compositor,
#                          Crimson Online, the GTK theme, the login screen, the utilities, the desktop
#                          (shell/) and our apps, built, tested and drawn headless inside redstar-comp
#   ./check.sh --packages  also builds the Arch packages into Crimson Banner's pacman repository (tools/repo.sh;
#                          signed once tools/repo.sh key has made the key, else unsigned)
# The same checks run on GitHub for every push (.github/workflows/check.yml).
set -euo pipefail
PACKAGES=0
for a in "$@"; do case "$a" in --packages) PACKAGES=1 ;; esac; done
cd "$(dirname "$0")"
ok() { printf '\033[32m✔ %s\033[0m\n' "$1"; }

echo "==> Version ($(tools/version.sh))"
tools/test-version.sh >/dev/null || { tools/test-version.sh; exit 1; }
[ "$(sed -n 's/^pkgver=//p' packaging/arch/PKGBUILD)" = "$(tools/version.sh --base)" ] \
  || { echo "packaging/arch/PKGBUILD's pkgver isn't VERSION ($(tools/version.sh --base)): tools/release.sh sets both" >&2; exit 1; }
ok "tools/version.sh, tools/release.sh and the PKGBUILD agree"

echo "==> Login screen scripts (packaging/greeter)"
sh -n packaging/greeter/crimson-greeter && bash -n packaging/greeter/crimson-greeter-setup
tools/test-greeter.sh >/dev/null || { tools/test-greeter.sh; exit 1; }
ok "crimson-greeter and crimson-greeter-setup"

echo "==> Publishing apps, updates and ISOs (tools/publish-app.sh, tools/publish-os.sh, packaging/crimson-repo, tools/split-iso.sh)"
bash tools/test-install-updates.sh
tools/test-signing-key.sh
bash -n .github/scripts/iso-install-test.sh
bash -n .github/scripts/iso-snapshot-test.sh
bash -n .github/scripts/iso-recovery-guest.sh
bash -n .github/scripts/iso-live-restore.sh
tools/test-root-recovery.sh
python3 tools/test-release-gate.py
python3 tools/test-ext4-recovery.py
python3 tools/test-update-space.py
python3 tools/test-hardware-report.py
python3 -B apps/models/test_models.py
python3 -B apps/models/test_helper.py
bash -n tools/publish-app.sh && bash -n tools/publish-os.sh && bash -n tools/lib/gh-release.sh && bash -n packaging/crimson-repo && sh -n packaging/crimson-apps-repo
tools/test-publish-app.sh
bash -n tools/split-iso.sh && sh -n tools/merge-iso.sh
for f in apps/*/PKGBUILD; do bash -n "$f" || exit 1; done
tools/test-split-iso.sh >/dev/null 2>&1 || { tools/test-split-iso.sh; exit 1; }
ok "ISOs split and joined"

echo "==> Principles (PRINCIPLES.md)"
tools/test-principles.sh || exit 1
ok "PRINCIPLES.md's scores match its tables, and its exceptions have review dates"
# the Crimson Banner network's settings (packaging/network)
packaging/network/test.sh || exit 1

echo "==> Icon theme (icons/CrimsonBanner)"
tools/test-icon-theme.sh >/dev/null || { tools/test-icon-theme.sh; exit 1; }
ok "the Crimson Banner icon theme is whole"

if pkg-config --exists wlroots-0.20 2>/dev/null && command -v meson >/dev/null 2>&1 && command -v Xwayland >/dev/null 2>&1; then
  echo "==> Wayland compositor (redstar-comp on wlroots' virtual screen)"
  if ! build_out="$(compositor/build.sh 2>&1)"; then
    printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
    echo "redstar-comp didn't build"
    exit 1
  fi
  # the three test clients' totals; on a failure, every failed check and redstar-comp's log
  if out="$(compositor/test/run-tests.sh 2>&1)"; then
    printf '%s\n' "$out" | grep -E "passed, [0-9]+ failed"
  else
    printf '%s\n' "$out" | grep -E "^FAIL|passed, [0-9]+ failed|^---- redstar-comp log|^\s|\[ERROR\]" | tail -n 80
    exit 1
  fi
  ok "compositor"
else
  echo "(compositor tests skipped: they need wlroots 0.20, meson and Xwayland — Arch/CachyOS: pacman -S wlroots0.20 meson xorg-xwayland)"
fi
if pkg-config --exists webkitgtk-6.0 gtk4 json-glib-1.0 libsoup-3.0 2>/dev/null && command -v meson >/dev/null 2>&1; then
  echo "==> Crimson Online (GTK 4 + WebKitGTK)"
  if ! build_out="$(browser/build.sh 2>&1)"; then
    printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
    echo "Crimson Online didn't build"
    exit 1
  fi
  if ! out="$(meson test -C browser/build --print-errorlogs 2>&1)"; then
    printf '%s\n' "$out" | tail -n 40
    exit 1
  fi
  printf '%s\n' "$out" | grep -E "^Ok:|^Fail:"
  # the real browser, headless inside redstar-comp (when that's built)
  if [ -x compositor/build/redstar-comp ]; then
    if out="$(browser/test/run-selftest.sh 2>&1)"; then
      printf '%s\n' "$out" | grep -E "^[0-9]+ failed"
    else
      printf '%s\n' "$out" | grep -E "^FAIL|failed|exited with" | tail -n 40
      exit 1
    fi
  fi
  ok "Crimson Online"
else
  echo "(Crimson Online skipped: it needs WebKitGTK 6.0, GTK 4, json-glib, libsoup 3 and meson — Arch/CachyOS: pacman -S webkitgtk-6.0 gtk4 json-glib libsoup3 meson)"
fi
if pkg-config --exists gtk4 json-glib-1.0 2>/dev/null && command -v valac >/dev/null 2>&1 && command -v meson >/dev/null 2>&1; then
  echo "==> GTK theme (crimson-gtk) and login screen (crimson-login: Vala + GTK 4)"
  if ! build_out="$(crimson-gtk/build.sh 2>&1)"; then
    printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
    echo "crimson-gtk didn't build"
    exit 1
  fi
  if ! out="$(meson test -C crimson-gtk/build --print-errorlogs 2>&1)"; then
    printf '%s\n' "$out" | tail -n 40
    exit 1
  fi
  # the theme folder read by GTK 4 and GTK 3 themselves, which needs a display: inside redstar-comp, when it's built
  if [ -x compositor/build/redstar-comp ]; then
    crimson-gtk/test/in-compositor.sh meson test -C crimson-gtk/build --print-errorlogs >/dev/null \
      || { crimson-gtk/test/in-compositor.sh meson test -C crimson-gtk/build --print-errorlogs; exit 1; }
  fi
  if ! build_out="$(greeter/build.sh 2>&1)"; then
    printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
    echo "crimson-login didn't build"
    exit 1
  fi
  if ! out="$(meson test -C greeter/build --print-errorlogs 2>&1)"; then
    printf '%s\n' "$out" | tail -n 40
    exit 1
  fi
  printf '%s\n' "$out" | grep -E "^Ok:|^Fail:"
  # its preview drawn headless inside redstar-comp (when that's built)
  if [ -x compositor/build/redstar-comp ]; then
    shot="$(mktemp --suffix=.png)"
    greeter/test/run-screenshot.sh "$shot" >/dev/null || { greeter/test/run-screenshot.sh "$shot"; rm -f "$shot"; exit 1; }
    rm -f "$shot"
  fi
  # the installer (installer/): its choices, disks and lists tested; its window driven through every page with a
  # stand-in for crimson-install-system, and each page drawn; the real crimson-install-system on loop disks, as root
  if ! build_out="$(installer/build.sh 2>&1)"; then
    printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
    echo "crimson-installer didn't build"
    exit 1
  fi
  if ! out="$(meson test -C installer/build --print-errorlogs 2>&1)"; then
    printf '%s\n' "$out" | tail -n 40
    exit 1
  fi
  if [ -x compositor/build/redstar-comp ]; then
    installer/test/ui-flow.sh installer/build >/dev/null || { installer/test/ui-flow.sh installer/build; exit 1; }
    for page in region disk manual manual-review manual-change account review installing done failed; do
      shot="$(mktemp --suffix=.png)"
      crimson-gtk/test/headless.sh "$shot" installer/build/crimson-installer --sample $page >/dev/null \
        || { crimson-gtk/test/headless.sh "$shot" installer/build/crimson-installer --sample $page; rm -f "$shot"; exit 1; }
      rm -f "$shot"
    done
  fi
  if [ "$(id -u)" = 0 ]; then
    code=0; installer/test/backend.sh >/dev/null 2>&1 || code=$?
    [ $code = 0 ] || [ $code = 77 ] || { installer/test/backend.sh; exit 1; }
    [ $code = 77 ] && echo "(crimson-install-system's loop-disk test skipped: it needs rsync, sgdisk and mkfs.btrfs/ext4/xfs)"
  else
    echo "(crimson-install-system's loop-disk test skipped: it needs root — sudo installer/test/backend.sh)"
  fi
  ok "crimson-installer"
  # The utilities (utilities/: Calculator, Clock, Notes, Voice Memos, Image Viewer, Camera, Screenshot, Screen
  # Recorder, Calendar, Task Manager, Disks, Files, Ping Pong, Blocks, Mahjongg, Gems): their model tested, and each
  # program drawn
  if ! build_out="$(utilities/build.sh 2>&1)"; then
    printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
    echo "The utilities (utilities/) didn't build"
    exit 1
  fi
  if ! out="$(meson test -C utilities/build --print-errorlogs 2>&1)"; then
    printf '%s\n' "$out" | tail -n 40
    exit 1
  fi
  if [ -x compositor/build/redstar-comp ]; then
    for p in calculator clock notes voice-memos image-viewer camera screenshot screen-recorder calendar task-manager disks settings files studio wallpaper messenger video music writer sheets slides pong blocks mahjongg gems; do
      shot="$(mktemp --suffix=.png)"
      crimson-gtk/test/headless.sh "$shot" utilities/build/crimson-$p --sample >/dev/null \
        || { crimson-gtk/test/headless.sh "$shot" utilities/build/crimson-$p --sample; rm -f "$shot"; exit 1; }
      rm -f "$shot"
    done
  fi
  # The desktop (shell/): its services tested against its settings files and redstar-comp's lines; then
  # crimson-shell itself, run inside redstar-comp with a window open
  if ! build_out="$(shell/build.sh 2>&1)"; then
    printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
    echo "The desktop (shell/) didn't build"
    exit 1
  fi
  if ! out="$(meson test -C shell/build --print-errorlogs 2>&1)"; then
    printf '%s\n' "$out" | tail -n 40
    exit 1
  fi
  if [ -x compositor/build/redstar-comp ] && command -v grim >/dev/null 2>&1; then
    shot="$(mktemp --suffix=.png)"
    crimson-gtk/test/in-compositor.sh shell/test/in-session.sh "$shot" "$PWD/shell/build/crimson-shell" \
      "$PWD/utilities/build/crimson-files" >/dev/null || {
      crimson-gtk/test/in-compositor.sh shell/test/in-session.sh "$shot" "$PWD/shell/build/crimson-shell" \
        "$PWD/utilities/build/crimson-files"; rm -f "$shot"; exit 1; }
    rm -f "$shot"
  fi
  # Council (apps/council): its rules, votes and minutes tested, and the window built
  if ! build_out="$(apps/council/build.sh 2>&1)"; then
    printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
    echo "Council didn't build"
    exit 1
  fi
  if ! out="$(meson test -C apps/council/build --print-errorlogs 2>&1)"; then
    printf '%s\n' "$out" | tail -n 40
    exit 1
  fi
  if [ -x compositor/build/redstar-comp ]; then
    shot="$(mktemp --suffix=.png)"
    crimson-gtk/test/headless.sh "$shot" apps/council/build/crimson-council --example --page meeting >/dev/null \
      || { crimson-gtk/test/headless.sh "$shot" apps/council/build/crimson-council --example --page meeting; rm -f "$shot"; exit 1; }
    rm -f "$shot"
  fi
  # Resources (apps/resources): stock, the ledger chain, stocktakes, equipment, periods, quotas, requests and the file tested, and
  # the window built
  if ! build_out="$(apps/resources/build.sh 2>&1)"; then
    printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
    echo "Resources didn't build"
    exit 1
  fi
  if ! out="$(meson test -C apps/resources/build --print-errorlogs 2>&1)"; then
    printf '%s\n' "$out" | tail -n 40
    exit 1
  fi
  if [ -x compositor/build/redstar-comp ]; then
    shot="$(mktemp --suffix=.png)"
    for page in record periods requests; do
      crimson-gtk/test/headless.sh "$shot" apps/resources/build/crimson-resources --example --page $page >/dev/null \
        || { crimson-gtk/test/headless.sh "$shot" apps/resources/build/crimson-resources --example --page $page; rm -f "$shot"; exit 1; }
    done
    rm -f "$shot"
  fi
  # Planner (apps/planner): its arithmetic, ledger and files tested (and Resources' files taken in), and the window built
  if ! build_out="$(apps/planner/build.sh 2>&1)"; then
    printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
    echo "Planner didn't build"
    exit 1
  fi
  if ! out="$(meson test -C apps/planner/build --print-errorlogs 2>&1)"; then
    printf '%s\n' "$out" | tail -n 40
    exit 1
  fi
  # signed files between the apps (apps/exchange): Planner's quotas to Council, Council's decisions back to Planner and
  # Resources, Resources' requests to Council and its period files to Planner, signed and checked with a throwaway key
  if command -v gpg >/dev/null 2>&1; then
    if ! out="$(sh apps/exchange/test.sh 2>&1)"; then
      printf '%s\n' "$out" | tail -n 40
      echo "The signed exchange between the apps failed"
      exit 1
    fi
  fi
  # People's Archive (apps/archive): books, the shelf and the sources tested (a stand-in server, no network)
  if pkg-config --exists libsoup-3.0 libxml-2.0 libarchive 2>/dev/null; then
    if ! build_out="$(apps/archive/build.sh 2>&1)"; then
      printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
      echo "People's Archive didn't build"
      exit 1
    fi
    if ! out="$(meson test -C apps/archive/build --print-errorlogs 2>&1)"; then
      printf '%s\n' "$out" | tail -n 40
      exit 1
    fi
    if [ -x compositor/build/redstar-comp ]; then
      shot="$(mktemp --suffix=.png)"
      crimson-gtk/test/headless.sh "$shot" apps/archive/build/crimson-archive --sample shelf >/dev/null \
        || { crimson-gtk/test/headless.sh "$shot" apps/archive/build/crimson-archive --sample shelf; rm -f "$shot"; exit 1; }
      rm -f "$shot"
    fi
    ok "crimson-gtk, crimson-login, the utilities, Council, Planner and People's Archive"
    # Atlas (apps/atlas): map files, tiles, places and the server tested (a stand-in server, no network)
    if ! build_out="$(apps/atlas/build.sh 2>&1)"; then
      printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
      echo "Atlas didn't build"
      exit 1
    fi
    if ! out="$(meson test -C apps/atlas/build --print-errorlogs 2>&1)"; then
      printf '%s\n' "$out" | tail -n 40
      exit 1
    fi
    if [ -x compositor/build/redstar-comp ]; then
      shot="$(mktemp --suffix=.png)"
      crimson-gtk/test/headless.sh "$shot" apps/atlas/build/crimson-atlas --sample map >/dev/null \
        || { crimson-gtk/test/headless.sh "$shot" apps/atlas/build/crimson-atlas --sample map; rm -f "$shot"; exit 1; }
      rm -f "$shot"
    fi
    ok "Atlas"
    # Software (software/): its rules tested (licences, our catalogue and its signature, Flathub, AppImageHub, updates),
    # and its pages drawn with sample programs
    if ! build_out="$(software/build.sh 2>&1)"; then
      printf '%s\n' "$build_out" | grep -E "error|Error|FAILED" | head -n 30
      echo "Software (software/) didn't build"
      exit 1
    fi
    if ! out="$(meson test -C software/build --print-errorlogs 2>&1)"; then
      printf '%s\n' "$out" | tail -n 40
      exit 1
    fi
    if [ -x compositor/build/redstar-comp ]; then
      for page in explore installed updates detail; do
        shot="$(mktemp --suffix=.png)"
        crimson-gtk/test/headless.sh "$shot" software/build/crimson-software --sample $page >/dev/null \
          || { crimson-gtk/test/headless.sh "$shot" software/build/crimson-software --sample $page; rm -f "$shot"; exit 1; }
        rm -f "$shot"
      done
    fi
    ok "Software"
  else
    ok "crimson-gtk, crimson-login, the utilities, Council and Planner"
    echo "(People's Archive and Atlas skipped: they need libsoup3, libxml2 and libarchive — Arch/CachyOS: pacman -S libsoup3 libxml2 libarchive)"
  fi
else
  echo "(crimson-login skipped: it needs Vala, GTK 4, json-glib and meson — Arch/CachyOS: pacman -S vala gtk4 json-glib meson)"
fi
echo "==> System sounds (tools/make-sounds.py)"
python3 tools/make-sounds.py --check || exit 1
ok "the sounds in assets/sounds are what the script makes"
echo "==> Arch packaging"
bash -n packaging/arch/PKGBUILD && bash -n tools/repo.sh && bash -n install-arch.sh && bash -n tools/iso.sh \
  && for f in iso/pkgs/*/PKGBUILD; do bash -n "$f" || exit 1; done \
  && sh -n iso/profile/airootfs/usr/local/bin/crimson-live-cleanup && sh -n iso/profile/airootfs/usr/local/bin/crimson-install && sh -n iso/profile/airootfs/usr/local/bin/crimson-install-advanced && bash -n installer/crimson-install-system && sh -n iso/profile/airootfs/usr/local/bin/crimson-os-release \
  && sh -n iso/profile/airootfs/usr/local/bin/crimson-live-test && for f in .github/scripts/iso-*.sh; do bash -n "$f" || exit 1; done
if [ "$PACKAGES" = 1 ]; then
  if command -v makepkg >/dev/null 2>&1; then
    if [ -f "$(tools/repo.sh where)/signing-key" ] || [ -n "${REDSTAR_REPO_KEY:-}" ]; then
      tools/repo.sh build && tools/repo.sh check
    else
      tools/repo.sh build --unsigned
    fi
    ok "Arch packages ($(tools/repo.sh where))"
  else
    echo "(--packages skipped: building the Arch packages needs makepkg, on an Arch-based system)"
  fi
else
  ok "PKGBUILD and tools/repo.sh (./check.sh --packages builds the packages)"
fi
echo "All checks passed."
