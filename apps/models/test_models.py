# SPDX-License-Identifier: GPL-3.0-or-later
import hashlib
import io
import json
from pathlib import Path
import struct
import tempfile
import threading
import unittest
from unittest.mock import patch

import engine


DATA = struct.pack("<4sIQQ", b"GGUF", 3, 10, 5) + bytes(100)
ENTRY = dict(name="test.gguf", url="https://invalid.example/test", size=len(DATA),
             sha256=hashlib.sha256(DATA).hexdigest())


def reply(data, start=None):
    response = io.BytesIO(data)
    response.status = 200 if start is None else 206
    response.headers = {"Content-Range": f"bytes {start}-{len(DATA)-1}/{len(DATA)}"}
    return response


class Models(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.stop = threading.Event()
        self.part = self.root / "test.part"
        self.target = self.root / "test.gguf"

    def get(self, response, entry=ENTRY, progress=lambda *_: None):
        with patch.object(engine, "fetch", return_value=response) as fetch:
            offset = self.part.stat().st_size if self.part.exists() else 0
            result = engine.download(self.root, entry, self.stop, progress)
            if offset < entry["size"]:
                fetch.assert_called_once_with(entry["url"], offset)
            return result

    def test_catalogue(self):
        self.assertEqual(len({e["name"] for e in engine.CATALOG}), len(engine.CATALOG))
        for e in engine.CATALOG:
            self.assertRegex(e["name"], r"^[\w.-]+\.gguf$")
            publisher = e.get("publisher", "Qwen")
            self.assertIn(publisher, ("Qwen", "google", "ggml-org", "unsloth", "mradermacher", "huihui-ai"))
            self.assertRegex(e["sha256"], "^[a-f0-9]{64}$")
            self.assertRegex(e["url"], rf"^https://huggingface\.co/{publisher}/[^/]+/resolve/[a-f0-9]{{40}}/")
            self.assertTrue(e["url"].endswith("/" + e["name"]))
            self.assertGreater(e["size"], 24)
            self.assertEqual("abliterated" in e["name"], "abliterated_by" in e)
            self.assertEqual("abliterated_by" in e, e["title"].endswith(" abliterated"))

    def test_retired_models_keep_their_provenance(self):
        old = [e for e in engine.CATALOG if e.get("retired")]
        self.assertEqual([e["name"] for e in old],
                         ["Qwen3-0.6B-Q8_0.gguf", "Qwen3-1.7B-Q8_0.gguf", "Qwen3-4B-Q4_K_M.gguf"])
        self.assertTrue(any(not e.get("retired") for e in engine.CATALOG))

    def test_resume(self):
        with self.assertRaises(ValueError):
            self.get(reply(DATA[:40]))
        self.assertFalse(self.target.exists())
        self.assertEqual(self.part.stat().st_size, 40)
        self.assertEqual(self.get(reply(DATA[40:], 40)).read_bytes(), DATA)
        self.assertFalse(self.part.exists())

    def test_range(self):
        self.part.write_bytes(DATA[:40])
        with self.assertRaises(ValueError):
            self.get(reply(DATA[20:], 20))
        self.assertEqual(self.part.read_bytes(), DATA[:40])
        self.assertEqual(self.get(reply(DATA)).read_bytes(), DATA)

    def test_corruption(self):
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            self.get(reply(DATA[:-1] + b"x"))
        self.assertFalse(self.target.exists())
        self.assertFalse(self.part.exists())

    def test_pause_before_commit(self):
        with self.assertRaises(engine.Cancelled):
            self.get(reply(DATA), progress=lambda *_: self.stop.set())
        self.assertFalse(self.target.exists())
        self.stop.clear()
        self.assertEqual(self.get(None).read_bytes(), DATA)

    def test_import(self):
        src = self.root / "source.gguf"
        src.write_bytes(b"invalid")
        with self.assertRaises(ValueError):
            engine.import_file(self.root, src, self.stop, lambda *_: None)
        src.write_bytes(DATA)
        result = engine.import_file(self.root, src, self.stop, lambda *_: None)
        self.assertEqual(result.read_bytes(), DATA)
        with self.assertRaises(FileExistsError):
            engine.import_file(self.root, src, self.stop, lambda *_: None)
        result.unlink()
        self.assertEqual(src.read_bytes(), DATA)

    def test_space(self):
        with patch("engine.shutil.disk_usage") as usage:
            usage.return_value.free = 0
            with self.assertRaisesRegex(ValueError, "Free space"):
                self.get(None)

    def test_missing_runtime(self):
        with patch("engine.shutil.which", return_value=None):
            with self.assertRaisesRegex(ValueError, "llama-server"):
                engine.answer(self.target, "hello", self.stop, print, print)

    def test_local_request(self):
        self.local_request("none")

    def test_sandboxed_request(self):
        args = self.local_request("bubblewrap")
        self.assertEqual(args[:2], ["/usr/bin/llama-server", "--unshare-all"])
        self.assertIn("--clearenv", args)
        self.assertEqual(args[args.index("-m") + 1], engine.SANDBOX_MODEL)
        self.assertEqual(args[args.index(str(self.target.absolute())) + 1], engine.SANDBOX_MODEL)
        self.assertNotIn(str(Path.home()), [a for a in args if a != str(self.target.absolute())])

    def test_graphics_card(self):
        # with a card llama-server decides what goes on it; without one, nothing does
        for found, args in ((False, self.local_request("bubblewrap")), (True, self.local_request("bubblewrap", True))):
            self.assertEqual("-ngl" in args, not found)
            self.assertEqual("/dev/dri/renderD128" in args, found)

    def test_large_model_is_kept_once(self):
        for total, kept_once in ((len(DATA) * 2, False), (len(DATA) * 2 - 1, True)):
            with patch("engine.memory", return_value=total):
                self.assertEqual("--no-repack" in self.local_request("bubblewrap"), kept_once)

    def test_killed_while_loading(self):
        # out of memory: the connection is reset, and then the program is gone
        self.target.write_bytes(DATA)
        with patch("engine.shutil.which", return_value="/usr/bin/llama-server"), \
                patch("engine.isolation", return_value="none"), patch("engine.has_graphics", return_value=False), \
                patch("engine.subprocess.Popen") as launch, patch("engine.LocalConnection") as conn:
            launch.return_value.__enter__.return_value.poll.side_effect = [None, -9, -9]
            conn.return_value.getresponse.side_effect = ConnectionResetError
            with self.assertRaisesRegex(engine.LoadFailed, "Check memory"):
                engine.answer(self.target, "hello", self.stop, print, print)

    def test_graphics_failure_falls_back(self):
        self.target.write_bytes(DATA)
        tried = []

        def once(*args):
            tried.append(args[-1])
            if args[-1]:
                raise engine.LoadFailed("no room")
            return False
        with patch("engine.shutil.which", return_value="/usr/bin/llama-server"), \
                patch("engine.has_graphics", return_value=True), patch("engine._answer", side_effect=once):
            engine.answer(self.target, "hello", self.stop, print, print)
        self.assertEqual(tried, [True, False])

    def test_finding_a_graphics_card(self):
        listed = b"Available devices:\n  Vulkan0: AMD Radeon RX 7600 (RADV NAVI33) (8192 MiB, 7900 MiB free)\n"
        with patch("engine.graphics_nodes", return_value=["/dev/null"]), patch("engine.isolation", return_value="none"), \
                patch("engine.subprocess.run") as run, patch.dict("os.environ"):
            for code, out, found in ((0, listed, True), (0, b"Available devices:\n  (none)\n", False), (1, listed, False)):
                run.return_value.returncode, run.return_value.stdout = code, out
                self.assertEqual(engine.has_graphics("/usr/bin/llama-server", {}), found)
            run.return_value.returncode, run.return_value.stdout = 0, listed
            engine.os.environ["CRIMSON_MODELS_GRAPHICS"] = "off"
            self.assertFalse(engine.has_graphics("/usr/bin/llama-server", {}))
        with patch("engine.graphics_nodes", return_value=[]):
            self.assertFalse(engine.has_graphics("/usr/bin/llama-server", {}))

    def local_request(self, isolation, graphics=False):
        self.target.write_bytes(DATA)
        with patch("engine.shutil.which", return_value="/usr/bin/llama-server"), \
                patch("engine.isolation", return_value=isolation), \
                patch("engine.has_graphics", return_value=graphics), \
                patch("engine._graphics_binds", return_value=["--dev-bind-try", *["/dev/dri/renderD128"] * 2]), \
                patch("engine.subprocess.Popen") as launch, patch("engine.LocalConnection") as conn:
            process = launch.return_value.__enter__.return_value
            process.poll.return_value = None
            client = conn.return_value
            client.getresponse.return_value.status = 200
            stream = client.getresponse.return_value.__enter__.return_value
            stream.status = 200
            stream.__iter__.return_value = [
                b'data: {"choices":[{"delta":{"content":"Hello"}}]}', b'data: [DONE]']
            text = []
            cut = engine.answer(self.target, "private prompt", self.stop, text.append, lambda _: None)
            self.assertFalse(cut)
            args = launch.call_args.args[0]
            self.assertIn("--offline", args)
            self.assertNotIn("private prompt", args)
            self.assertTrue(args[args.index("--host") + 1].endswith(".sock"))
            self.assertEqual(json.loads(client.request.call_args.args[2])["messages"][0]["content"], "private prompt")
            self.assertEqual(text, ["Hello"])
            process.kill.assert_called_once()
            return args


if __name__ == "__main__":
    unittest.main()
