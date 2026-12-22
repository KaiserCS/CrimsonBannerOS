# SPDX-License-Identifier: GPL-3.0-or-later
"""Settings shows a control as unavailable when the desktop doesn't know its setting, and a link to a page that isn't
there opens Appearance: neither fails to build. So compare the names Settings uses with the ones the desktop has."""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[2]
settings = {p.name: p.read_text() for p in sorted((root / "utilities/src").glob("settings*.vala"))}
desktop = (root / "shell/session/shellsettings.vala").read_text()
browser = (root / "shell/session/browserdata.vala").read_text()
problems = []

# what the desktop has: its table of settings, the browser's, and those it answers for by name
kept = set(re.findall(r'\{ "(\w+)", Kind\.', desktop))
kept |= set(re.findall(r'\{ "(Browser\w+)", "\w+" \}', browser))
kept |= set(re.findall(r'"(\w+)"', re.search(r'foreach \(var n in new string\[\] \{([^}]*)\}\) t\.insert \(n, get \(n\)\)', desktop)[1]))
answered = kept | set(re.findall(r't\.insert \("(\w+)"', desktop))
assert {"Theme", "Sounds", "InstalledVersion"} <= answered, "the desktop's settings weren't found"

text = r'"(?:[^"\\]|\\.)*"'
changed, read = {}, {}
for name, source in settings.items():
    for pattern, found in ((r'\b(?:add_choice|add_toggle|installed_choice|change\.begin|set_setting) \("(\w+)",', changed),
                           (rf'\b(?:choice|toggle) \(\w+, {text}, "(\w+)"', changed),
                           (r'(?:values\.lookup|values\.contains) \("(\w+)"\)', read)):
        for key in re.findall(pattern, source):
            found.setdefault(key, name)
assert len(changed) > 50, "Settings' controls weren't found"
problems += [f"{where}: {key} can be changed in Settings, but the desktop has no such setting"
             for key, where in sorted(changed.items()) if key not in kept]
problems += [f"{where}: {key} is read in Settings, but the desktop never sends it"
             for key, where in sorted(read.items()) if key not in answered]

# every link to a page names one Settings has
pages = set(re.findall(r'"([^"]+)"', re.search(r'NATIVE_PAGES = \{(.*?)\};', settings["settings.vala"], re.S)[1]))
links = 0
for path in sorted((root / "shell/src").glob("*.vala")):
    for page in re.findall(r'"crimson-settings:([^"]+)"|open_settings \("([^"]+)"\)', path.read_text()):
        links += 1
        page = page[0] or page[1]
        if page not in pages | {"Wallpapers"}:
            problems.append(f"{path.name}: links to Settings' {page} page, and there isn't one")
assert links > 4, "the links to Settings weren't found"

if problems:
    sys.exit("\n".join(problems))
print(f"{len(changed)} settings and {links} links checked")
