#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes utilities/data/emoji.tsv, the emoji the panel on Super+. shows: run it again for a new Unicode version.

    python3 tools/emoji-list.py [--unicode /usr/share/unicode]

It reads Unicode's own lists, Arch's unicode-emoji (the emoji, their order and groups) and unicode-cldr-annotations
(the words they're found by), and leaves out what the installed Noto Color Emoji can't draw. One line each: group,
emoji, "t" when it comes in skin tones and "o" when it is one of our own drawings (assets/emoji), name, words. The
result is committed, so a build needs none of this.
"""
import os
import re
import sys
import xml.etree.ElementTree as ET

from fontTools.ttLib import TTFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GROUPS = {"Smileys & Emotion": "smileys", "People & Body": "people", "Animals & Nature": "nature", "Food & Drink": "food",
          "Travel & Places": "travel", "Activities": "activities", "Objects": "objects", "Symbols": "symbols", "Flags": "flags"}
FONT = "/usr/share/fonts/noto/NotoColorEmoji.ttf"
TONES = "🏻🏼🏽🏾🏿"
VS = "\ufe0f"

unicode_dir = sys.argv[sys.argv.index("--unicode") + 1] if "--unicode" in sys.argv else "/usr/share/unicode"
drawable = TTFont(FONT, lazy=True).getBestCmap()
ours = {"".join(chr(int(c, 16)) for c in f[:-4].split("-")) for f in os.listdir(os.path.join(ROOT, "assets", "emoji"))}

words = {}
for a in ET.parse(os.path.join(unicode_dir, "cldr/common/annotations/en.xml")).iter("annotation"):
    if a.get("type") != "tts":
        words[a.get("cp").replace(VS, "")] = [w.strip() for w in a.text.split("|")]

# words of ours that Unicode's lack
for e, extra in {"🚩": ["red", "banner"], "🌾": ["wheat"], "🛠": ["work"]}.items():
    words[e] = sorted({*words[e], *extra})

rows, group = [], None
with open(os.path.join(unicode_dir, "emoji/emoji-test.txt"), encoding="utf-8") as f:
    for line in f:
        if line.startswith("# group: "):
            group = GROUPS.get(line[9:].strip())
        elif line.startswith("# Version:"):
            version = line.split()[-1]
        m = re.match(r"([0-9A-F ]+?)\s*; fully-qualified\s*# \S+ E[\d.]+ (.+)", line)
        if m and group and all(int(c, 16) in drawable for c in m[1].split() if c != "FE0F"):
            rows.append((group, "".join(chr(int(c, 16)) for c in m[1].split()), m[2]))

# the hammer and sickle, a plain symbol to Unicode, goes beside the peace symbol
at = next(i for i, r in enumerate(rows) if r[2] == "peace symbol")
rows.insert(at, ("symbols", "☭", "hammer and sickle"))
words["☭"] = sorted({*words.get("☭", []), "communism", "hammer", "labour", "party", "sickle", "workers"})

every = {r[1] for r in rows}
out = os.path.join(ROOT, "utilities", "data", "emoji.tsv")
count = 0
with open(out, "w", encoding="utf-8") as f:
    f.write(f"# Emoji {version}, from Unicode's emoji-test.txt and CLDR's English annotations. © Unicode, Inc., Unicode License v3 (Unicode-3.0).\n")
    f.write("# Made by tools/emoji-list.py: group, emoji, t (skin tones) and o (our own drawing), name, words.\n")
    for group, e, name in rows:
        if any(t in e for t in TONES):
            continue
        # a skin tone goes after the first character, in place of its variation selector (Emoji.toned does the same)
        toned = all(e[0] + t + e[1:].removeprefix(VS) in every for t in TONES)
        bare = e.replace(VS, "")
        more = [w for w in words.get(bare, []) if w.lower() != name.lower()]
        f.write("\t".join((group, e, ("t" if toned else "") + ("o" if bare in ours else ""), name, "|".join(more))).rstrip("\t") + "\n")
        count += 1
print(f"{os.path.relpath(out, ROOT)}: {count} emoji (Emoji {version})")
