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
            self.assertIn(publisher, ("Qwen", "ggml-org", "unsloth", "mradermacher", "huihui-ai"))
            for f in e.get("parts", [e]):
                self.assertRegex(f["name"], r"^[\w.-]+\.gguf$")
                self.assertRegex(f["sha256"], "^[a-f0-9]{64}$")
                self.assertRegex(f["url"], rf"^https://huggingface\.co/{publisher}/[^/]+/resolve/[a-f0-9]{{40}}/")
                self.assertTrue(f["url"].endswith("/" + f["name"]))
                self.assertGreater(f["size"], 24)
            self.assertEqual("abliterated" in e["name"], "abliterated_by" in e)
            self.assertEqual("abliterated_by" in e, e["title"].endswith(" abliterated"))
            if "parts" in e:
                # llama.cpp finds the rest of a model by these names
                count = len(e["parts"])
                stem = e["parts"][0]["name"].rsplit("-", 3)[0]
                self.assertEqual([p["name"] for p in e["parts"]],
                                 [f"{stem}-{i:05}-of-{count:05}.gguf" for i in range(1, count + 1)])
                self.assertEqual(e["size"], sum(p["size"] for p in e["parts"]))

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

    def test_model_in_parts(self):
        pieces = [DATA, DATA + b"second", DATA + b"the third"]
        entry = dict(name="big.gguf", size=sum(map(len, pieces)), url="https://invalid.example/tree", parts=[
            dict(name=f"big-{i:05}-of-00003.gguf", url=f"https://invalid.example/{i}", size=len(d),
                 sha256=hashlib.sha256(d).hexdigest()) for i, d in enumerate(pieces, 1)])
        whole = {p["url"]: d for p, d in zip(entry["parts"], pieces)}
        asked, broken = [], {entry["parts"][1]["url"]: DATA[:40]}

        def fetch(url, offset):
            asked.append((url[-1], offset))
            data = broken.get(url, whole[url])[offset:]
            response = io.BytesIO(data)
            response.status = 206 if offset else 200
            response.headers = {"Content-Range": f"bytes {offset}-{len(whole[url])-1}/{len(whole[url])}"}
            return response

        seen = []
        with patch.object(engine, "fetch", side_effect=fetch), patch.object(engine, "CATALOG", [entry]):
            with self.assertRaisesRegex(ValueError, "interrupted"):
                engine.download(self.root, entry, self.stop, lambda *_: None)
            self.assertEqual(engine.installed(self.root), [])
            self.assertEqual(engine.size_of(self.root / "big.part"), len(DATA) + 40)
            broken.clear()
            path = engine.download(self.root, entry, self.stop, lambda stage, f: seen.append(f))
            # the first file was finished and checked, the second carried on from where it stopped
            self.assertEqual(asked, [("1", 0), ("2", 0), ("2", 40), ("3", 0)])
            self.assertAlmostEqual(seen[-1], 1)
            self.assertFalse((self.root / "big.part").exists())
            self.assertEqual(engine.installed(self.root), [path])
            self.assertEqual([f.read_bytes() for f in engine.files(path)], pieces)
            self.assertTrue(engine.provenance(self.root, path)["matched"])
            self.assertTrue(engine.check_again(self.root, path, self.stop, lambda *_: None))
            with patch("engine.shutil.which", return_value="/usr/bin/bwrap"):
                args = engine.sandbox("/usr/bin/llama-server", "/tmp/x", path)
            self.assertEqual([a for a in args if a.startswith("/run/model/")],
                             ["/run/model/" + p["name"] for p in entry["parts"]])
            self.assertEqual(engine.sandboxed_model(path), "/run/model/big-00001-of-00003.gguf")
            engine.files(path)[2].write_bytes(DATA + b"the thirD")
            self.assertFalse(engine.check_again(self.root, path, self.stop, lambda *_: None))
            engine.files(path)[2].unlink()
            self.assertEqual(engine.installed(self.root), [], "a model with a file missing was listed")
            engine.remove(self.root, path)
            self.assertFalse(path.exists())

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

    def local_request(self, isolation):
        self.target.write_bytes(DATA)
        with patch("engine.shutil.which", return_value="/usr/bin/llama-server"), \
                patch("engine.isolation", return_value=isolation), \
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
