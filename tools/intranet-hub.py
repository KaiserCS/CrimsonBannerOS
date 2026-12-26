#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Keeps the listing in the intranet's hub (browser/hub, explained in browser/SITES.md): a folder of pages that the committee signs as a
site in Crimson Online. Nothing here signs or sends anything.

  tools/intranet-hub.py FOLDER add FILE.crimsonsite --from "Publisher" --in SECTION --fingerprint "1A2B 3C4D 5E6F 7A8B"
  tools/intranet-hub.py FOLDER add FILE.crimsonsite     a newer edition of a site that's listed
  tools/intranet-hub.py FOLDER remove ADDRESS           (its first figures will do)
  tools/intranet-hub.py FOLDER check                    what's still to be done before the hub is signed

The fingerprint is the one the publisher gave some other way than the file came. A site is listed only if it's signed with that key. The
hub carries a copy of each site listed, unless --no-copy is given. Needs Python and OpenSSL's command, no network."""
import argparse
import base64
import binascii
import datetime
import hashlib
import html
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unicodedata
import zipfile
from pathlib import Path
from urllib.parse import unquote

# As in browser/src/site-model.vala
SEAL = "Crimson Banner site 1\n"
MOST_BYTES = 2000 << 20
MOST_PACKED = 100 << 20
MOST_FILES = 2000

# Name a section here and it takes a placeholder's banner. Placeholders are plain, open nothing, and no site can be listed in one.
SECTIONS = {"party": "The Party"}
BANNERS = 5
PLACEHOLDERS = max(0, BANNERS - len(SECTIONS))
LATEST = 5


class Trouble(Exception):
    pass


# ── a site's file ──

def signed(key, words, signature):
    """Whether this Ed25519 key made this signature. Python's own library can't tell, so OpenSSL is asked."""
    with tempfile.TemporaryDirectory() as d:
        for name, data in ("key", bytes.fromhex("302a300506032b6570032100") + key), ("words", words), ("signature", signature):
            Path(d, name).write_bytes(data)
        try:
            return subprocess.run(["openssl", "pkeyutl", "-verify", "-pubin", "-keyform", "DER", "-inkey", d + "/key", "-rawin",
                                   "-in", d + "/words", "-sigfile", d + "/signature"], capture_output=True).returncode == 0
        except FileNotFoundError:
            raise Trouble("OpenSSL's command (openssl) is needed to check signatures")


def safe(path):
    return path != "" and not path.startswith("/") and "\\" not in path and "\0" not in path and \
        all(p not in ("", ".", "..") for p in path.split("/"))


def read_site(file):
    """What's in a site's file, once its signature and every page in it have been checked."""
    try:
        if os.path.getsize(file) > MOST_BYTES + (4 << 20):
            raise Trouble("it's too big to be a site")
        with zipfile.ZipFile(file) as z:
            infos = z.infolist()
            held = {i.filename: i for i in infos}
            if len(held) != len(infos) or sum(i.file_size for i in infos) > MOST_BYTES + (4 << 20):
                raise Trouble("it has files twice, or too much in it")
            outside = json.loads(z.read("site.json"))
            if outside.get("Format") != 1:
                raise Trouble("it isn't a site, or it was made by a later version of Crimson Online")
            words, key = outside["Site"], base64.b64decode(outside["Key"], validate=True)
            # (one way only to write a key: its address is made of it)
            if len(key) != 32 or base64.b64encode(key).decode() != outside["Key"] or \
                    not signed(key, (SEAL + words).encode(), base64.b64decode(outside["Signature"], validate=True)):
                raise Trouble("it isn't signed, or it was changed after it was signed")
            site = json.loads(words)
            if not re.fullmatch(r"[0-9a-f]{32}", site["Id"]) or not site["Name"].strip() or type(site["Made"]) is not int:
                raise Trouble("it isn't a site")
            made = datetime.datetime.fromtimestamp(site["Made"], datetime.timezone.utc)
            files = site["Files"]
            if len(files) > MOST_FILES or {"site.json"} | {"pages/" + f["Path"] for f in files} != set(held) or len(files) + 1 != len(held):
                raise Trouble("what's in it isn't what was signed")
            for f in files:
                info = held["pages/" + f["Path"]]
                if info.compress_type != zipfile.ZIP_STORED and info.file_size > MOST_PACKED:
                    raise Trouble("%s in it is packed, and too big for that" % f["Path"])
                with z.open(info) as page:
                    seen = hashlib.file_digest(page, "sha256").hexdigest()
                if not safe(f["Path"]) or info.file_size != f["Size"] or seen != f["Sha256"]:
                    raise Trouble("%s in it was changed after it was signed, or isn't allowed" % f["Path"])
    except (OSError, zipfile.BadZipFile, KeyError, ValueError, TypeError, AttributeError, OverflowError, RuntimeError,
            NotImplementedError, binascii.Error) as e:
        raise Trouble("it isn't a site, or it's damaged (%s)" % e)
    figures = hashlib.sha256(key).hexdigest().upper()
    return {"Address": hashlib.sha256((SEAL + site["Id"] + "\n" + outside["Key"]).encode()).hexdigest()[:40],
            "Name": site["Name"].strip()[:200], "About": str(site.get("About", "")).strip()[:2000],
            "Fingerprint": " ".join(figures[i:i + 4] for i in range(0, 16, 4)), "Made": int(made.timestamp())}, bool(files)


