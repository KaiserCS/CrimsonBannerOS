# SPDX-License-Identifier: GPL-3.0-or-later
"""The print prompt, asked over D-Bus as xdg-desktop-portal asks it, and answered through its accessible controls. CUPS's
tools are stand-ins that keep what they were told. On a session bus and a display of its own:
    print.py crimson-print"""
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

NAME = "org.freedesktop.impl.portal.desktop.crimson_print"
CHOOSER = "org.freedesktop.impl.portal.desktop.crimson"
DESKTOP = "/org/freedesktop/portal/desktop"

# (at-spi2-core renamed it)
BUTTON = getattr(Atspi.Role, "PUSH_BUTTON", None) or Atspi.Role.BUTTON

home = Path(tempfile.mkdtemp(prefix="print-"))
tools = home / "bin"
tools.mkdir()
said = home / "said"


def tool(name, body):
    (tools / name).write_text("#!/bin/sh\n" + body)
    (tools / name).chmod(0o755)


tool("lpstat", """case "$*" in
  "-l -p") printf 'printer Hall is idle.  enabled since now\\n\\tDescription: Office printer\\n\\tLocation: The hall\\n';;
  -e) echo Hall;;
  -d) echo "system default destination: Hall";;
esac
""")
tool("lpoptions", "echo 'PageSize/Media Size: *A4 Letter'\necho 'Duplex/2-Sided Printing: None *DuplexNoTumble DuplexTumble'\n")
tool("lp", f"""[ -e "{home}/broken" ] && {{ echo "lp: The printer is on strike." >&2; exit 1; }}
for last; do :; done
{{ echo "$*" | sed "s| [^ ]*$||"; cat "$last"; }} > "{said}.part"
mv "{said}.part" "{said}"
""")
env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"), XDG_DATA_HOME=str(home / ".local/share"),
           TMPDIR=str(home), PATH=f"{tools}:{os.environ['PATH']}", G_DEBUG="fatal-criticals")

# The portal waits for its backends as it starts, so one that asks it for anything by then would wait for ever
# (file-chooser.py has the same). This one has the portal's name and never answers.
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

# a file chooser that says yes to the name it's given
saved = home / "kept.pdf"


def choose(_bus, _sender, _path, _interface, _method, args, invocation):
    choose.name = args.unpack()[4]["current_name"]
    invocation.return_value(GLib.Variant("(ua{sv})", (0, {"uris": GLib.Variant("as", [saved.as_uri()])})))


info = Gio.DBusNodeInfo.new_for_xml("""<node><interface name='org.freedesktop.impl.portal.FileChooser'><method name='SaveFile'>
<arg type='o' direction='in'/><arg type='s' direction='in'/><arg type='s' direction='in'/><arg type='s' direction='in'/>
<arg type='a{sv}' direction='in'/><arg type='u' direction='out'/><arg type='a{sv}' direction='out'/></method></interface></node>""")
bus.register_object(DESKTOP, info.interfaces[0], choose, None, None)
bus.call_sync("org.freedesktop.DBus", "/", "org.freedesktop.DBus", "RequestName", GLib.Variant("(su)", (CHOOSER, 0)), None, 0, -1, None)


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


def control(name, *roles):
    def look():
        desktop = Atspi.get_desktop(0)
        for app in [desktop.get_child_at_index(i) for i in range(desktop.get_child_count())]:
            if app and app.get_process_id() == service.pid:
                for node in nodes(app):
                    states = node.get_state_set()
                    if (node.get_name() == name and node.get_role() in roles
                            and states.contains(Atspi.StateType.SHOWING) and states.contains(Atspi.StateType.SENSITIVE)):
                        return node
    return until(look, f"no {name!r} to use")


def press(name):
    control(name, BUTTON).do_action(0)


def ask(method, *args, parent="", title="", fd=None, app="org.example.Test"):
    """Asks, and gives a function that waits for the answer, and the question's own path."""
    global asked
    asked += 1
    path = f"{DESKTOP}/request/1_1/t{asked}"
    got = []
    fds = None
    if fd is None:
        body = GLib.Variant("(osssa{sv}a{sv}a{sv})", (path, app, parent, title, *args))
    else:
        fds = Gio.UnixFDList.new()
        body = GLib.Variant("(osssha{sv})", (path, app, parent, title, fds.append(fd), *args))
    bus.call_with_unix_fd_list(NAME, DESKTOP, "org.freedesktop.impl.portal.Print", method, body, GLib.VariantType("(ua{sv})"),
                               Gio.DBusCallFlags.NONE, 60000, fds, None,
                               lambda b, r: got.append(b.call_with_unix_fd_list_finish(r)[0].unpack()))
    return (lambda: until(lambda: got, f"{method} wasn't answered")[0]), path


def pages(text):
    file = home / "made.pdf"
    file.write_text(text)
    return os.open(file, os.O_RDONLY)


def told():
    line, _, body = until(lambda: said.exists() and said.read_text(), "nothing was printed").partition("\n")
    said.unlink()
    return line, body


def same(got, want, what):
    if got != want:
        raise AssertionError(f"{what}: {got!r}, not {want!r}")
    print("ok:", what, flush=True)


