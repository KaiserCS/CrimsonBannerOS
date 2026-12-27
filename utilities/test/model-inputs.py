# SPDX-License-Identifier: GPL-3.0-or-later
"""Catch accidental transitive links without editing files in the checkout."""
import json
from pathlib import Path
import subprocess
import sys

ninja, build = sys.argv[1:]
targets = json.loads(Path(build, "meson-info", "intro-targets.json").read_text())
executables = {t["name"] for t in targets if t["type"] == "executable"}

# List consumers by feature, including tests. Check Ninja's full input graph so
# that a library linked indirectly through the GTK code is caught too.
consumers = {}


def expect(sources, apps, tests):
    names = {"crimson-" + name for name in apps.split()} | set(tests.split())
    for source in sources.split():
        consumers[source + ".vala"] = names


expect("calcmodel", "calculator", "calculator-unit")
expect("clockmodel", "clock", "clock-unit")
expect("notesmodel", "notes", "notes-unit")
expect("memosmodel", "voice-memos", "voice-memos-unit")
expect("imagemodel", "image-viewer", "image-viewer-unit")
expect("media", "camera screenshot screen-recorder", "capture-unit")
expect("calendarmodel holidays", "calendar panels", "calendar-unit panels-unit")
expect("panelsmodel emojimodel", "panels", "panels-unit")
expect("games", "blocks pong mahjongg gems", "games-unit")
expect("scores", "blocks pong mahjongg gems breaker chess settings", "games-unit")
expect("system", "task-manager settings", "system-unit")
expect("specifications", "task-manager", "system-unit")
expect("disks", "disks task-manager backup welcome", "system-unit backup-unit")
expect("terminalmodel", "terminal", "terminal-unit")
expect("filesmodel", "files file-chooser unpack welcome", "files-unit file-chooser-unit unpack-unit")
expect("windowsdrive windowscopy", "welcome", "files-unit")
expect("studiomodel", "studio", "studio-unit")
expect("wallpapermodel", "wallpaper", "wallpaper-unit")
expect("vpnmodel", "settings", "vpn-unit")
# Settings also uses the key helpers when configuring a VPN.
expect("messengermodel", "messenger settings", "messenger-unit")
expect("videomodel dvd", "video", "video-unit dvd-test")
expect("musicmodel podcastmodel", "music", "music-unit")
# Files creates blank documents using Writer's model.
expect("writermodel writerformats", "writer files", "writer-unit revise-unit")
expect("officeformats", "writer files slides sheets", "writer-unit revise-unit sheets-unit slides-unit")
expect("zipwriter", "writer files slides sheets unpack", "writer-unit revise-unit sheets-unit slides-unit unpack-unit")

expect("playbackmodel", "music video", "music-unit video-unit dvd-test")
expect("sheetsmodel sheetsformula sheetsformats sheetsxlsx sheetsods sheetschartmodel", "sheets files", "sheets-unit")
expect("slidesmodel", "slides files", "slides-unit")
expect("slidesodp slidespptxread slidespptxwrite", "slides", "slides-unit")
expect("backupmodel backuprun backuprestore", "backup", "backup-unit")
expect("unpackmodel", "unpack", "unpack-unit")
expect("filechoosermodel", "file-chooser", "file-chooser-unit")
expect("revisemodel", "writer", "revise-unit")

actual = {name: set() for name in consumers}
for target in sorted(executables):
    paths = subprocess.check_output([ninja, "-C", build, "-t", "inputs", target], text=True)
    for path in paths.splitlines():
        if Path(path).parent.name != "src":
            continue
        source = Path(path).name
        if source in actual:
            actual[source].add(target)

problems = []
for source, expected in consumers.items():
    extra = actual[source] - expected
    missing = expected - actual[source]
    if extra:
        problems.append(f"{source} would also rebuild {sorted(extra)}")
    if missing:
        problems.append(f"{source} missing from {sorted(missing)}")
if problems:
    sys.exit("\n".join(problems))
