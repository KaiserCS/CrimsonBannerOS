#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Which of Check's jobs a change needs: a job runs when something it builds or tests changed. Which part of the Vala
# programs a file belongs to is check.sh's rule (./check.sh --changed: each section's paths and what it's built
# from), so CI and a local run agree; the parts run side by side (tools/ci-part.sh). Everything runs for a release
# tag, a manual or weekly run, a first push, a change to the checks themselves, or when the range can't be read.
# ./check.sh still runs everything locally (PRINCIPLES.md, 4); this only saves time.
# Writes name=value lines to $GITHUB_OUTPUT (or stdout): compositor, browser, installer_disk, shell_model, packaging and full
# true or false, and parts, a JSON list of tools/ci-part.sh's parts.
set -u
cd "$(dirname "$0")/../.."
out="${GITHUB_OUTPUT:-/dev/stdout}"
event="${EVENT:-push}" ref="${REF:-}" before="${BEFORE:-}" base="${BASE:-}" head="${HEAD_SHA:-HEAD}"

# tools/ci-part.sh's parts, which are check.sh's sections of the same names
PARTS=(core gtk installer utilities shell software exchange)
for f in apps/*/checks.sh; do f=${f#apps/}; PARTS+=("${f%/checks.sh}"); done
json() { local s="" p; for p in "$@"; do s+="\"$p\","; done; echo "[${s%,}]"; }

everything() {
  {
    for j in compositor browser installer_disk shell_model packaging full; do echo "$j=true"; done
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

# a change to what picks or runs the checks, or to the version, runs them all
echo "$files" | grep -qE '^(\.github/workflows/check\.yml|\.github/scripts/changes\.sh|check\.sh|VERSION)$' \
  && everything "the checks changed"

# check.sh's sections for these files
sections=" $(CHECK_FILES="$files" ./check.sh --changed --list | grep -E '^[a-z-]+  ' | cut -d' ' -f1 | tr '\n' ' ') "
echo "check.sh's sections:$sections"
selects() { case "$sections" in *" $1 "*) echo true ;; *) echo false ;; esac; }
has() { echo "$files" | grep -qE "$1" && echo true || echo false; }

# the parts whose own steps in tools/ci-part.sh changed: a line in "shell)" is the desktop's; one outside every part's steps,
# or the clock every picture is drawn on, is everyone's
steps=" $({ git diff -U0 "$range" -- tools/ci-part.sh; cat tools/ci-part.sh; } | awk '
  /^@@ / && !file { split($3, at, ","); from = substr(at[1], 2) + 0; n = ($3 ~ /,/) ? at[2] + 0 : 1
                    for (i = from; i < from + (n ? n : 1); i++) want[i] = 1; next }
  /^#!/ { file = 1 }
  !file { next }
  { line++ }
  /^[a-z]+\)$/ { part = substr($0, 1, length($0) - 1) }
  want[line] && $0 != "" { print part ? part : "all" }
  /^  ;;$/ { part = "" }' | sort -u | tr '\n' ' ') "
echo "$files" | grep -qx 'tools/visual/fixed-clock\.c' && steps=" all "
echo "steps changed in tools/ci-part.sh:$steps"
# a change to redstar-comp redraws the parts that picture it: its window frames (gtk) and the desktop's session (shell).
# The other programs only borrow it as a screen; they are drawn in it again by the weekly run and before a release
parts=()
for p in "${PARTS[@]}"; do
  if [ "$(selects "$p")" = true ] || [[ $steps = *" $p "* || $steps = *" all "* ]] || { [ "$(selects compositor)" = true ] && [[ $p = gtk || $p = shell ]]; }; then
    parts+=("$p")
  fi
done
{
  echo "compositor=$(selects compositor)"
  echo "browser=$(selects browser)"
  echo "installer_disk=$(selects installer-disk)"
  # Ordinary shell edits already run the same tests in the graphical build.
  echo "shell_model=$(has '^shell/(meson\.build|meson_options\.txt|meson\.options)$')"
  echo "parts=$(json "${parts[@]}")"
  # the Arch packages: their recipes and scripts, and anything that changes what a build needs: a package
  # reference, or a meson.build line that adds or drops a dependency (a new source file needs no new package; the
  # build.sh scripts are for working in the tree, and no package runs one). An app's new version number alone, or a
  # picture or sound redrawn under the same name, changes nothing about how a package is made
  packaging=$(has '^(\.github/scripts/(upgrade-test|apps-install)\.sh$|packaging/|install-arch\.sh$|tools/(repo|publish-app|publish-os|version)\.sh$|tools/lib/)|(^|/)meson_options\.txt$')
  if [ "$packaging" = false ] && git diff -U0 "$range" -- 'apps/*/PKGBUILD' | grep -E '^[+-]' | grep -vE '^(---|\+\+\+) ' \
      | grep -qvE '^[+-](pkgver|pkgrel)='; then
    packaging=true
  fi
  if [ "$packaging" = false ] && [ -n "$(git diff --name-only --no-renames --diff-filter=AD "$range" -- assets/)" ]; then
    packaging=true
  fi
  if [ "$packaging" = false ] && git diff "$range" -- '*meson.build' 2>/dev/null | grep -qE '^[+-].*(dependency|find_library|find_program)\('; then
    packaging=true
  fi
  echo "packaging=$packaging"
  echo "full=false"
} >> "$out"
