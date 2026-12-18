#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in for redstar-comp's socket, for pictures of the shell where redstar-comp can't run.

test/in-session.sh drives the real desktop inside redstar-comp, which needs wlroots 0.20. This plays redstar-comp's
side of the line protocol (session/comp.vala) instead: it announces a fixed set of windows and desktops, answers
"thumb" with pictures read from PNG files, and passes on whatever lines are written to a control FIFO, such as
"key\ttask-view". The shell runs as an ordinary X11 or Wayland client, so it can be photographed under Xvfb.

    fake-comp.py SOCKET FIFO WINDOWS.json

WINDOWS.json: {"desktops": 3, "current": 0, "active": 1, "windows": [{"id": 1, "app": "writer", "title": "…",
"picture": "path.png", "desktop": 0, "flags": ""}, …]}. A relative picture path is read from the JSON's folder.
Pictures need Pillow; without it every window shows its icon.
"""
import json
import os
import socket
import struct
import sys
import tempfile
import threading

try:
    from PIL import Image
except ImportError:  # pictures are optional
    Image = None


def thumb_file(path, width, height):
    """A picture in redstar-comp's format: "RSTHUMB1", width, height, premultiplied BGRA (opaque, so plain BGRA)."""
    if Image is None or not os.path.exists(path):
        return None
    im = Image.open(path).convert("RGBA")
    im.thumbnail((width, height))
    w, h = im.size
    r, g, b, a = im.split()
    data = Image.merge("RGBA", (b, g, r, a)).tobytes()
    fd, out = tempfile.mkstemp(prefix="fake-thumb-")
    with os.fdopen(fd, "wb") as f:
        f.write(b"RSTHUMB1" + struct.pack("<II", w, h) + data)
    return out, w, h


def main():
    sock_path, fifo_path, spec_path = sys.argv[1:4]
    with open(spec_path) as f:
        spec = json.load(f)
    base = os.path.dirname(os.path.abspath(spec_path))
    wins = {w["id"]: w for w in spec["windows"]}
    if os.path.exists(sock_path):
        os.unlink(sock_path)
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(sock_path)
    srv.listen(1)
    conn, _ = srv.accept()
    lock = threading.Lock()

    def send(line):
        with lock:
            conn.sendall((line + "\n").encode())

    def control():
        # lines written to the FIFO go to the shell as they are
        # opened for writing too, so it never reads an end between the harness's writes
        fd = os.open(fifo_path, os.O_RDWR)
        pending = b""
        while True:
            chunk = os.read(fd, 4096)
            pending += chunk
            while b"\n" in pending:
                line, pending = pending.split(b"\n", 1)
                if line:
                    send(line.decode())

    def announce():
        send("desktops\t%d\t%d" % (spec.get("desktops", 1), spec.get("current", 0)))
        for w in spec["windows"]:
            send("window\t%d\t%s\t%d\t%s\t%s" % (w["id"], w.get("flags", "") or "-", 1000 + w["id"], w["app"], w["title"]))
            send("on-desktop\t%d\t%d" % (w["id"], w.get("desktop", 0)))
        # most recently used first, as redstar-comp's stack
        send("stack\t" + "\t".join(str(w["id"]) for w in spec["windows"]))
        send("active\t%d" % spec.get("active", spec["windows"][0]["id"] if spec["windows"] else 0))

    reader = conn.makefile("r", encoding="utf-8", newline="\n")
    threading.Thread(target=control, daemon=True).start()
    for line in reader:
        print(line.rstrip(), flush=True)  # what the shell asked, for comp.log
        f = line.rstrip("\n").split("\t")
        if f[0] == "hello":
            announce()
        elif f[0] == "thumb" and len(f) >= 4:
            wid = int(f[1])
            if len(f) > 4:  # the shell has a picture already: nothing has drawn since
                send("thumb\t%d\t=" % wid)
                continue
            w = wins.get(wid)
            got = thumb_file(os.path.join(base, w["picture"]), int(f[2]), int(f[3])) if w and w.get("picture") else None
            if got is None:
                send("thumb\t%d\t-" % wid)
            else:
                path, tw, th = got
                send("thumb\t%d\t%d\t%d\t%s\t1" % (wid, tw, th, path))
        elif f[0] == "activate" and len(f) >= 2:
            send("active\t" + f[1])
        elif f[0] == "close" and len(f) >= 2:
            wins.pop(int(f[1]), None)
            send("gone\t" + f[1])
        elif f[0] == "desktop" and len(f) >= 2:
            send("desktops\t%d\t%s" % (spec.get("desktops", 1), f[1]))
        elif f[0] == "desktops" and len(f) >= 2:
            spec["desktops"] = int(f[1])
            send("desktops\t%s\t-1" % f[1])
        elif f[0] == "to-desktop" and len(f) >= 3:
            send("on-desktop\t%s\t%s" % (f[2], f[1]))


if __name__ == "__main__":
    main()
