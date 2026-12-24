# SPDX-License-Identifier: GPL-3.0-or-later
"""Keyboard-only checks inside the disposable Wayland desktop in check.yml."""
import os
from pathlib import Path
import subprocess
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi

if os.environ.get("WLR_BACKENDS") != "headless" or not os.environ.get("REDSTAR_COMP_SOCKET"):
    sys.exit("Requires an isolated headless redstar-comp")
keys = os.environ["REDSTAR_TRUSTED_INPUT"]
settings, software = [Path(arg).resolve() for arg in sys.argv[1:]]
Atspi.init()


def descendants(node):
    node.clear_cache()
    yield node
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child:
            yield from descendants(child)


def press(sequence):
    subprocess.run([keys, *sequence.split()], check=True)


def expect(name, state=None, enabled=True):
    deadline = time.monotonic() + 8
    last = None
    while time.monotonic() < deadline:
        for app in Atspi.get_desktop(0):
            if app.get_name() not in ("crimson-settings", "crimson-software"):
                continue
            for node in descendants(app):
                states = node.get_state_set()
                if states.contains(Atspi.StateType.FOCUSED):
                    last = node.get_name()
                    if last == name and (state is None or states.contains(state) == enabled):
                        print("Focused", name, flush=True)
                        return node.get_description()
        time.sleep(.1)
    raise AssertionError(f"Expected {name} (state={state}, enabled={enabled}), last focus was {last}")


keyboard = subprocess.Popen([keys, "~110000"])
try:
    app = subprocess.Popen([settings, "--sample"])
    try:
        time.sleep(2)
        press("+ctrl f -ctrl")
        expect("Find a setting")
        press("o r c a down")
        expect("Accessibility", Atspi.StateType.PRESSED, False)
        press("enter ~400 tab")
        expect("Use high contrast", Atspi.StateType.CHECKED, False)
        press("space")
        expect("Use high contrast", Atspi.StateType.CHECKED)
        press("space")
        expect("Use high contrast", Atspi.StateType.CHECKED, False)
        press("f6")
        expect("Accessibility", Atspi.StateType.PRESSED)
    finally:
        app.terminate()
        app.wait()

    app = subprocess.Popen([software, "--sample", "review"])
    try:
        time.sleep(2)
        press("+ctrl f -ctrl")
        expect("Search programs")
        press("f6")
        expect("Cancel")
        press("enter")
        expect("More about Atlas")
        press("+ctrl f -ctrl")
        expect("Search programs")
        for query, name, summary in (("inkscape", "Inkscape", "Vector drawing"),
                                     ("nano", "nano", "Pico editor")):
            press(" ".join(query) + " down")
            assert summary in expect(name)
            press("enter")
            expect("Back to Search")
            press("esc")
            expect(name)
            press("f6")
            expect("Explore", Atspi.StateType.PRESSED)
            press("+ctrl f -ctrl")
            expect("Search programs")
    finally:
        app.terminate()
        app.wait()
finally:
    keyboard.terminate()
    keyboard.wait()
