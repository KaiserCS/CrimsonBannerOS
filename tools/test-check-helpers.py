#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Regression tests for the local and CI test runners. No display required."""
import os
from pathlib import Path
import runpy
import socket
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
wait_window = runpy.run_path(ROOT / "shell/test/wait-window.py")["wait_window"]
render = runpy.run_path(ROOT / "crimson-gtk/test/render.py")["render"]


class Helpers(unittest.TestCase):
    def test_lint_index(self):
        with tempfile.TemporaryDirectory() as folder:
            group = Path(folder)
            (group / "types.vala").write_text(
                "namespace Example {\npublic class Desk {\n    public void show () {}\n}\n}\n")
            other = group / "functions.vala"
            for namespace, expected in (("Other", 0), ("Example", 1)):
                other.write_text("namespace %s {\npublic void desk_show () {}\n}\n" % namespace)
                result = subprocess.run([sys.executable, ROOT / "tools/lint-vala.py", group],
                                        capture_output=True, text=True)
                self.assertEqual(result.returncode, expected, result.stderr)
                self.assertIn("2 files", result.stderr)
                if expected:
                    self.assertIn("both example_desk_show in C", result.stdout)

    def test_mapped_window(self):
        pid = os.getpid()
        client, server = socket.socketpair()
        with client, server:
            server.sendall(b"token\tcrimson-taskbar\t7\n")
            wait_window(client, pid, True)
            self.assertEqual(server.recv(100), b"hello\n")
            server.sendall(f"window\t8\t-\t{pid}\tapp\tTitle\n".encode())
            wait_window(client, pid, False)

    def test_unrelated_window_and_disconnect(self):
        client, server = socket.socketpair()
        with client, server:
            server.sendall(b"window\t8\t-\t0\tother\tTitle\n")
            with self.assertRaises(TimeoutError):
                wait_window(client, os.getpid(), False, timeout=.05)
            server.shutdown(socket.SHUT_WR)
            with self.assertRaises(ConnectionError):
                wait_window(client, os.getpid(), True)

    def test_render_failures(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder, "sample with spaces.png")
            path.write_bytes((ROOT / "assets/avatar.png").read_bytes())
            with self.assertRaises(FileNotFoundError):
                render(path, ["true"])  # a stale picture cannot turn failure into success
            with self.assertRaises(ValueError):
                render(path, ["sh", "-c", 'echo broken > "$2"', "sample"])
            with self.assertRaises(subprocess.CalledProcessError):
                render(path, ["sh", "-c", 'cp "$0" "$2"; exit 7', ROOT / "assets/avatar.png"])


if __name__ == "__main__":
    unittest.main()
