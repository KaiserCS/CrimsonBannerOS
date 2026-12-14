# SPDX-License-Identifier: GPL-3.0-or-later
"""Run only in a disposable Xvfb session with its own accessibility bus."""
import os
import subprocess
import sys
import time
import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi

Atspi.init()


def descendants(node):
    yield node
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child:
            yield from descendants(child)


def wait_for(check, description):
    for _ in range(100):
        for app in Atspi.get_desktop(0):
            if app.get_name() == "crimson-login":
                for node in descendants(app):
                    if check(node):
                        return node
        time.sleep(.05)
    raise AssertionError(description)


def focused(node):
    return node.get_state_set().contains(Atspi.StateType.FOCUSED)


def password():
    return wait_for(lambda n: n.get_role() == Atspi.Role.PASSWORD_TEXT and focused(n)
                    and n.get_name().startswith("Password for "), "named password field with focus")


def key(name):
    subprocess.run(["xdotool", "key", name], check=True)


if os.environ.get("CRIMSON_TEST_XVFB") != "1":
    sys.exit("Use the isolated Xvfb test command in check.yml")
login = subprocess.Popen([sys.argv[1], "--demo"])
try:
    password()
    key("Tab")
    wait_for(lambda n: n.get_name() == "Sign in" and focused(n), "Tab to Sign in")
    key("shift+Tab")
    password()
    key("x")
    field = password()
    assert Atspi.Text.get_text(field, 0, -1) != "x", "password exposed over AT-SPI"
    key("Escape")
    key("Return")
    wait_for(lambda n: "That password didn't work" in n.get_name(), "Escape clears the demo password")
    password()
    key("x")
    key("Return")
    wait_for(lambda n: "would now get" in n.get_name(), "keyboard retry after rejection")
    password()
    print("Greeter keyboard and AT-SPI checks passed")
finally:
    login.terminate()
    login.wait(timeout=5)
