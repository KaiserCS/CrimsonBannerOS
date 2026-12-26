#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The intranet hub's listing (tools/intranet-hub.py), with sites signed here by a key made for the test."""
import base64
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PAGES = {"index.html": b"<!doctype html><title>Hall</title>"}


class Hub(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir)
        self.hub = self.dir / "hub"
        shutil.copytree(ROOT / "browser/hub", self.hub)
        self.key = self.new_key("ana")

    def new_key(self, name):
        path = self.dir / (name + ".pem")
        subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-out", path], check=True, capture_output=True)
        return path

    def site(self, name="Hall", made=1800000000, pages=PAGES, key=None, about="", id="a" * 32, change=None):
        """A site's file, as browser/SITES.md describes it. `change` is what's put in place of the front page after signing."""
        key = key or self.key
        public = base64.b64encode(subprocess.run(["openssl", "pkey", "-in", key, "-pubout", "-outform", "DER"], check=True, capture_output=True).stdout[-32:]).decode()
        words = json.dumps({"Id": id, "Name": name, "About": about, "By": "Ana", "Made": made, "Files": [
            {"Path": p, "Size": len(b), "Sha256": hashlib.sha256(b).hexdigest()} for p, b in pages.items()]})
        (self.dir / "words").write_bytes(b"Crimson Banner site 1\n" + words.encode())
        signature = subprocess.run(["openssl", "pkeyutl", "-sign", "-inkey", key, "-rawin", "-in", self.dir / "words"], check=True, capture_output=True).stdout
        figures = hashlib.sha256(base64.b64decode(public)).hexdigest().upper()[:16]
        self.fingerprint = " ".join(figures[i:i + 4] for i in range(0, 16, 4))
        file = self.dir / "it.crimsonsite"
        with zipfile.ZipFile(file, "w") as z:
            z.writestr("site.json", json.dumps({"Format": 1, "Site": words, "Key": public, "Signature": base64.b64encode(signature).decode()}))
            for p, b in pages.items():
                z.writestr("pages/" + p, change if change and p == "index.html" else b)
        return file

    def run_hub(self, *args):
        r = subprocess.run([sys.executable, ROOT / "tools/intranet-hub.py", self.hub, *args], capture_output=True, text=True)
        return r.returncode == 0, r.stdout + r.stderr

    def add(self, file, *more):
        return self.run_hub("add", file, "--from", "Mill Street Tenants", "--in", "party", "--fingerprint", self.fingerprint, *more)

    def listed(self):
        return json.loads((self.hub / "listing.json").read_text())["Sites"]

    def page(self, name):
        return (self.hub / name).read_text()

    def test_source_is_ready_and_words_to_fill_in_are_found(self):
        self.assertEqual(self.run_hub("check"), (True, "The hub is ready to sign: 0 sites listed.\n"))
        p = self.hub / "about.html"
        p.write_text(p.read_text().replace("</main>", '<mark class="fill">the contact</mark></main>'))
        ok, said = self.run_hub("check")
        self.assertFalse(ok)
        self.assertEqual(said.count("\n  "), 1, said)
        self.assertIn("contact", said)

    def test_list_a_site(self):
        ok, said = self.add(self.site(name="Hall <b>&", about='"All" <i>week'))
        self.assertTrue(ok, said)
        s, = self.listed()
        for name in "index.html", "sites.html":
            self.assertIn('href="crimson-site://%s/">Hall &lt;b&gt;&amp;</a>' % s["Address"], self.page(name))
            self.assertIn("&quot;All&quot; &lt;i&gt;week", self.page(name))
        self.assertIn('class="dyed" href="sites.html#party"><b>The Party</b> <span>1 site<', self.page("index.html"))
        self.assertIn(self.fingerprint, self.page("sites.html"))
        self.assertNotIn("Ana", self.page("sites.html") + self.page("listing.json"))
        self.assertEqual((self.hub / s["Copy"]).read_bytes(), (self.dir / "it.crimsonsite").read_bytes())
        self.assertEqual(self.run_hub("check"), (True, "The hub is ready to sign: 1 site listed.\n"))

    def test_placeholders(self):
        parts = json.loads(self.page("listing.json"))["Parts"]
        self.assertEqual([(p["Id"], p["Name"]) for p in parts], [("party", "The Party")] + [("", "TBD")] * 4)
        self.assertEqual(self.page("index.html").count("<div><b>TBD</b>"), 4)
        self.assertFalse(self.run_hub("add", self.site(), "--from", "Hall", "--in", "tbd", "--fingerprint", self.fingerprint)[0])

    def test_the_publisher_has_to_be_checked_first(self):
        file = self.site()
        ok, said = self.run_hub("add", file)
        self.assertFalse(ok)
        self.assertIn("--fingerprint", said)
        anas = self.fingerprint
        self.site(key=self.new_key("eve"))      # eve's file in place of it
        ok, said = self.run_hub("add", file, "--from", "Tenants", "--in", "party", "--fingerprint", anas)
        self.assertFalse(ok)
        self.assertIn("another key", said)
        self.assertEqual(self.listed(), [])

    def test_editions(self):
        self.assertTrue(self.add(self.site(name="Old name", made=1800000000))[0])
        before = self.listed()[0]["Copy"]
        ok, said = self.run_hub("add", self.site(name="New name", made=1800000001))
        self.assertTrue(ok, said)
        s, = self.listed()
        self.assertEqual((s["Name"], s["From"], s["In"]), ("New name", "Mill Street Tenants", "party"))
        self.assertFalse((self.hub / before).exists())
        ok, said = self.run_hub("add", self.site(made=1800000000))
        self.assertFalse(ok)
        self.assertIn("newer edition", said)
        ok, said = self.run_hub("add", self.site(made=1800000002, pages={}))
        self.assertTrue(ok, said)
        self.assertEqual((self.listed(), list((self.hub / "copies").iterdir())), ([], []))
        self.assertEqual(self.page("index.html"), (ROOT / "browser/hub/index.html").read_text())

    def test_refuse_what_was_changed(self):
        def zipped(data):
            (self.dir / "bad").write_bytes(data)
            return self.dir / "bad"
        good = self.site()
        with zipfile.ZipFile(good, "a") as z:
            z.writestr("pages/more.html", "more")
        self.assertFalse(self.add(good)[0], "something added")
        self.assertFalse(self.add(self.site(change=b"<!doctype html><title>Hell</title>"))[0], "a page changed")
        self.assertFalse(self.add(self.site(pages={**PAGES, "../out.html": b""}))[0], "a path that leads out")
        self.assertFalse(self.add(zipped(b"not a zip"))[0])
        whole = self.site()
        with zipfile.ZipFile(whole) as z:
            o = json.loads(z.read("site.json"))
        o["Site"] = o["Site"].replace("Hall", "Hull")
        with zipfile.ZipFile(self.dir / "bad", "w") as z:
            z.writestr("site.json", json.dumps(o))
            z.writestr("pages/index.html", PAGES["index.html"])
        ok, said = self.add(self.dir / "bad")
        self.assertFalse(ok)
        self.assertIn("changed after it was signed", said)
        self.assertEqual(self.listed(), [])

    def test_remove_and_no_copy(self):
        self.assertTrue(self.add(self.site(), "--no-copy")[0])
        self.assertNotIn("Save a copy", self.page("sites.html"))
        address = self.listed()[0]["Address"]
        self.assertFalse(self.run_hub("remove", "")[0])
        self.assertTrue(self.run_hub("remove", address[:8])[0])
        self.assertEqual(self.page("sites.html"), (ROOT / "browser/hub/sites.html").read_text())

    def test_check_finds_what_is_wrong(self):
        self.add(self.site())
        (self.hub / self.listed()[0]["Copy"]).write_bytes(self.site(made=1800000009).read_bytes())
        p = self.hub / "about.html"
        p.write_text(p.read_text().replace("reading.html", "gone.html").replace('id="main"', 'id="other"'))
        p = self.hub / "sites.html"
        p.write_text(p.read_text().replace("Mill Street", "Hill Street"))
        ok, said = self.run_hub("check")
        self.assertFalse(ok)
        for words in "isn't the edition listed", "gone.html", "main in about.html", "sites.html doesn't match":
            self.assertIn(words, said)


if __name__ == "__main__":
    unittest.main()