def text(value):
    return GLib.Variant("s", value)


try:
    until(lambda: bus.call_sync("org.freedesktop.DBus", "/", "org.freedesktop.DBus", "NameHasOwner", GLib.Variant("(s)", (NAME,)),
                                None, Gio.DBusCallFlags.NONE, -1, None).unpack()[0], "the print prompt didn't start")

    answer, _ = ask("PreparePrint", {"n-copies": text("3"), "print-pages": text("ranges"), "page-ranges": text("0-1,4"),
                                     "output-uri": text("file:///tmp/x")},
                    {"Name": text("na_letter"), "MarginTop": GLib.Variant("d", 12.0)}, {}, title="Leaflet")
    press("Print")
    response, results = answer()
    settings, setup = results["settings"], results["page-setup"]
    same((response, settings["printer"], settings["paper-format"], settings["duplex"], settings["print-pages"], settings["page-ranges"]),
         (0, "Hall", "na_letter", "horizontal", "ranges", "0-1,4"), "a program is told what was chosen, starting from what it asked for")
    same((settings["n-copies"], settings["number-up"], "output-uri" in settings), ("1", "1", False), "but not to do the printer's part as well")
    same((setup["Name"], round(setup["Width"], 1), setup["MarginTop"], setup["Orientation"]), ("na_letter", 215.9, 12.0, "portrait"),
         "its paper has the margins it asked for")
    answer, _ = ask("Print", {"token": GLib.Variant("u", results["token"])}, title="Leaflet", fd=pages("%PDF three pages"))
    same(answer(), (0, {}), "its pages are taken without asking again")
    same(told(), ("-d Hall -n 3 -t Leaflet -o collate=true -o PageSize=Letter -o Duplex=DuplexNoTumble", "%PDF three pages"),
         "and printed as was chosen")

    answer, _ = ask("Print", {"token": GLib.Variant("u", results["token"])}, title="Again", fd=pages("%PDF"))
    press("Cancel")
    same(answer(), (1, {}), "a token is good for once: after that it asks")

    answer, _ = ask("PreparePrint", {}, {}, {"accept_label": text("_Go on")})
    press("Go on")
    token = answer()[1]["token"]
    answer, _ = ask("Print", {"token": GLib.Variant("u", token)}, fd=pages("%PDF"), app="org.example.Other")
    press("Cancel")
    same(answer(), (1, {}), "and only for the program that was given it")

    answer, _ = ask("Print", {}, title="Whole", fd=pages("%PDF whole"))
    entry = control("Pages", Atspi.Role.TEXT, Atspi.Role.ENTRY)
    entry.get_editable_text_iface().set_text_contents("4, 1-2")
    press("Print")
    same(answer(), (0, {}), "a file handed over without asking first is asked about")
    same(told(), ("-d Hall -n 1 -t Whole -o PageSize=Letter -o Duplex=DuplexNoTumble -o page-ranges=1-2,4", "%PDF whole"),
         "and the printer picks its pages, on the paper used last")

    (home / "broken").touch()
    answer, _ = ask("Print", {}, title="Whole", fd=pages("%PDF"))
    press("Print")
    press("OK")
    press("Cancel")
    same(answer(), (1, {}), "when it can't be printed it says so, and can be tried again or left")
    (home / "broken").unlink()

    answer, path = ask("PreparePrint", {}, {}, {}, title="Taken back")
    control("Cancel", BUTTON)
    bus.call_sync(NAME, path, "org.freedesktop.impl.portal.Request", "Close", None, None, Gio.DBusCallFlags.NONE, -1, None)
    same(answer(), (2, {}), "the program can take its question back")

    # (compositor/test/nativetest.c has one that's there)
    answer, _ = ask("PreparePrint", {}, {}, {}, parent="wayland:gone")
    press("Cancel")
    same(answer(), (1, {}), "it opens for a window that has gone, too")

    # the last printer used was the PDF: it's what the next one starts with
    (home / ".config/redstaros/print.ini").write_text("[Print]\nPrinter=(PDF)\n")
    service.terminate()
    service.wait()
    service = subprocess.Popen([Path(sys.argv[1]).resolve()], env=env)
    until(lambda: bus.call_sync("org.freedesktop.DBus", "/", "org.freedesktop.DBus", "NameHasOwner", GLib.Variant("(s)", (NAME,)),
                                None, Gio.DBusCallFlags.NONE, -1, None).unpack()[0], "it didn't start again")
    answer, _ = ask("PreparePrint", {}, {}, {}, title="Song sheet")
    press("Choose a place…")
    token = answer()[1]["token"]
    same(choose.name, "Song sheet.pdf", "a PDF's place is asked for with the desktop's own chooser")
    answer, _ = ask("Print", {"token": GLib.Variant("u", token)}, fd=pages("%PDF songs"))
    same((answer(), saved.read_text()), ((0, {}), "%PDF songs"), "and the pages are kept there")
    same([p.name for p in home.glob("crimson-print-*")], [], "nothing printed is left lying about")
    same(service.poll(), None, "and it's still running")
finally:
    for program in service, portal:
        program.kill()
        program.wait()
