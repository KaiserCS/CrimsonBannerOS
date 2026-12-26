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
shell = Path(sys.argv[1]).resolve()
keys = str(shell.with_name("keys"))
# Expose the panel binary and disposable speech fixtures. Launching the first-run Welcome window
# would change focus during this test.
panel = Path(os.environ["XDG_RUNTIME_DIR"]) / "crimson-panels"
panel.symlink_to(Path(sys.argv[2]).resolve())
os.environ["PATH"] = f"{panel.parent}:{os.environ['PATH']}"
# Exercise automatic recording without ever opening a real audio device.
recorder = panel.with_name("ffmpeg")
recorder.write_text('#!/bin/sh\necho $$ > "$XDG_RUNTIME_DIR/recording-pid"\nexec sleep 35\n')
recorder.chmod(0o700)
panel.with_name("whisper-cli").symlink_to("/usr/bin/false")
model = Path(os.environ["XDG_CONFIG_HOME"]) / "crimson-models" / "whisper-model"
model.parent.mkdir(parents=True, exist_ok=True)
model.write_text(str(recorder))
recording = panel.with_name("recording-pid")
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


def expect(name, pressed=None):
    deadline = time.monotonic() + 8
    last = None
    while time.monotonic() < deadline:
        for app in Atspi.get_desktop(0):
            if app.get_name() not in ("crimson-shell", "crimson-panels"):
                continue
            for node in descendants(app):
                states = node.get_state_set()
                if states.contains(Atspi.StateType.FOCUSED):
                    last = node.get_name()
                    if last == name and (pressed is None or states.contains(Atspi.StateType.PRESSED) == pressed):
                        print("Focused", name, flush=True)
                        return
        time.sleep(.1)
    raise AssertionError(f"Expected {name} (pressed={pressed}), last focus was {last}")


# Keep a keyboard connected between key sequences on the headless seat.
keyboard = subprocess.Popen([keys, "~110000"])
desktop = subprocess.Popen([shell])
try:
    time.sleep(4)
    press("+super t -super")
    expect("Start")
    press("right")
    expect("Task View")
    press("right")
    expect("Voice Assistant")
    assert not recording.exists(), "focusing the microphone started capture"
    press("space")
    expect("Finish")
    deadline = time.monotonic() + 3
    while not recording.exists() and time.monotonic() < deadline:
        time.sleep(.05)
    process = Path("/proc") / str(int(recording.read_text()))
    assert process.exists(), "opening Voice Assistant did not start capture"
    press("esc")
    expect("Voice Assistant")
    deadline = time.monotonic() + 3
    while process.exists() and time.monotonic() < deadline:
        time.sleep(.05)
    assert not process.exists(), "closing Voice Assistant left capture running"
    press("+shift f10 -shift")
    expect("Task Manager")
    press("esc")
    expect("Voice Assistant")
    press("right")
    expect("Files")
    press("+shift f10 -shift")
    expect("Open")
    press("esc")
    expect("Files")
    press("+super b -super")
    expect("Quick Settings and notifications")
    press("super")
    expect("Search apps, files, settings and the web")
    press("esc")
    expect("Start")
    subprocess.run(["busctl", "--user", "call", "org.freedesktop.Notifications",
                    "/org/freedesktop/Notifications", "org.freedesktop.Notifications",
                    "Notify", "susssasa{sv}i", "Test", "0", "", "Reminder", "Example",
                    "0", "0", "0"], check=True)
    press("+super n -super")
    expect("Do not disturb")
    press("f6")
    expect("Dark mode", True)
    press("space")
    expect("Dark mode", False)
    press("f6")
    expect("Do not disturb")
    press("space")
    time.sleep(.6)
    expect("Do not disturb")
    press("tab")
    expect("Test · Reminder")
    press("tab")
    expect("Dismiss Test · Reminder")
    press("space")
    expect("Do not disturb")
    press("esc")
    time.sleep(.5)
    assert not any(app.get_name() == "crimson-panels" and app.get_child_count()
                   for app in Atspi.get_desktop(0)), "Escape left the sidebar open"

    # The emoji panel, by the keyboard alone: found by a word and picked, which closes it. (Only the session's own shell
    # may type into a window, which this one isn't: compositor/test/edgetest.c checks that part.)
    press("+super . -super")
    expect("Search emoji")
    press("r o s e ~600 down")
    expect("rose")
    press("enter")
    time.sleep(.8)
    used = Path(os.environ["XDG_CONFIG_HOME"]) / "redstaros" / "emoji"
    assert "\U0001f339" in used.read_text().splitlines(), "the emoji picked was not remembered"
    assert not any(app.get_name() == "crimson-panels" and app.get_child_count()
                   for app in Atspi.get_desktop(0)), "picking an emoji left its panel open"
finally:
    for child in (desktop, keyboard):
        child.terminate()
        child.wait(timeout=5)
