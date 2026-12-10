#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A quick check of the Vala mistakes that only show at compile time, for when valac isn't to hand (a sandbox
# without it): run before pushing, so CI's minutes go on what only CI can find. It isn't a compiler; a clean run
# proves nothing, a warning is nearly always real.
#   tools/lint-vala.py [DIR…]      (default: utilities, apps, greeter, crimson-gtk, software, browser, shell)
import os
import re
import sys

dirs = sys.argv[1:] or ["utilities", "apps", "greeter", "crimson-gtk", "software", "browser", "shell"]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
problems = []


def say(path, line, what):
    problems.append(f"{os.path.relpath(path, root)}:{line}: {what}")


def snake(name):
    # as Vala makes C names: an underscore where a lower-case letter or digit meets a capital (WZip → wzip)
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "_", name).lower()


files = []
for d in dirs:
    for base, _, names in os.walk(os.path.join(root, d)):
        if "/build" in base or "/." in base:
            continue
        files += [os.path.join(base, n) for n in names if n.endswith(".vala")]

# names each build's sources share a namespace in: by directory
by_dir = {}
for f in files:
    by_dir.setdefault(os.path.dirname(f), []).append(f)

for f in files:
    text = open(f, encoding="utf-8").read()
    lines = text.split("\n")
    ns = re.search(r"^namespace (\w+)", text, re.M)
    prefix = snake(ns.group(1)) + "_" if ns else ""
    for i, line in enumerate(lines, 1):
        code = line.split("//")[0]
        # names gcc predefines as macros (linux = 1): a field, variable or parameter called so won't compile
        bare = re.sub(r'"(?:[^"\\]|\\.)*"', '""', code)
        m = re.search(r"(?<![\w.\"])(linux|unix|i386)\b(?!\s*\()", bare)
        if m and not re.match(r"\s*(namespace|using)\b", bare):
            say(f, i, f"'{m.group(1)}' is a C macro (gcc predefines it): name it otherwise")
        # GTK's vapi changed: valac 0.56.19 (Arch) takes DragIcon.get_for_drag for a constructor, 0.56.16 doesn't
        if "DragIcon.get_for_drag" in code:
            say(f, i, "Gtk.DragIcon.get_for_drag won't compile with newer valac: use DragSource.set_icon")
        # out-variables read in the same condition before Vala believes they're set
        m = re.match(r"\s*(unichar|MatchInfo|Gst\.MapInfo|string|int|uint|int64|double|bool)\??\s+(\w+);\s*$", code)
        if m:
            var = m.group(2)
            rest = "\n".join(lines[i:i + 6])
            if re.search(r"&&[^;\n]*out " + var + r"\b", rest) or re.search(r"out " + var + r"\)\s*&&", rest) and re.search(r"!=\s*null\s*&&[^;\n]*out " + var, rest):
                say(f, i, f"`{var}` is set through `out` inside a condition: give it a value where it's declared")
        if re.search(r"\bunichar \w+; *\w", code):
            say(f, i, "a unichar declared on a line and read at once: `unichar c = 0;`")
        # yield inside an expression
        if re.search(r"[+*]\s*yield\b", code):
            say(f, i, "`yield` inside an expression: give it a statement of its own")
        # literals over 0x7FFFFFFF are int64, and don't go into uint32 without a cast
        for lit in re.findall(r"(?<![\w)])0x([0-9A-Fa-f]{8})\b", code):
            if int(lit, 16) > 0x7FFFFFFF and "(uint32)" not in code and "uint64" not in code and "int64" not in code:
                say(f, i, f"0x{lit} is an int64 literal: cast it, `(uint32) 0x{lit}`")
        # `sealed` became a keyword
        if re.search(r"\b(var|string|int|bool) sealed\b", code):
            say(f, i, "`sealed` is a keyword")
    # a property's own setter or getter against a method of that name
    for cls in re.finditer(r"^(?:public |private |internal )?(?:abstract )?class (\w+)[^{]*\{", text, re.M):
        start = cls.end()
        depth, j = 1, start
        while j < len(text) and depth:
            depth += {"{": 1, "}": -1}.get(text[j], 0)
            j += 1
        body = text[start:j]
        props = re.findall(r"^\s*(?:public|private|internal|protected)[^(\n;=]*?\s(\w+)\s*\{\s*(?:owned )?get([^\n]*)", body, re.M)
        methods = set(re.findall(r"^\s*(?:public|private|internal|protected)?\s*(?:static |override |virtual |async )*[\w.<>?\[\]]+ (\w+) \(", body, re.M))
        for p, rest in props:
            for acc in (["set_" + p] if "set" in rest else []) + ["get_" + p]:
                if acc in methods:
                    say(f, text[:start].count("\n") + 1, f"class {cls.group(1)}: method {acc} clashes with property {p}'s accessor")
        cname = prefix + snake(cls.group(1)) + "_"
        for m in methods:
            others = [g for g in by_dir[os.path.dirname(f)] for _ in [0]]
            for g in others:
                gt = open(g, encoding="utf-8").read()
                gns = re.search(r"^namespace (\w+)", gt, re.M)
                gp = snake(gns.group(1)) + "_" if gns else ""
                for fn in re.findall(r"^(?:public |private |internal )?(?:static )?[\w.<>?\[\]]+ (\w+) \(", gt, re.M):
                    if gp + fn == cname + m:
                        say(f, text[:start].count("\n") + 1, f"{cls.group(1)}.{m} and the function {fn} are both {cname + m} in C")

# top-level names twice in the sources built together
for d, group in by_dir.items():
    seen = {}
    for f in group:
        text = open(f, encoding="utf-8").read()
        if "int main (" in text:
            continue
        for m in re.finditer(r"^(?:public |internal )?(?:abstract )?(?:class|interface|struct|enum|delegate [\w.<>?\[\]]+|const [\w\[\]]+) (\w+)|^(?:public |internal )?(?:static )?[\w.<>?\[\]]+ (\w+) \(", text, re.M):
            name = m.group(1) or m.group(2)
            if name in ("main",):
                continue
            line = text[:m.start()].count("\n") + 1
            if name in seen and seen[name][0] != f:
                say(f, line, f"`{name}` is also at {os.path.relpath(seen[name][0], root)}:{seen[name][1]}")
            seen.setdefault(name, (f, line))

for p in sorted(set(problems)):
    print(p)
print(f"lint-vala: {len(set(problems))} to look at in {len(files)} files", file=sys.stderr)
sys.exit(1 if problems else 0)
