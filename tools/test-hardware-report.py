#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import contextlib
import io
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import patch

tool = "packaging/crimson-hardware-report"
report = runpy.run_path(tool)


class HardwareReport(unittest.TestCase):
    def test_gpu(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.assertEqual(list(report["graphics"](root)), [])
            device = root / "bus/pci/devices/0000:00:02.0"
            device.mkdir(parents=True)
            for field, value in (("class", "0x030000"), ("vendor", "0x8086"),
                                 ("device", "0x1234"), ("serial", "private")):
                (device / field).write_text(value)
            (device / "driver").symlink_to("../../drivers/i915")
            self.assertEqual(list(report["graphics"](root)), ["Intel 8086:1234 (i915)"])
            (device / "class").write_text("0x020000")
            self.assertEqual(list(report["graphics"](root)), [])

    def test_output_privacy(self):
        row = b"output\tDP-1\tprivate serial\t1\t3840x2160@60000\t1.500\t-2560\t0\t0\t0\tmodes\n"
        with patch("socket.socket") as factory:
            client = factory.return_value.__enter__.return_value
            client.recv.side_effect = [b"window\tprivate title\n" + row[:15], row[15:],
                                       row.replace(b"\t1\t", b"\t0\t"), b"outputs-end\n"]
            self.assertEqual(report["displays"]("test"), [
                "3840x2160@60000 mHz, scale 1.500, position (-2560, 0), transform 0"])
            client.sendall.assert_called_once_with(b"outputs\n")
            client.recv.side_effect = [row, b""]
            self.assertEqual(report["displays"]("test"), [])
            client.recv.side_effect = [row.replace(b"1.500", b"private"), b"outputs-end\n"]
            self.assertEqual(report["displays"]("test"), [])
            client.recv.side_effect = TimeoutError()
            self.assertEqual(report["displays"]("test"), [])

    def test_packages(self):
        with patch("subprocess.run") as query:
            query.return_value.stdout = "mesa 1:26.3-2\nother private\n"
            self.assertEqual(report["packages"](), {"mesa": "1:26.3-2"})
            query.side_effect = FileNotFoundError()
            self.assertEqual(report["packages"](), {})

    def test_no_automatic_pass(self):
        result = subprocess.check_output([tool], text=True, env={"USER": "private-user"})
        self.assertNotIn("private-user", result)
        self.assertEqual(result.count("| untested |"), 44)
        self.assertEqual(result.count("| Installer | untested |"), 2)
        self.assertEqual(result.count("| Crimson Online | untested |"), 2)
        self.assertIn("| Upgrade from 26.12.7, reboot and graphical login | untested |", result)
        self.assertNotIn("| pass |", result)

    def test_separate_install_and_upgrade(self):
        # A clean installation provides no evidence about preserving an old account.
        answers = [""] * 4 + [""] * 35 + ["p", "b separate machine"] + [""] * 7
        result = subprocess.check_output([tool, "--record"], input="\n".join(answers) + "\n",
                                         stderr=subprocess.PIPE, text=True)
        self.assertIn("| Fresh install on a physical disk and first graphical login | pass |", result)
        self.assertIn("| Upgrade from 26.12.7, reboot and graphical login | blocked | separate machine |", result)
        self.assertIn("| Files and settings preserved after upgrade | untested |", result)
        self.assertEqual(result.count("| pass |"), 1)

    def test_record(self):
        with contextlib.redirect_stderr(io.StringIO()), patch("builtins.input",
                side_effect=["invalid", "f", "b no | panel", "p", ""]):
            ask = report["observation"]
            self.assertEqual(ask("test", True), ("blocked", r"no \| panel"))
            self.assertEqual(ask("test", True), ("pass", ""))
            self.assertEqual(ask("test", True), ("untested", ""))
        run = subprocess.run([tool, "--record"], input="", capture_output=True, text=True)
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("Incomplete report", run.stderr)


if __name__ == "__main__":
    unittest.main()
