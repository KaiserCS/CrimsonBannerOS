# SPDX-License-Identifier: GPL-3.0-or-later
"""What a screen reader needs of Crimson Online, asked of the real browser through AT-SPI (run by screen-reader.sh, on a screen of its own)."""
import subprocess
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib

browser, page, log = sys.argv[1:]
failed = 0


def check(ok, what):
    global failed
    print("PASS" if ok else "FAIL", what, flush=True)
    failed += not ok


def within(node, depth=0):
    if depth > 60:
        return
    node.clear_cache()
    yield node
    for i in range(min(node.get_child_count(), 300)):
        child = node.get_child_at_index(i)
        if child:
            yield from within(child, depth + 1)


def everything():
    for i in range(Atspi.get_desktop(0).get_child_count()):
        app = Atspi.get_desktop(0).get_child_at_index(i)
        if app and "online" in (app.get_name() or ""):
            yield from within(app)


def document(title):
    for _ in range(60):
        try:
            for node in everything():
                if node.get_role_name() == "document web" and node.get_name() == title:
                    return node
        except GLib.Error:
            pass
        time.sleep(.2)
    return None


def key(*keys):
    subprocess.run(["xdotool", "key", "--clearmodifiers", *keys], check=True)
    time.sleep(.5)


def focused():
    """The name of what has the keyboard: the innermost, as a page's document has it too."""
    try:
        names = [n.get_name() for n in everything() if n.get_state_set().contains(Atspi.StateType.FOCUSED)]
    except GLib.Error:
        return ""
    return names[-1] if names else ""


def question(ask, *args):
    try:
        return ask(*args)
    except GLib.Error as e:
        return e.message


def ask_everything(doc):
    """All that Orca may ask about text, at every place in it."""
    asked = 0
    for node in list(within(doc)):
        if not node.get_text_iface():
            continue
        length = Atspi.Text.get_character_count(node)
        for at in range(min(length, 60) + 1):
            for size in (1, 2, 3, 4):
                question(Atspi.Text.get_string_at_offset, node, at, Atspi.TextGranularity(size))
            question(Atspi.Text.get_attribute_run, node, at, True)
            asked += 5
        for ask in (Atspi.Text.get_caret_offset, Atspi.Text.get_n_selections):
            question(ask, node)
        question(Atspi.Text.get_selection, node, 0)
    return asked


Atspi.init()
app = subprocess.Popen([browser, "redstar:start"], stderr=open(log, "w"))
try:
    window = subprocess.run(["timeout", "20", "xdotool", "search", "--sync", "--onlyvisible", "--name", "Crimson"],
                            capture_output=True, text=True, check=True).stdout.split()[-1]
    subprocess.run(["xdotool", "windowfocus", window], check=True)
    time.sleep(5)
    seen = []
    while len(seen) < 14 and not any("Extension Store" in s for s in seen):
        key("Tab")
        seen.append(focused())
    check(any("Extension Store" in s for s in seen), f"the page a window opens with is there to read ({seen})")

    key("ctrl+l")
    subprocess.run(["xdotool", "type", "--delay", "20", page], check=True)
    key("Return")
    doc = document("Sign up")
    check(doc is not None, "so is one that's gone to")
    time.sleep(1)
    seen = []
    for _ in range(9):
        key("Tab")
        seen.append(focused())
    want = ["first link", "citation needed", "Star", "Your name", "Password", "Agree", "Colour", "Send", "Back"]
    got = [s.replace("\u200a", "").strip() for s in seen]
    if "Red" in got:                                    # (the choice in the list has it too)
        got[got.index("Red")] = "Colour"
    # (a box's name can have what's in it after its label)
    check(all(g.startswith(w) for g, w in zip(got, want)), f"Tab goes through the page and out of it again ({got})")

    doc = document("Sign up")
    line = None
    for node in within(doc) if doc else []:
        if node.get_role_name() == "paragraph":
            line = question(Atspi.Text.get_string_at_offset, node, 1, Atspi.TextGranularity.LINE)
    check(getattr(line, "content", "").startswith("“Some”"), "a line can be read")
    check(doc and ask_everything(doc) > 300, "every line, word and look is asked for")
    key("ctrl+l", "Escape", "Tab", "ctrl+a")
    check(doc and ask_everything(doc) > 300, "and again with the page selected")

    def menu_over(role, name, selecting):
        """What a right click offers over that part of the page, with what's in it selected."""
        doc = document("Sign up")
        node = next(n for n in within(doc) if n.get_role_name() == role and (n.get_name() or "").startswith(name))
        # (its place is within the page, which has the window's lower right corner but for 8 pixels)
        box, all_of_it = (n.get_extents(Atspi.CoordType.WINDOW) for n in (node, doc))
        size = subprocess.run(["xdotool", "getwindowgeometry", "--shell", window], capture_output=True, text=True, check=True).stdout
        size = dict(line.split("=") for line in size.split())
        x = str(int(size["WIDTH"]) - 8 - all_of_it.width + box.x + 20)
        y = str(int(size["HEIGHT"]) - 8 - all_of_it.height + box.y + box.height // 2)
        subprocess.run(["xdotool", "mousemove", "--window", window, x, y, "click", "1"], check=True)
        key(selecting)
        subprocess.run(["xdotool", "mousemove", "--window", window, x, y, "click", "3"], check=True)
        time.sleep(1)
        items = [n for n in everything() if n.get_role_name() == "menu item" and n.get_state_set().contains(Atspi.StateType.SHOWING)]
        names = [next((n.get_name() for n in within(item) if n.get_name()), "") for item in items]
        key("Escape")
        return [n for n in names if n not in ("", "Red", "Blue")]           # (those are the page's own)

    names = menu_over("heading", "Sign up", "ctrl+a")
    if names:
        check(any(n.startswith("Search DuckDuckGo for “Sign up “Some” first link") for n in names), f"a right click on selected words offers a search for them ({names})")
        names = menu_over("entry", "Your name", "ctrl+a")
        check("Search DuckDuckGo for “Привет мир”" in names, f"and on those in a box ({names})")
        names = menu_over("password text", "Password", "ctrl+a")
        check(names and not any(n.startswith("Search") for n in names), f"but never on a password ({names})")
    else:
        print("SKIP the search for selected words: this GTK doesn't tell a screen reader what its menus say")
    check(document("Sign up") is not None and "process ended" not in open(log).read(), "and the page is still there")
finally:
    app.terminate()
    app.wait()
print(f"{failed} failed")
sys.exit(failed > 0)
