#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A quick check of the Vala mistakes that only show at compile time, for when valac isn't to hand (a sandbox
# without it): run before pushing, so CI's minutes go on what only CI can find. It isn't a compiler; a clean run
# proves nothing, a warning is nearly always real.
#   tools/lint-vala.py [DIR…]      (default: utilities, apps, greeter, crimson-core, crimson-gtk, software, browser, shell, installer)
import os
import re
import sys

dirs = sys.argv[1:] or ["utilities", "apps", "greeter", "crimson-core", "crimson-gtk", "software", "browser", "shell", "installer"]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
problems = []


def say(path, line, what):
    problems.append(f"{os.path.relpath(path, root)}:{line}: {what}")


def snake(name):
    # as Vala makes C names: an underscore where a lower-case letter or digit meets a capital (WZip → wzip)
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "_", name).lower()


# valac 0.56 frees a nested conditional's owned value (a call, a concatenation, `new`) before it's used when the
# outer conditional's other branch is unowned (a literal, a variable, a field, null): the text comes out as garbage.
# `a ? "x" : b ? s.printf () : "y"` is wrong; if/else, or an owned branch at the top, is right.
COND_TOK = re.compile(r'"""(?:.|\n)*?"""|@?"(?:[^"\\\n]|\\.)*"|\'(?:[^\'\\]|\\.)*\'|//[^\n]*|/\*(?:.|\n)*?\*/|\?\?'
                      r'|\s\?\s|\s:\s|[()\[\]{},;]|[^"\'()\[\]{},;?:/\s]+|\S|\s+?(?=\s[?:]\s)|\s+')


def is_op(tok, op):
    return len(tok) == 3 and tok[1] == op and not tok[0].strip() and not tok[2].strip()


def split_cond(toks):
    depth, q = 0, None
    for i, (s, _) in enumerate(toks):
        depth += 1 if s in "([{" else -1 if s in ")]}" else 0
        if depth == 0 and is_op(s, "?"):
            q = i
            break
    if q is None:
        return None
    depth, nest = 0, 0
    for j in range(q + 1, len(toks)):
        s = toks[j][0]
        depth += 1 if s in "([{" else -1 if s in ")]}" else 0
        if depth == 0 and is_op(s, "?"):
            nest += 1
        elif depth == 0 and is_op(s, ":"):
            if nest == 0:
                return toks[:q], toks[q + 1:j], toks[j + 1:]
            nest -= 1
    return None


def unwrap(toks):
    toks = [x for x in toks if x[0].strip()]
    while len(toks) >= 2 and toks[0][0] == "(" and toks[-1][0] == ")":
        depth = 0
        for i, (s, _) in enumerate(toks):
            depth += 1 if s == "(" else -1 if s == ")" else 0
            if depth == 0 and i < len(toks) - 1:
                return toks
        toks = toks[1:-1]
    return toks


def branch(toks):
    """'cond', 'value' (a number or a boolean: nothing to free), 'owned' or 'unowned'."""
    toks = unwrap(toks)
    if split_cond(toks):
        return "cond"
    text = " ".join('"S"' if s.startswith(('"', '@"')) else s for s, _ in toks)
    if (not toks or re.fullmatch(r"-?[0-9][0-9.xXa-fA-FuUlL]*|true|false", text)
            or re.search(r"\(\s*(?:double|float|int|uint|int64|uint64|long)\s*\)| [*/%] ", text)):
        return "value"
    if text.startswith("new ") or "(" in text or " + " in text or ('"S"' in text and len(toks) > 1 and "??" not in text):
        return "owned"
    return "unowned"


def kinds_in(toks):
    toks = unwrap(toks)
    c = split_cond(toks)
    return {branch(toks)} if not c else kinds_in(c[1]) | kinds_in(c[2])


def check_cond(toks, found):
    toks = unwrap(toks)
    c = split_cond(toks)
    if not c or "value" in kinds_in(toks):
        return
    direct = [branch(c[1]), branch(c[2])]
    nested_owned = any(k == "cond" and "owned" in kinds_in(b) for k, b in zip(direct, c[1:]))
    if nested_owned and "unowned" in direct and "owned" not in direct:
        found.append(toks[0][1])
    for b in c[1:]:
        check_cond(b, found)


def runs(toks):
    """Each expression between separators; a grouping parenthesis keeps its contents, a call's and an index's become
    runs of their own (an index stays as `[ ]`, which is unowned)."""
    stack, grouping, prev = [[]], [], ""
    for tok in toks:
        s = tok[0]
        if not s.strip() or s.startswith(("//", "/*")):
            continue
        if s in "([{":
            grouping.append((s, s == "(" and (prev == "" or prev.strip() in ("?", ":", "=", "(", ",", "+", "return", "&&", "||", "!", "==", "!=", "??"))))
            stack.append([])
        elif s in ")]}":
            inner = stack.pop() if len(stack) > 1 else []
            opened, group = grouping.pop() if grouping else ("(", False)
            if group and not any(x[0] in (",", ";") for x in inner):
                stack[-1] += [("(", tok[1])] + inner + [(")", tok[1])]
            else:
                yield from separate(inner)
                stack[-1] += [("[", tok[1]), ("]", tok[1])] if opened == "[" else [("(", tok[1]), (")", tok[1])]
        else:
            stack[-1].append(tok)
        prev = s
    for s in stack:
        yield from separate(s)


def separate(run):
    cur = []
    for tok in run:
        if tok[0] in (",", ";") or tok[0].strip() in ("=", "+=", "return"):
            if cur:
                yield cur
            cur = []
        else:
            cur.append(tok)
    if cur:
        yield cur


def nested_conditionals(path, text):
    found = []
    for run in runs([(m.group(0), m.start()) for m in COND_TOK.finditer(text)]):
        check_cond(run, found)
    for off in sorted(set(found)):
        say(path, text.count("\n", 0, off) + 1,
            "a nested ?: builds a string while another branch is a literal or a variable: valac frees it too early, use if/else")


# Group as before by source directory. Index the C names once, even when
# several classes in the group have hundreds of methods between them.
sources = {}
by_dir = {}
prefixes = {}
functions = {}
for d in dirs:
    for base, children, names in os.walk(os.path.join(root, d)):
        children[:] = [n for n in children if not n.startswith(("build", "."))]
        for name in sorted(names):
            f = os.path.join(base, name)
            if not name.endswith(".vala") or f in sources:
                continue
            with open(f, encoding="utf-8") as source:
                text = sources[f] = source.read()
            by_dir.setdefault(base, []).append(f)
            ns = re.search(r"^namespace (\w+)", text, re.M)
            prefix = prefixes[f] = snake(ns.group(1)) + "_" if ns else ""
            index = functions.setdefault(base, {})
            for fn in re.findall(r"^(?:public |private |internal )?(?:static )?[\w.<>?\[\]]+ (\w+) \(", text, re.M):
                index.setdefault(prefix + fn, set()).add(fn)

for f, text in sources.items():
    lines = text.split("\n")
    prefix = prefixes[f]
    index = functions[os.path.dirname(f)]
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
    nested_conditionals(f, text)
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
            for fn in index.get(cname + m, ()):
                say(f, text[:start].count("\n") + 1, f"{cls.group(1)}.{m} and the function {fn} are both {cname + m} in C")

# top-level names twice in the sources built together
for d, group in by_dir.items():
    seen = {}
    for f in group:
        text = sources[f]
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
print(f"lint-vala: {len(set(problems))} to look at in {len(sources)} files", file=sys.stderr)
sys.exit(1 if problems else 0)
