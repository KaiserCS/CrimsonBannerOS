# SPDX-License-Identifier: GPL-3.0-or-later
"""Voice installation and speech preparation without audio hardware, weights or network."""
import hashlib
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import voice


class Voice(unittest.TestCase):
    def test_readable_text(self):
        text = "## **Today**\n- Visit [Models](https://example.org/test).\n- Click `Ask`."
        self.assertEqual(voice.spoken_text(text), "Today\nVisit Models.\nClick Ask.")
        self.assertEqual(voice.spoken_text("It was -5 degrees."), "It was -5 degrees.")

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
