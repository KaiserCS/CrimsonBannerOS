# SPDX-License-Identifier: GPL-3.0-or-later
"""Music's ways home: from an album and from the deck back to the shelf, by the buttons a person would press.

python shell/test/music-pages.py utilities/build     (in crimson-gtk/test/in-compositor.sh, with GTK_A11Y=atspi)
"""
from pathlib import Path
import subprocess
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi

ALBUMS, YOUR_MUSIC, OPEN_DECK = "← Albums", "← Your music", "Open the deck"
HOME = "Podcasts"         # the tab, only on the shelf's and the podcasts' pages
binary = Path(sys.argv[1]).resolve() / "crimson-music"
Atspi.init()


def descendants(node):
    node.clear_cache()
    yield node
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child:
            yield from descendants(child)


def showing(start):
    """The button on screen whose name or description starts so, or None."""
    desktop = Atspi.get_desktop(0)
    for i in range(desktop.get_child_count()):
        app = desktop.get_child_at_index(i)
        if not app or app.get_name() != binary.name:
            continue
        for node in descendants(app):
            # "push button" before AT-SPI 2.54
            if node.get_role_name() not in ("button", "push button") or not node.get_state_set().contains(Atspi.StateType.SHOWING):
                continue
            if (node.get_name() or "").startswith(start) or (node.get_description() or "").startswith(start):
                return node
    return None


def wait_for(start, there=True):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        node = showing(start)
        if (node is not None) == there:
            return node
        time.sleep(.1)
    raise AssertionError(f"“{start}” {'never came' if there else 'stayed'} on screen")


def press(start):
    assert wait_for(start).do_action(0), f"“{start}” can't be pressed"


def check(page, *steps):
    """Opens Music at a page of its sample, presses the steps in turn, and expects the shelf."""
    app = subprocess.Popen([binary, "--sample", page])
    try:
        for step in steps:
            press(step)
        wait_for(steps[-1], there=False)
        wait_for(HOME)
        print("Home from the", page, "by", " then ".join(steps), flush=True)
    finally:
        app.terminate()
        app.wait(timeout=5)


check("album", ALBUMS)
check("album", OPEN_DECK, YOUR_MUSIC)
check("shelf", OPEN_DECK, YOUR_MUSIC)
