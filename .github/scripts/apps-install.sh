#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Each of our own apps as people get it: built from the tree, signed into the apps' repository, listed in the catalogue,
# installed with pacman and removed again. Run as root by Check's arch-packages job, once crimson-apps-repo is enabled.
# What only one app has to show is in its checks.sh: check_package while it's installed, check_removed afterwards.
#   .github/scripts/apps-install.sh [NAME...]      (default: every app)
set -euo pipefail
cd "$(dirname "$0")/../.."
CATALOG=/srv/crimson-banner-apps/catalog/catalog.json
[ $# -gt 0 ] || { for f in apps/*/checks.sh; do f=${f%/checks.sh}; set -- "$@" "${f#apps/}"; done; }

for app in "$@"; do
  echo "==> $app"
  check_package() { :; }
  check_removed() { :; }
  # shellcheck source=/dev/null
  . "apps/$app/checks.sh"
  sudo -u builder -H tools/publish-app.sh --local "apps/$app"
  package=$(python3 - "$app" "$CATALOG" <<'PY'
import json, re, sys
app, catalog = sys.argv[1:]
record = json.load(open(f"apps/{app}/app.json"))
version = re.search(r"^pkgver=(.+)$", open(f"apps/{app}/PKGBUILD").read(), re.M).group(1)
listed = [x for x in json.load(open(catalog))["software"] if x["id"] == record["id"]][0]
assert listed["version"] == version and listed["license"] == record["license"], listed
assert listed["install"] == [{"kind": "pacman", "package": record["package"]}], listed
print(record["package"])
PY
  )
  pacman -Sy --noconfirm "$package"
  test -x "/usr/bin/$package"
  test -f "/usr/share/applications/$package.desktop"
  test -f "/usr/share/icons/hicolor/256x256/apps/$package.png"
  check_package
  pacman -Rns --noconfirm "$package"
  check_removed
done