# ── the listing and the pages made from it ──

def day(made):
    d = datetime.datetime.fromtimestamp(made, datetime.timezone.utc)
    return "%d %s %d" % (d.day, ("January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
                                 "November", "December")[d.month - 1], d.year)


def size(n):
    return "%d KB" % max(1, round(n / 1000)) if n < 1000000 else "%.1f MB" % (n / 1000000) if n < 1000000000 else "%.1f GB" % (n / 1000000000)


def entry(folder, s, whole=True):
    e = html.escape
    out = ['<article class="site">', '  <h3><a href="crimson-site://%s/">%s</a></h3>' % (s["Address"], e(s["Name"]))]
    if s["About"]:
        out.append("  <p>%s</p>" % e(s["About"]))
    out.append('  <p class="quiet">From %s, edition of %s</p>' % (e(s["From"]), day(s["Made"])))
    if whole:
        out.append('  <p class="quiet">Fingerprint <span class="print">%s</span></p>' % s["Fingerprint"])
    if s.get("Copy"):
        out.append('  <div class="get"><a class="pill" href="%s" aria-label="Save a copy of %s">Save a copy</a><small>%s</small></div>'
                   % (s["Copy"], e(s["Name"]), size((folder / s["Copy"]).stat().st_size)))
    return out + ["</article>"]


def banners(sites):
    out = []
    for key, title in SECTIONS.items():
        n = sum(s["In"] == key for s in sites)
        out.append('    <a%s href="sites.html#%s"><b>%s</b> <span>%s</span></a>'
                   % (' class="dyed"' if n else "", key, title, "None yet" if n == 0 else "1 site" if n == 1 else "%d sites" % n))
    return out + ["    <div><b>TBD</b> <span>To be decided</span></div>"] * PLACEHOLDERS


def latest(folder, sites):
    if not sites:
        return ['<p class="none">No sites are listed yet. <a href="publishing.html">Make the first one</a>.</p>']
    out = [line for s in sorted(sites, key=lambda s: -s["Made"])[:LATEST] for line in entry(folder, s, False)]
    return out + ['<p class="none"><a href="sites.html">See all sites</a></p>']


def everything(folder, sites):
    out = []
    for key, title in SECTIONS.items():
        out += ['<section id="%s">' % key, "<h2>%s</h2>" % title]
        here = sorted((s for s in sites if s["In"] == key), key=lambda s: (s["Name"].casefold(), s["Address"]))
        out += [line for s in here for line in entry(folder, s)] or ['<p class="none quiet">None listed yet.</p>']
        out.append("</section>")
    if PLACEHOLDERS:
        out += ['<section id="tbd">', "<h2>TBD</h2>", '<p class="none quiet">The other sections are still to be decided.</p>', "</section>"]
    return out


def between(folder, page, mark, lines):
    words = (folder / page).read_text(encoding="utf-8")
    start, end = "<!-- hub:%s -->" % mark, "<!-- /hub:%s -->" % mark
    if words.count(start) != 1 or words.count(end) != 1 or words.index(start) > words.index(end):
        raise Trouble("%s has lost its %s and %s marks" % (page, start, end))
    return words[:words.index(start) + len(start)] + "\n" + "\n".join(lines) + "\n" + words[words.index(end):]


def written(folder, sites):
    """The pages as the listing has them, by name."""
    index = between(folder, "index.html", "banners", banners(sites))
    with tempfile.TemporaryDirectory() as d:        # (two marks in one page)
        Path(d, "index.html").write_text(index, encoding="utf-8")
        index = between(Path(d), "index.html", "latest", latest(folder, sites))
    parts = [{"Id": k, "Name": t, "Sites": sum(s["In"] == k for s in sites)} for k, t in SECTIONS.items()]
    parts += [{"Id": "", "Name": "TBD", "Sites": 0}] * PLACEHOLDERS
    return {"index.html": index, "sites.html": between(folder, "sites.html", "sites", everything(folder, sites)),
            "listing.json": json.dumps({"Parts": parts, "Sites": sites}, indent=2, ensure_ascii=False) + "\n"}


def replace(path, data):
    temp = path.with_name("." + path.name + ".new")
    temp.write_bytes(data)
    os.replace(temp, path)


def put_copy(file, path):
    temp = path.with_name("." + path.name + ".new")
    shutil.copyfile(file, temp)
    os.replace(temp, path)


def save(folder, sites):
    for name, words in written(folder, sites).items():
        replace(folder / name, words.encode())


def load(folder):
    try:
        return json.loads((folder / "listing.json").read_text(encoding="utf-8"))["Sites"]
    except (OSError, ValueError, KeyError) as e:
        raise Trouble("%s isn't a hub's folder (listing.json: %s)" % (folder, e))


# ── what it's asked to do ──

