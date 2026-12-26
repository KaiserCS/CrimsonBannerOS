#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Our own apps' records (apps/README.md): each app.json agrees with the app's package, desktop entry and pictures, and
# the app is in every list kept by hand that names them all.
#   tools/test-apps.py [FOLDER]      (default: this tree)
import glob
import json
import os
import re
import sys

root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
problems = []


def read(*parts):
    path = os.path.join(root, *parts)
    if not os.path.exists(path):
        return ""
    with open(path, encoding="utf-8") as f:
        return f.read()


readme, catalogue, branding, drawings = (read("README.md"), read("apps", "README.md"), read("branding", "README.md"),
                                         read("branding", "app-icons.py"))
records = sorted(glob.glob(os.path.join(root, "apps", "*", "app.json")))
for path in records:
    app = os.path.basename(os.path.dirname(path))

    def need(ok, what):
        if not ok:
            problems.append(f"apps/{app}: {what}")

    record = json.loads(read("apps", app, "app.json"))
    name, package = record.get("name", ""), record.get("package", "")
    need(record.get("id") == app, "app.json's id isn't the folder's name")
    # check.sh reads the name with sed, which needs it on a line of its own
    need(f'\n  "name": {json.dumps(name, ensure_ascii=False)},\n' in read("apps", app, "app.json"),
         'app.json\'s "name" isn\'t on a line of its own, two spaces in')
    pkgbuild, desktop = read("apps", app, "PKGBUILD"), read("apps", app, f"{package}.desktop")
    need(re.search(rf"^pkgname={re.escape(package)}$", pkgbuild, re.M), f"its PKGBUILD doesn't make {package}")
    need(desktop, f"there's no {package}.desktop")
    need(not desktop or re.search(rf"^Name={re.escape(name)}$", desktop, re.M), f"{package}.desktop isn't named {name}")
    for picture in [record.get("icon", "")] + record.get("screenshots", []):
        need(picture and os.path.exists(os.path.join(root, "apps", app, picture)), f"app.json's picture {picture} isn't there")

    checks = read("apps", app, "checks.sh")
    need(checks, "there's no checks.sh, so nothing checks it")
    for part in ("CHECKS=", "check_app() {", "ci_part() {"):
        need(not checks or f"\n{part}" in checks, f"checks.sh has no {part.split('(')[0].rstrip('=')}")

    need(f"](apps/{app}/README.md) |" in readme, "it isn't in README.md's table of apps")
    need(f"]({app}/README.md)" in catalogue, "it isn't in apps/README.md's list")
    need(os.path.exists(os.path.join(root, "branding", "src", f"app-{app}.svg")), f"there's no branding/src/app-{app}.svg")
    need(f'"app-{app}"' in drawings, "branding/app-icons.py doesn't draw its icon")
    need(f"`src/app-{app}.svg`" in branding, "it isn't in branding/README.md's table")

for path in sorted(glob.glob(os.path.join(root, "apps", "*", "checks.sh"))):
    if not os.path.exists(os.path.join(os.path.dirname(path), "app.json")):
        problems.append(f"{os.path.relpath(path, root)}: there's no app.json beside it")

print("\n".join(problems + [f"apps: {len(records)} records, {len(problems)} problems"]))
sys.exit(1 if problems or not records else 0)
