# SPDX-License-Identifier: GPL-3.0-or-later
"""The file chooser, asked over D-Bus as xdg-desktop-portal asks it, and answered through its accessible controls.
On a session bus and a display of its own:
    file-chooser.py crimson-file-chooser"""
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, Gio, GLib

NAME = "org.freedesktop.impl.portal.desktop.crimson"
DESKTOP = "/org/freedesktop/portal/desktop"

# (at-spi2-core renamed it)
BUTTON = getattr(Atspi.Role, "PUSH_BUTTON", None) or Atspi.Role.BUTTON

home = Path(tempfile.mkdtemp(prefix="file-chooser-"))
docs = home / "Documents"
docs.mkdir()
(docs / "Kept").mkdir()
(docs / "old.txt").write_text("old")
(docs / "picture.png").write_bytes(b"")
env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"), XDG_DATA_HOME=str(home / ".local/share"),
           G_DEBUG="fatal-criticals")

# The portal waits for the chooser as both start. This one has the portal's name and never answers, so a chooser that
# asks it for anything before it's ready doesn't start in time.
portal = subprocess.Popen([sys.executable, "-c", """
from gi.repository import Gio, GLib
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
bus.call_sync('org.freedesktop.DBus', '/', 'org.freedesktop.DBus', 'RequestName',
              GLib.Variant('(su)', ('org.freedesktop.portal.Desktop', 0)), None, 0, -1, None)
print('ready', flush=True)
GLib.MainLoop().run()
"""], stdout=subprocess.PIPE, text=True)
if portal.stdout.readline() != "ready\n":
    sys.exit("no portal to stand in")
portal.send_signal(signal.SIGSTOP)

Atspi.init()
service = subprocess.Popen([Path(sys.argv[1]).resolve()], env=env)
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
asked = 0


def settle():
    while GLib.MainContext.default().iteration(False):
        pass


def until(found, what, seconds=15):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        settle()
        try:
            got = found()
        except GLib.Error:      # a control that went while it was looked at
            got = None
        if got:
            return got
        time.sleep(.05)
    raise AssertionError(what)


def nodes(node):
    node.clear_cache()
    yield node
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child:
            yield from nodes(child)


def control(name, role):
    def look():
        desktop = Atspi.get_desktop(0)
        for app in [desktop.get_child_at_index(i) for i in range(desktop.get_child_count())]:
            if app and app.get_process_id() == service.pid:
                for node in nodes(app):
                    states = node.get_state_set()
                    if (node.get_name() == name and node.get_role() == role and states.contains(Atspi.StateType.SHOWING)
                            and states.contains(Atspi.StateType.SENSITIVE)):
                        return node
    return until(look, f"no {name!r} to use")


def press(name):
    control(name, BUTTON).do_action(0)


def ask(method, title="", parent="", **options):
    """Asks, and gives a function that waits for the answer, and the question's own path."""
    global asked
    asked += 1
    path = f"{DESKTOP}/request/1_1/t{asked}"
    got = []
    bus.call(NAME, DESKTOP, "org.freedesktop.impl.portal.FileChooser", method,
             GLib.Variant("(osssa{sv})", (path, "org.example.Test", parent, title, options)), GLib.VariantType("(ua{sv})"),
             Gio.DBusCallFlags.NONE, 60000, None, lambda b, r: got.append(b.call_finish(r).unpack()))
    return (lambda: until(lambda: got, f"{method} wasn't answered")[0]), path


def folder(path):
    return GLib.Variant("ay", os.fsencode(path) + b"\0")


def same(got, want, what):
    if got != want:
        raise AssertionError(f"{what}: {got!r}, not {want!r}")
    print("ok:", what, flush=True)


try:
    until(lambda: bus.call_sync("org.freedesktop.DBus", "/", "org.freedesktop.DBus", "NameHasOwner", GLib.Variant("(s)", (NAME,)),
                                None, Gio.DBusCallFlags.NONE, -1, None).unpack()[0], "the chooser didn't start")

    answer, _ = ask("SaveFile", current_name=GLib.Variant("s", "new.txt"), current_folder=folder(docs))
    press("Save")
    same(answer(), (0, {"uris": [(docs / "new.txt").as_uri()]}), "a new file is saved under the name it was given")

    answer, _ = ask("SaveFile", current_name=GLib.Variant("s", "old.txt"), current_folder=folder(docs))
    press("Save")
    press("Replace")
    same(answer(), (0, {"uris": [(docs / "old.txt").as_uri()]}), "one that's there is replaced once that's been agreed")

    answer, _ = ask("OpenFile", current_folder=folder(docs))
    press("Cancel")
    same(answer(), (1, {}), "cancelling chooses nothing")

    # (compositor/test/nativetest.c has one that's there)
    answer, _ = ask("OpenFile", parent="wayland:gone", current_folder=folder(docs))
    press("Cancel")
    same(answer(), (1, {}), "it opens for a window that has gone, too")

    answer, path = ask("OpenFile", title="Taken back", current_folder=folder(docs))
    control("Cancel", BUTTON)
    bus.call_sync(NAME, path, "org.freedesktop.impl.portal.Request", "Close", None, None, Gio.DBusCallFlags.NONE, -1, None)
    same(answer(), (2, {}), "the program can take its question back")

    answer, _ = ask("OpenFile", directory=GLib.Variant("b", True), current_folder=folder(docs))
    press("Choose")
    same(answer(), (0, {"uris": [docs.as_uri()], "writable": True}), "the folder that's open is chosen")

    answer, _ = ask("SaveFiles", files=GLib.Variant("aay", [b"old.txt\0", b"b.txt\0"]), current_folder=folder(docs))
    press("Save")
    same(answer(), (0, {"uris": [(docs / "old 2.txt").as_uri(), (docs / "b.txt").as_uri()]}), "several files, none over another")

    # without a folder to start in, it's where this program's last one ended
    answer, _ = ask("SaveFile", current_name=GLib.Variant("s", "again.txt"))
    press("Save")
    same(answer(), (0, {"uris": [(docs / "again.txt").as_uri()]}), "the program's last folder is remembered")
    same(service.poll(), None, "and the chooser is still running")
finally:
    for program in service, portal:
        program.kill()
        program.wait()