def add(folder, a):
    sites = load(folder)
    s, has_pages = read_site(a.file)
    old = next((x for x in sites if x["Address"] == s["Address"]), None)
    if old and old["Made"] > s["Made"]:
        raise Trouble("a newer edition of %s is listed, of %s" % (old["Name"], day(old["Made"])))
    if not has_pages:
        if not old:
            raise Trouble("its publisher took this site down, and it isn't listed")
        drop(folder, sites, old)
        return "%s was taken down by its publisher, so it's off the listing." % old["Name"]
    given = re.sub(r"\s", "", a.fingerprint or "").upper()
    if not old and not (a.publisher and a.section and given):
        raise Trouble("%s isn't listed yet, so give --from, --in and --fingerprint.\nThe file's fingerprint is %s. Give the one its publisher "
                      "told you, not this one." % (s["Name"], s["Fingerprint"]))
    if given and given != s["Fingerprint"].replace(" ", ""):
        raise Trouble("it's signed with another key than the publisher's. The file's fingerprint is %s." % s["Fingerprint"])
    s["From"] = a.publisher or old["From"]
    s["In"] = a.section or old["In"]
    if not a.no_copy:
        plain = unicodedata.normalize("NFKD", s["Name"]).encode("ascii", "ignore").decode().lower()
        name = re.sub(r"[^a-z0-9]+", "-", plain).strip("-")[:40].strip("-") or "site"
        s["Copy"] = "copies/%s-%s.crimsonsite" % (name, s["Address"][:8])
        (folder / "copies").mkdir(exist_ok=True)
        put_copy(a.file, folder / s["Copy"])
    save(folder, [x for x in sites if x is not old] + [s])
    if old and old.get("Copy") and old["Copy"] != s.get("Copy"):
        (folder / old["Copy"]).unlink(missing_ok=True)
    return "%s, from %s, is listed under %s." % (s["Name"], s["From"], SECTIONS[s["In"]])


def drop(folder, sites, s):
    save(folder, [x for x in sites if x is not s])
    if s.get("Copy"):
        (folder / s["Copy"]).unlink(missing_ok=True)


def remove(folder, a):
    sites = load(folder)
    start = a.address.removeprefix("crimson-site://").strip("/")
    if len(start) < 6:
        raise Trouble("give at least the first 6 figures of the address")
    found = [s for s in sites if s["Address"].startswith(start)]
    if len(found) != 1:
        raise Trouble("%s sites listed have an address that starts like that" % (len(found) or "no"))
    drop(folder, sites, found[0])
    return "%s is off the listing." % found[0]["Name"]


def check(folder, a):
    sites, wrong = load(folder), []
    for name, words in written(folder, sites).items():
        if (folder / name).read_text(encoding="utf-8") != words:
            wrong.append("%s doesn't match the listing" % name)
    for s in sites:
        if s.get("Copy") and read_site(folder / s["Copy"])[0] != {k: s[k] for k in ("Address", "Name", "About", "Fingerprint", "Made")}:
            wrong.append("%s isn't the edition listed" % s["Copy"])
    files = [p for p in folder.rglob("*") if p.is_file() and not any(x.startswith(".") for x in p.relative_to(folder).parts)]
    if len(files) > MOST_FILES or sum(p.stat().st_size for p in files) > MOST_BYTES:
        wrong.append("the hub is bigger than a site can be (%d files, 2 GB): list some sites with --no-copy" % MOST_FILES)
    pages = {p.relative_to(folder).as_posix(): p.read_text(encoding="utf-8") for p in files if p.suffix == ".html"}
    for name, words in sorted(pages.items()):
        for w in re.findall(r'<mark class="fill">(.*?)</mark>', words, re.S):
            wrong.append("%s still has to be filled in: %s" % (name, w))
        for link in re.findall(r'(?:href|src)="([^":]+)"', words):
            path, _, part = link.partition("#")
            path = unquote(path) or name
            if not (folder / path).is_file():
                wrong.append("%s links to %s, which isn't there" % (name, path))
            elif part and path in pages and 'id="%s"' % part not in pages[path]:
                wrong.append("%s links to %s in %s, which isn't there" % (name, part, path))
    if wrong:
        raise Trouble("not ready to sign:\n  " + "\n  ".join(wrong))
    return "The hub is ready to sign: %d %s listed." % (len(sites), "site" if len(sites) == 1 else "sites")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("folder", type=Path)
    does = p.add_subparsers(required=True, metavar="add | remove | check")
    x = does.add_parser("add")
    x.add_argument("file")
    x.add_argument("--from", dest="publisher", help="the organisation that publishes it, as the hub should name it")
    x.add_argument("--in", dest="section", choices=SECTIONS)
    x.add_argument("--fingerprint", help="the publisher's, as they told it to you")
    x.add_argument("--no-copy", action="store_true", help="list it without carrying a copy")
    x.set_defaults(do=add)
    x = does.add_parser("remove")
    x.add_argument("address")
    x.set_defaults(do=remove)
    does.add_parser("check").set_defaults(do=check)
    a = p.parse_args()
    try:
        print(a.do(a.folder, a))
    except (Trouble, OSError) as e:
        sys.exit("intranet-hub: %s" % e)


if __name__ == "__main__":
    main()
