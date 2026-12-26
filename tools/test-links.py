#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The guides' links: every link in a Markdown file to another file here, or to a heading, leads somewhere. Links to the
# web aren't followed, so it works offline and asks nobody anything.
#   tools/test-links.py [FOLDER]      (default: this tree)
import os
import re
import subprocess
import sys
import urllib.parse

root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
FENCE = re.compile(r"^ {0,3}(```|~~~).*?(?:^ {0,3}\1[`~]*[ \t]*$|\Z)", re.S | re.M)
CODE = re.compile(r"(?<!`)(`+)(?!`)(.+?)(?<!`)\1(?!`)", re.S)
LINK = re.compile(r"\]\(\s*<?([^)\s>]+)>?(?:\s+[\"'][^)]*)?\)")


def guides():
    # Git's list, with new files, where there is one; a source ZIP has none
    git = subprocess.run(["git", "-C", root, "ls-files", "-z", "-co", "--exclude-standard", "*.md"],
                         capture_output=True, text=True)
    if git.returncode == 0:
        return sorted(f for f in git.stdout.split("\0") if f and os.path.exists(os.path.join(root, f)))
    return sorted(os.path.relpath(os.path.join(d, f), root) for d, _, fs in os.walk(root) for f in fs if f.endswith(".md"))


def blank(match):
    return re.sub(r"[^\n]", " ", match.group())     # the lines stay where they were


def read(path):
    with open(os.path.join(root, path), encoding="utf-8") as f:
        return FENCE.sub(blank, f.read())


def slug(heading):
    # as GitHub makes a heading's address
    words = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", heading).strip().lower()
    return re.sub(r"[^\w\- ]", "", words).replace(" ", "-")


kept = {}


def anchors(path):
    if path not in kept:
        text, seen, found = read(path), {}, set()
        for heading in re.findall(r"^ {0,3}#{1,6}[ \t]+(.*?)[ \t]*#*[ \t]*$", text, re.M):
            name = slug(heading)
            n = seen[name] = seen.get(name, -1) + 1
            found.add(f"{name}-{n}" if n else name)
        kept[path] = found | set(re.findall(r'<[^>]*\b(?:id|name)="([^"]+)"', text))
    return kept[path]


broken, count, files = [], 0, guides()
for guide in files:
    text = CODE.sub(blank, read(guide))
    for link in LINK.finditer(text):
        target = link.group(1)
        if re.match(r"[a-z][a-z0-9+.-]*:|//", target, re.I):
            continue
        count += 1
        path, _, anchor = target.partition("#")
        path = urllib.parse.unquote(path)
        to = os.path.normpath(os.path.join(os.path.dirname(guide), path)) if path else guide
        where = f"{guide}:{text.count(chr(10), 0, link.start()) + 1}"
        if not os.path.exists(os.path.join(root, to)):
            broken.append(f"{where}: no file {target}")
        elif anchor and to.endswith(".md") and urllib.parse.unquote(anchor) not in anchors(to):
            broken.append(f"{where}: no heading {target}")

print("\n".join(broken + [f"links: {count} in {len(files)} guides, {len(broken)} broken"]))
sys.exit(1 if broken or not files else 0)
