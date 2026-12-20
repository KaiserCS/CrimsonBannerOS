#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Which of Check's jobs a push needs: a job runs when something it builds or tests changed. Which part of the Vala
# programs a file belongs to is check.sh's rule (./check.sh --changed: each section's paths and what it's built
# from), so CI and a local run agree; the parts run side by side (tools/ci-part.sh). Everything runs for a release
# tag, a manual or weekly run, a first push, a change to the checks themselves, or when the range can't be read.
# ./check.sh still runs everything locally (PRINCIPLES.md, 4); this only saves time.
# Writes name=value lines to $GITHUB_OUTPUT (or stdout): compositor, browser, installer_disk, packaging and full
# true or false, and parts, a JSON list of tools/ci-part.sh's parts.
set -u
cd "$(dirname "$0")/../.."
out="${GITHUB_OUTPUT:-/dev/stdout}"
event="${EVENT:-push}" ref="${REF:-}" before="${BEFORE:-}" base="${BASE:-}" head="${HEAD_SHA:-HEAD}"

# tools/ci-part.sh's parts, which are check.sh's sections of the same names
PARTS=(gtk installer utilities shell software council resources planner exchange archive atlas news weather models)
json() { local s="" p; for p in "$@"; do s+="\"$p\","; done; echo "[${s%,}]"; }

everything() {
  {
    for j in compositor browser installer_disk packaging full; do echo "$j=true"; done
    echo "parts=$(json "${PARTS[@]}")"
  } >> "$out"
  echo "everything: $1"
  exit 0
}

case "$event" in workflow_dispatch|schedule) everything "a $event run";; esac
case "$ref" in refs/tags/*) everything "a release tag";; esac
if [ "$event" = pull_request ]; then
  range="$base...$head"
else
  [ -z "$before" ] || [ "$before" = 0000000000000000000000000000000000000000 ] && everything "a new branch"
  range="$before..$head"
fi
files=$(git diff --name-only "$range" 2>/dev/null) || everything "the range $range can't be read"
echo "changed:"; echo "$files" | sed 's/^/  /'

# a change to the checks, or to what every part builds with, runs them all
echo "$files" | grep -qE '^(\.github/workflows/check\.yml|\.github/scripts/changes\.sh|check\.sh|tools/ci-part\.sh|tools/visual-diff\.py|tools/visual/watched\.txt|tools/visual/fixed-clock\.c|VERSION)$' \
  && everything "the checks changed"

# check.sh's sections for these files
sections=" $(CHECK_FILES="$files" ./check.sh --changed --list | grep -E '^[a-z-]+  ' | cut -d' ' -f1 | tr '\n' ' ') "
echo "check.sh's sections:$sections"
selects() { case "$sections" in *" $1 "*) echo true ;; *) echo false ;; esac; }
has() { echo "$files" | grep -qE "$1" && echo true || echo false; }

parts=()
# every part is drawn inside redstar-comp, so a change to it redraws them all
if [ "$(selects compositor)" = true ]; then
  parts=("${PARTS[@]}")
else
  # a part's own checks, or its approved pictures (tools/visual/baselines/PART), changed
  for p in "${PARTS[@]}"; do
    { [ "$(selects "$p")" = true ] || [ "$(has "^tools/visual/baselines/$p/")" = true ]; } && parts+=("$p")
  done
fi
{
  echo "compositor=$(selects compositor)"
  echo "browser=$(selects browser)"
  echo "installer_disk=$(selects installer-disk)"
  echo "parts=$(json "${parts[@]}")"
  # the Arch packages: their recipes and scripts, and anything that changes what a build needs: a package
  # reference, or a meson.build line that adds or drops a dependency (a new source file needs no new package; the
  # build.sh scripts are for working in the tree, and no package runs one)
  packaging=$(has '^(\.github/scripts/upgrade-test\.sh$|packaging/|install-arch\.sh$|tools/(repo|publish-app|publish-os|version)\.sh$|tools/lib/)|(^|/)(PKGBUILD|meson_options\.txt)$|^assets/')
  if [ "$packaging" = false ] && git diff "$range" -- '*meson.build' 2>/dev/null | grep -qE '^[+-].*(dependency|find_library|find_program)\('; then
    packaging=true
  fi
  echo "packaging=$packaging"
  echo "full=false"
} >> "$out"
