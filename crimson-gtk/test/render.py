# SPDX-License-Identifier: GPL-3.0-or-later
"""Render one GTK sample, or its dark and light versions in fresh profiles."""
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile


def check_picture(path):
    with path.open("rb") as image:
        header = image.read(24)
        if len(header) != 24 or header[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR":
            raise ValueError(f"{path} has no PNG header")
        width, height = struct.unpack(">II", header[16:])
        image.seek(-12, os.SEEK_END)
        if not width or not height or image.read() != b"\x00\x00\x00\x00IEND\xaeB\x60\x82":
            raise ValueError(f"{path} is empty or incomplete")


def render(output, command):
    path = Path(output).absolute()
    path.unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(dir=os.environ["HOME"]) as folder:
        env = os.environ.copy()
        env.update(HOME=folder, XDG_CONFIG_HOME=folder + "/.config",
                   XDG_DATA_HOME=folder + "/.local/share", XDG_STATE_HOME=folder + "/.local/state",
                   XDG_CACHE_HOME=folder + "/.cache")
        # Leave stdout intact for Theater Mode's navigation assertions.
        result = subprocess.run([*command, "--screenshot", str(path)], env=env,
                                stderr=subprocess.PIPE, timeout=60)
        try:
            result.check_returncode()
            if re.search(rb"(?:Gtk|Gdk|GLib|GLib-GObject)-(?:CRITICAL|ERROR)\b", result.stderr):
                raise ValueError(f"{command[0]} reported a GTK or GLib error")
            check_picture(path)
        except (ValueError, OSError, subprocess.CalledProcessError):
            sys.stderr.buffer.write(result.stderr)
            raise


if __name__ == "__main__":
    args = sys.argv[1:]
    pair = args[:1] == ["--pair"]
    if len(args) < (4 if pair else 2):
        sys.exit("Expected [--pair DARK.png] OUT.png PROGRAM [ARGS...]")
    try:
        if pair:
            render(args[1], args[3:])
            render(args[2], [*args[3:], "--light"])
        else:
            render(args[0], args[1:])
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
