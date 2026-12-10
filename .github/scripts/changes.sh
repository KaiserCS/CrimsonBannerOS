#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Which of Check's jobs a push needs: a job runs when something it builds or tests changed. Everything runs for a
# release tag, a manual or weekly run, a first push, a change to the checks themselves, or when the range can't be
# read. ./check.sh still runs everything locally (PRINCIPLES.md, 4); this only saves CI's minutes.
# Writes name=true|false lines to $GITHUB_OUTPUT (or stdout).
set -u
out="${GITHUB_OUTPUT:-/dev/stdout}"
event="${EVENT:-push}" ref="${REF:-}" before="${BEFORE:-}" base="${BASE:-}" head="${HEAD_SHA:-HEAD}"

jobs=(dotnet wm compositor browser gtk packaging)
everything() {
  for j in "${jobs[@]}"; do echo "$j=true"; done >> "$out"
  echo "full=true" >> "$out"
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
echo "$files" | grep -qE '^(\.github/workflows/check\.yml|\.github/scripts/changes\.sh|check\.sh|VERSION)$' \
  && everything "the checks changed"

has() { echo "$files" | grep -qE "$1" && echo true || echo false; }
{
  # the C# shell and its tests, the package feed, and the general checks in the app job
  # (shell/data and shell/test/fixtures: the C# tests check the C# shell agrees with them)
  echo "dotnet=$(has '^(RedStarOS/|tests/|tools/|shell/data/|shell/test/fixtures/|packaging/network/|software/catalog\.json|[^/]*\.(sln|props|targets)$|.*\.csproj$|.*packages\.lock\.json$|[Nn]u[Gg]et\.config$|global\.json$|PRINCIPLES\.md$)')"
  echo "wm=$(has '^wm/')"
  echo "compositor=$(has '^compositor/')"
  # the browser's self-test runs inside the compositor
  echo "browser=$(has '^(browser/|compositor/)')"
  # every Vala program, the GTK theme, the login screen; drawn inside the compositor
  echo "gtk=$(has '^(utilities/|shell/|crimson-gtk/|greeter/|software/|apps/|compositor/|vapi/)')"
  # the Arch packages: their recipes and scripts, and anything that changes what a build needs: a package
  # reference, or a meson.build line that adds or drops a dependency (a new source file needs no new package)
  packaging=$(has '^(packaging/|install-arch\.sh$|tools/(repo|publish-app|publish-os|packages|version)\.sh$|tools/lib/)|(^|/)(PKGBUILD|meson_options\.txt|build\.sh)$|\.csproj$|packages\.lock\.json$')
  if [ "$packaging" = false ] && git diff "$range" -- '*meson.build' 2>/dev/null | grep -qE '^[+-].*(dependency|find_library|find_program)\('; then
    packaging=true
  fi
  echo "packaging=$packaging"
  echo "full=false"
} >> "$out"
