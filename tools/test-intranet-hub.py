#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The intranet hub's listing (tools/intranet-hub.py), with sites signed here by a key made for the test."""
import base64
import hashlib
import json
import os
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
        self.tree, self.files = self.dir / "tree", self.dir / "files"
        shutil.copytree(ROOT / "browser/hub", self.hub)
        (self.tree / "party").mkdir(parents=True)
        (self.tree / "party/section.json").write_text('{"Name": "The Party", "Order": 1}')
        self.assertTrue(self.run_hub("write")[0])
        self.empty = self.pages()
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
        r = subprocess.run([sys.executable, ROOT / "tools/intranet-hub.py", "--tree", self.tree, "--pages", self.hub, "--files", self.files, *args], capture_output=True, text=True)
        return r.returncode == 0, r.stdout + r.stderr

    def add(self, file, *more):
        return self.run_hub("add", file, "--from", "Mill Street Tenants", "--in", "party", "--fingerprint", self.fingerprint, *more)

    def listed(self):
        return [json.loads(p.read_text()) for p in sorted(self.tree.glob("*/*.json")) if p.name != "section.json"]

    def pages(self):
        return self.page("index.html"), self.page("sites.html")

    def page(self, name):
        return (self.hub / name).read_text()

    def test_source_is_ready_and_words_to_fill_in_are_found(self):
        r = subprocess.run([sys.executable, ROOT / "tools/intranet-hub.py", "--files", self.files, "check"], capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stderr), (0, ""), "browser/hub is as intranet/ has it")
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
        self.assertIn('href="https://github.com/KaiserCS/CrimsonBannerOS/releases/download/intranet/%s"' % s["File"], self.page("sites.html"))
        self.assertEqual((self.files / s["File"]).read_bytes(), (self.dir / "it.crimsonsite").read_bytes())
        self.assertEqual(self.run_hub("check"), (True, "The hub is ready to publish: 1 site listed.\n"))

    def test_sections(self):
        def parts():
            return [(p["Id"], p["Name"]) for p in json.loads(self.page("listing.json"))["Parts"]]
        self.assertEqual(parts(), [("party", "The Party")] + [("", "TBD")] * 4)
        self.assertEqual(self.page("index.html").count("<div><b>TBD</b>"), 4)
        self.assertFalse(self.run_hub("add", self.site(), "--from", "Hall", "--in", "halls", "--fingerprint", self.fingerprint)[0])
        self.assertTrue(self.run_hub("section", "halls", "Halls & <rooms>")[0])
        self.assertEqual(parts(), [("party", "The Party"), ("halls", "Halls & <rooms>")] + [("", "TBD")] * 3)
        self.assertIn("<h2>Halls &amp; &lt;rooms&gt;</h2>", self.page("sites.html"))
        self.assertTrue(self.add(self.site())[0])
        self.assertTrue(self.run_hub("add", self.site(), "--in", "halls")[0])      # moved
        self.assertEqual([p.parent.name for p in self.tree.glob("*/hall-*.json")], ["halls"])
        for bad in "Halls", "../out", "tbd", "halls":
            self.assertFalse(self.run_hub("section", bad, "Name")[0], bad)

    def test_a_tree_changed_by_hand(self):
        self.assertTrue(self.add(self.site())[0])
        file = next(self.tree.glob("party/hall-*.json"))
        good = file.read_text()
        for change in {"File": "../../out.crimsonsite"}, {"Address": "x"}, {"Made": "now"}, {"Fingerprint": "<b>"}:
            file.write_text(json.dumps({**json.loads(good), **change}))
            self.assertFalse(self.run_hub("write")[0], change)
        file.write_text(good.replace("Mill Street", "Hill Street"))
        self.assertIn("doesn't match the tree", self.run_hub("check")[1])
        before = json.loads(self.page("listing.json"))["Made"]
        self.assertTrue(self.run_hub("write")[0])
        self.assertIn("Hill Street", self.page("sites.html"))
        self.assertGreater(json.loads(self.page("listing.json"))["Made"], before)

    def test_bundle(self):
        self.assertTrue(self.add(self.site())[0])
        s, = self.listed()
        ok, said = self.run_hub("bundle", self.dir / "given")
        self.assertTrue(ok, said)
        self.assertIn('href="copies/%s"' % s["File"], (self.dir / "given/sites.html").read_text())
        self.assertEqual((self.dir / "given/copies" / s["File"]).read_bytes(), (self.files / s["File"]).read_bytes())
        (self.files / s["File"]).unlink()
        self.assertFalse(self.run_hub("bundle", self.dir / "again")[0])

    @unittest.skipUnless(shutil.which("gpg") and shutil.which("gpgv"), "it needs gpg")
    def test_publish(self):
        """tools/publish-hub.sh, with a key made for the test and a stand-in for GitHub's command."""
        repo, gnupg, fake = self.dir / "repo", self.dir / "gnupg", self.dir / "bin"
        for d in repo / "browser", repo / "software", fake:
            d.mkdir(parents=True)
        gnupg.mkdir(mode=0o700)
        shutil.copytree(ROOT / "tools", repo / "tools")
        shutil.copytree(self.hub, repo / "browser/hub")
        shutil.copytree(self.tree, repo / "intranet")
        (fake / "gh").write_text('#!/bin/sh\ncase "$1" in api) cat "$THERE" ;; esac\necho "$@" >> "$ASKED"\n')
        (fake / "gh").chmod(0o755)
        env = {**os.environ, "GNUPGHOME": str(gnupg), "REDSTAR_REPO_KEY": "test@example.invalid", "REDSTAR_HUB_DIR": str(self.files), "REDSTAR_GITHUB_REPO": "example/repo",
               "THERE": str(self.dir / "there"), "ASKED": str(self.dir / "asked"), "PATH": "%s:%s" % (fake, os.environ["PATH"])}
        self.addCleanup(subprocess.run, ["gpgconf", "--kill", "all"], env=env, capture_output=True)

        def run(*args, there=""):
            (self.dir / "there").write_text(there)
            (self.dir / "asked").write_text("")
            r = subprocess.run(args, cwd=repo, env=env, capture_output=True, text=True)
            return r.returncode == 0, r.stdout + r.stderr, (self.dir / "asked").read_text()
        run("git", "init", "-q")
        run("gpg", "--batch", "--passphrase", "", "--quick-gen-key", "test@example.invalid", "ed25519", "sign", "never")
        ok, said, _ = run("tools/publish-hub.sh", "--local")
        self.assertFalse(ok, "no public key in the tree")
        run("gpg", "--yes", "-o", "software/crimson-banner.gpg", "--export", "test@example.invalid")
        file = self.site()
        ok, said, _ = run("tools/intranet-hub.py", "add", file, "--from", "Hall", "--in", "party", "--fingerprint", self.fingerprint)
        self.assertTrue(ok, said)
        ok, said, asked = run("tools/publish-hub.sh", "--local")
        self.assertTrue(ok, said)
        self.assertEqual(asked, "")
        run("gpgv", "--keyring", str(repo / "software/crimson-banner.gpg"), "-o", str(self.dir / "hub.zip"), str(self.files / "hub.gpg"))
        with zipfile.ZipFile(self.dir / "hub.zip") as z:
            self.assertIn(b"releases/download/intranet/hall-", z.read("sites.html"))
            self.assertIn("listing.json", z.namelist())
        name = next(self.files.glob("*.crimsonsite")).name
        ok, said, asked = run("tools/publish-hub.sh", there="old-12345678.crimsonsite\tsha256:0\nhub.gpg\tsha256:0\n")
        self.assertTrue(ok, said)
        did = [line.split(" -R")[0] + " " + line.split("/")[-1] for line in asked.splitlines() if line.startswith("release") and "view" not in line]
        self.assertEqual([line.split()[1] for line in did], ["upload", "upload", "delete-asset"], asked)
        self.assertTrue(did[0].endswith(name) and did[1].endswith("hub.gpg") and "old-12345678" in did[2], asked)
        same = "%s\tsha256:%s\n" % (name, hashlib.sha256((self.files / name).read_bytes()).hexdigest())
        self.assertNotIn(name, run("tools/publish-hub.sh", there=same)[2], "one that's there already isn't sent again")
        (self.files / name).unlink()
        ok, said, asked = run("tools/publish-hub.sh")
        self.assertFalse(ok, "a site that's listed and nowhere to be found")
        self.assertNotIn("upload", asked)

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
        before = self.listed()[0]["File"]
        ok, said = self.run_hub("add", self.site(name="New name", made=1800000001))
        self.assertTrue(ok, said)
        s, = self.listed()
        self.assertEqual((s["Name"], s["From"], s["File"]), ("New name", "Mill Street Tenants", before))
        ok, said = self.run_hub("add", self.site(made=1800000000))
        self.assertFalse(ok)
        self.assertIn("newer edition", said)
        ok, said = self.run_hub("add", self.site(made=1800000002, pages={}))
        self.assertTrue(ok, said)
        self.assertEqual((self.listed(), list(self.files.iterdir())), ([], []))
        self.assertEqual(self.pages(), self.empty)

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

    def test_remove(self):
        self.assertTrue(self.add(self.site())[0])
        address = self.listed()[0]["Address"]
        self.assertFalse(self.run_hub("remove", "")[0])
        self.assertTrue(self.run_hub("remove", address[:8])[0])
        self.assertEqual(self.pages(), self.empty)

    def test_check_finds_what_is_wrong(self):
        self.add(self.site())
        (self.files / self.listed()[0]["File"]).write_bytes(self.site(made=1800000009).read_bytes())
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
