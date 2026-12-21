# SPDX-License-Identifier: GPL-3.0-or-later
"""Voice installation and speech preparation without audio hardware, weights or network."""
import hashlib
import io
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import voice


class Voice(unittest.TestCase):
    def test_default_voice(self):
        self.assertEqual(voice.SPEAKERS[voice.DEFAULT_VOICE], "am_echo")
        self.assertEqual(voice.SPEAKERS["Michael"], "am_michael")
        self.assertEqual(voice.SPEAKERS["Heart"], "af_heart")

    def test_finds_alternate_python(self):
        with patch.object(voice, "compatible", side_effect=lambda path, modules: path == "python3.12"):
            self.assertEqual(voice.installer_python(), "python3.12")

    @patch.object(voice.os, "geteuid", return_value=1000)
    def test_no_supported_python_leaves_files_alone(self, uid):
        with tempfile.TemporaryDirectory() as root, patch.object(voice, "ROOT", Path(root)), \
                patch.object(voice, "compatible", return_value=False), patch.object(voice, "fetch") as fetch:
            with self.assertRaisesRegex(SystemExit, "Python 3.11–3.13"):
                voice.install()
            fetch.assert_not_called()
            self.assertEqual(list(Path(root).iterdir()), [])

    @patch.object(voice.os, "geteuid", return_value=1000)
    def test_retry_after_incompatible_environment(self, uid):
        with tempfile.TemporaryDirectory() as root, patch.object(voice, "ROOT", Path(root)), \
                patch.object(voice, "compatible", side_effect=lambda path, modules: path == "python3.12"), \
                patch.object(voice, "fetch"), patch.object(voice.subprocess, "run") as run:
            env = Path(root) / "env"
            env.mkdir()
            config = env / "pyvenv.cfg"
            config.write_text("version = 3.14.0")

            def setup(command, **kwargs):
                if "venv" in command:
                    self.assertEqual(command[0], "python3.12")
                    env.mkdir()
                    config.write_text("version = 3.12.0")
                else:
                    self.assertEqual(command[0], env / "bin/python")
                if "--synthesise" in command and fail:
                    raise subprocess.CalledProcessError(1, command)

            run.side_effect = setup
            fail = True
            with self.assertRaisesRegex(SystemExit, "voice test failed"):
                voice.install()
            self.assertEqual(config.read_text(), "version = 3.14.0")
            self.assertFalse((Path(root) / "kokoro-ready").exists())
            fail = False
            voice.install()
            self.assertEqual(config.read_text(), "version = 3.12.0")
            self.assertTrue((Path(root) / "kokoro-ready").exists())

    def test_every_package_is_pinned(self):
        path = voice.requirements()
        entries = path.read_text().replace("\\\n", " ").splitlines()
        packages = [line for line in entries if line and not line.lstrip().startswith("#")]
        self.assertTrue(any(line.startswith("kokoro-onnx==0.6.1 ") for line in packages))
        for line in packages:
            self.assertRegex(line, r"^[a-z0-9-]+==\S+ .*--hash=sha256:[0-9a-f]{64}")

    def test_verified_file_is_reused_offline(self):
        data = b"test voice"
        with tempfile.TemporaryDirectory() as root, patch.object(voice, "ROOT", Path(root)), \
                patch.object(voice, "urlopen", return_value=io.BytesIO(data)) as download:
            for _ in range(2):
                voice.fetch("voice", len(data), hashlib.sha256(data).hexdigest())
            download.assert_called_once()
            self.assertEqual((Path(root) / "voice").read_bytes(), data)

    def test_bad_download_never_replaces_voice(self):
        with tempfile.TemporaryDirectory() as root, patch.object(voice, "ROOT", Path(root)):
            target = Path(root) / "voice"
            target.write_bytes(b"old")
            for data in (b"bad", b"x", b"oversized"):
                with patch.object(voice, "urlopen", return_value=io.BytesIO(data)), self.assertRaises(ValueError):
                    voice.fetch("voice", 3, hashlib.sha256(b"new").hexdigest())
                self.assertEqual(target.read_bytes(), b"old")
                self.assertEqual(list(Path(root).iterdir()), [target])


if __name__ == "__main__":
    unittest.main()
