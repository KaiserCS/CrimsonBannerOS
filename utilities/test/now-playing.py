# SPDX-License-Identifier: GPL-3.0-or-later
"""The sidebar's "now playing" keeps room for the title beside a wide picture (a video's still), not only a square
album cover. A stand-in player on the session bus; run inside the disposable Wayland desktop (in-compositor.sh).
    now-playing.py crimson-panels [PICTURE to save]"""
import os
from pathlib import Path
import subprocess
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Atspi, GdkPixbuf, Gio, GLib

if os.environ.get("WLR_BACKENDS") != "headless":
    sys.exit("Requires an isolated headless redstar-comp")
TITLE = "How the harbour workers built a library of their own"
still = Path(os.environ["XDG_RUNTIME_DIR"]) / "still.png"
picture = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, False, 8, 1280, 720)
picture.fill(0x2060A0FF)
picture.savev(str(still), "png", [], [])

INTERFACES = Gio.DBusNodeInfo.new_for_xml("""<node>
  <interface name="org.mpris.MediaPlayer2"><property name="Identity" type="s" access="read"/></interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <property name="PlaybackStatus" type="s" access="read"/><property name="Metadata" type="a{sv}" access="read"/>
  </interface></node>""").interfaces
VALUES = {
    "Identity": GLib.Variant("s", "Crimson Online"),
    "PlaybackStatus": GLib.Variant("s", "Paused"),
    "Metadata": GLib.Variant("a{sv}", {"xesam:title": GLib.Variant("s", TITLE),
                                       "xesam:artist": GLib.Variant("as", ["Harbour Films"]),
                                       "mpris:artUrl": GLib.Variant("s", still.as_uri())}),
}
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
for interface in INTERFACES:
    bus.register_object("/org/mpris/MediaPlayer2", interface, None, lambda c, s, p, i, name: VALUES[name], None)
Gio.bus_own_name_on_connection(bus, "org.mpris.MediaPlayer2.test", Gio.BusNameOwnerFlags.NONE, None, None)
Atspi.init()


def descendants(node):
    node.clear_cache()
    yield node
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child:
            yield from descendants(child)


def title_width():
    for node in descendants(Atspi.get_desktop(0)):
        if node.get_name() == TITLE and node.get_role() == Atspi.Role.LABEL:
            return node.get_component_iface().get_extents(Atspi.CoordType.WINDOW).width
    return 0


def answer_for(seconds):
    """Lets the stand-in player answer the panel."""
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        GLib.MainContext.default().iteration(False)
        time.sleep(.01)


panel = subprocess.Popen([str(Path(sys.argv[1]).resolve()), "sidebar", "--height", "700"])
try:
    width = 0
    deadline = time.monotonic() + 10
    while not width and time.monotonic() < deadline:
        answer_for(.3)
        width = title_width()
    if len(sys.argv) > 2:
        answer_for(1)
        subprocess.run(["grim", sys.argv[2]], check=True)
    assert width >= 120, f"the title has {width} pixels beside a wide picture"
    print("The title has", width, "pixels")
finally:
    panel.terminate()
    panel.wait(timeout=5)
