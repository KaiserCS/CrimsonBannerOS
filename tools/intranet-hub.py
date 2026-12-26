#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Keeps the listing of the intranet's hub, explained in intranet/README.md. The listing is a tree: intranet/ has a folder for each section,
and in it a small file for each site. The hub's pages (browser/hub) are made from it. Nothing here signs or sends anything:
tools/publish-hub.sh does.

  tools/intranet-hub.py section ID "Name"               a new section, which takes a placeholder's banner
  tools/intranet-hub.py add FILE.crimsonsite --from "Publisher" --in SECTION --fingerprint "1A2B 3C4D 5E6F 7A8B"
  tools/intranet-hub.py add FILE.crimsonsite            a newer edition of a site that's listed
  tools/intranet-hub.py remove ADDRESS                  (its first figures will do)
  tools/intranet-hub.py write                           the pages again, after a change to the tree by hand
  tools/intranet-hub.py check                           what's still to be done before the hub is published
  tools/intranet-hub.py bundle FOLDER                   the hub with a copy of every site, to be made a site and given by hand

The fingerprint is the one the publisher gave some other way than the file came. A site is listed only if it's signed with that key. The
sites' files are too big for the tree: they're kept in $REDSTAR_HUB_DIR (~/.local/share/redstaros/hub), and readers get them from GitHub's
"intranet" release. Needs Python and OpenSSL's command, no network."""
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
import time
import unicodedata
import zipfile
from pathlib import Path
from urllib.parse import unquote

# As in browser/src/site-model.vala
SEAL = "Crimson Banner site 1\n"
MOST_BYTES = 2000 << 20
MOST_PACKED = 100 << 20
MOST_FILES = 2000

ROOT = Path(__file__).resolve().parent.parent
FILES = Path(os.environ.get("REDSTAR_HUB_DIR") or Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share", "redstaros/hub"))
FROM = "https://github.com/%s/releases/download/intranet/" % os.environ.get("REDSTAR_GITHUB_REPO", "KaiserCS/CrimsonBannerOS")
# Banners without a section yet are placeholders: they're plain, open nothing, and no site can be listed in one.
BANNERS = 5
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


def entry(s, at, whole=True):
    e = html.escape
    out = ['<article class="site">', '  <h3><a href="crimson-site://%s/">%s</a></h3>' % (s["Address"], e(s["Name"]))]
    if s["About"]:
        out.append("  <p>%s</p>" % e(s["About"]))
    out.append('  <p class="quiet">From %s, edition of %s</p>' % (e(s["From"]), day(s["Made"])))
    if whole:
        out.append('  <p class="quiet">Fingerprint <span class="print">%s</span></p>' % s["Fingerprint"])
    out.append('  <div class="get"><a class="pill" href="%s" aria-label="Save a copy of %s">Save a copy</a><small>%s</small></div>'
               % (e(at + s["File"]), e(s["Name"]), size(s["Size"])))
    return out + ["</article>"]


def banners(sections, sites):
    out = []
    for key, title in sections.items():
        n = sum(s["In"] == key for s in sites)
        out.append('    <a%s href="sites.html#%s"><b>%s</b> <span>%s</span></a>' % (' class="dyed"' if n else "", key, html.escape(title),
                   "None yet" if n == 0 else "1 site" if n == 1 else "%d sites" % n))
    return out + ["    <div><b>TBD</b> <span>To be decided</span></div>"] * (BANNERS - len(sections))


def latest(sites, at):
    if not sites:
        return ['<p class="none">No sites are listed yet. <a href="publishing.html">Make the first one</a>.</p>']
    out = [line for s in sorted(sites, key=lambda s: -s["Made"])[:LATEST] for line in entry(s, at, False)]
    return out + ['<p class="none"><a href="sites.html">See all sites</a></p>']


def everything(sections, sites, at):
    out = []
    for key, title in sections.items():
        out += ['<section id="%s">' % key, "<h2>%s</h2>" % html.escape(title)]
        here = sorted((s for s in sites if s["In"] == key), key=lambda s: (s["Name"].casefold(), s["Address"]))
        out += [line for s in here for line in entry(s, at)] or ['<p class="none quiet">None listed yet.</p>']
        out.append("</section>")
    if len(sections) < BANNERS:
        out += ['<section id="tbd">', "<h2>TBD</h2>", '<p class="none quiet">The other sections are still to be decided.</p>', "</section>"]
    return out


def between(folder, page, mark, lines):
    words = (folder / page).read_text(encoding="utf-8")
    start, end = "<!-- hub:%s -->" % mark, "<!-- /hub:%s -->" % mark
    if words.count(start) != 1 or words.count(end) != 1 or words.index(start) > words.index(end):
        raise Trouble("%s has lost its %s and %s marks" % (page, start, end))
    return words[:words.index(start) + len(start)] + "\n" + "\n".join(lines) + "\n" + words[words.index(end):]


def written(pages, sections, sites, made, at=FROM):
    """The pages as the tree has them, by name. `at` is where the sites' files are."""
    index = between(pages, "index.html", "banners", banners(sections, sites))
    with tempfile.TemporaryDirectory() as d:        # (two marks in one page)
        Path(d, "index.html").write_text(index, encoding="utf-8")
        index = between(Path(d), "index.html", "latest", latest(sites, at))
    parts = [{"Id": k, "Name": t, "Sites": sum(s["In"] == k for s in sites)} for k, t in sections.items()]
    parts += [{"Id": "", "Name": "TBD", "Sites": 0}] * (BANNERS - len(sections))
    return {"index.html": index, "sites.html": between(pages, "sites.html", "sites", everything(sections, sites, at)),
            "listing.json": as_json({"Made": made, "Parts": parts})}


def as_json(o):
    return json.dumps(o, indent=2, ensure_ascii=False) + "\n"


def replace(path, data):
    temp = path.with_name("." + path.name + ".new")
    temp.write_bytes(data)
    os.replace(temp, path)


def put_copy(file, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name("." + path.name + ".new")
    shutil.copyfile(file, temp)
    os.replace(temp, path)


# ── the tree ──

FIELDS = {"Address": str, "Name": str, "About": str, "From": str, "Fingerprint": str, "Made": int, "File": str, "Size": int}


def load(tree):
    """The sections, by id and in order, and the sites in them."""
    sections, sites = [], []
    if not tree.is_dir():
        raise Trouble("there's no folder %s" % tree)
    for folder in sorted(p for p in tree.iterdir() if p.is_dir() and not p.name.startswith(".")):
        if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", folder.name) or folder.name in ("main", "tbd") or len(folder.name) > 40:
            raise Trouble("a section's folder is named in small letters, figures and hyphens, not %s" % folder.name)
        for file in sorted(p for p in folder.iterdir() if not p.name.startswith(".")):
            try:
                o = json.loads(file.read_text(encoding="utf-8"))
                if file.name == "section.json":
                    if type(o["Name"]) is not str or not 0 < len(o["Name"].strip()) <= 60 or type(o["Order"]) is not int:
                        raise ValueError("it needs a Name of up to 60 letters and an Order")
                    sections.append((o["Order"], folder.name, o["Name"].strip()))
                    continue
                if any(type(o[k]) is not kind for k, kind in FIELDS.items()):
                    raise ValueError("a line in it is of the wrong kind")
                if not re.fullmatch(r"[0-9a-f]{40}", o["Address"]) or not re.fullmatch(r"[0-9A-F]{4}( [0-9A-F]{4}){3}", o["Fingerprint"]) or \
                        not re.fullmatch(r"[a-z0-9-]+\.crimsonsite", o["File"]) or file.name != o["File"].replace(".crimsonsite", ".json"):
                    raise ValueError("its address, fingerprint or file's name isn't one")
                day(o["Made"])
            except (OSError, OverflowError, ValueError, KeyError, TypeError) as e:
                raise Trouble("%s/%s can't be used: %s" % (folder.name, file.name, "there's no %s in it" % e if isinstance(e, KeyError) else e))
            sites.append({**{k: o[k] for k in FIELDS}, "In": folder.name})
        if not any(s[1] == folder.name for s in sections):
            raise Trouble("%s has no section.json" % folder.name)
    for what in "Address", "File":
        if len({s[what] for s in sites}) != len(sites):
            raise Trouble("two sites in the tree have the same %s" % what.lower())
    return {key: name for _, key, name in sorted(sections)}, sites


def record(tree, s):
    return tree / s["In"] / s["File"].replace(".crimsonsite", ".json")


def made_before(pages):
    try:
        return int(json.loads((pages / "listing.json").read_text(encoding="utf-8")).get("Made", 0))
    except (OSError, ValueError, AttributeError) as e:
        raise Trouble("%s isn't the hub's pages (listing.json: %s)" % (pages, e))


def write(a):
    """Computers take a hub only in place of an older one, so each has the time it was made."""
    sections, sites = load(a.tree)
    made = max(int(time.time()), made_before(a.pages) + 1)
    for name, words in written(a.pages, sections, sites, made).items():
        replace(a.pages / name, words.encode())
    return "The hub's pages are made from the tree: %s." % count(sites)


def count(sites):
    return "%d %s listed" % (len(sites), "site" if len(sites) == 1 else "sites")


# ── what it's asked to do ──

def section(a):
    sections, _ = load(a.tree)
    if a.id in sections:
        raise Trouble("there's a section %s already" % a.id)
    if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", a.id) or a.id in ("main", "tbd") or len(a.id) > 40 or not 0 < len(a.name.strip()) <= 60:
        raise Trouble("a section's id is in small letters, figures and hyphens, and its name has up to 60 letters")
    orders = [json.loads((a.tree / k / "section.json").read_text(encoding="utf-8"))["Order"] for k in sections]
    (a.tree / a.id).mkdir(exist_ok=True)
    replace(a.tree / a.id / "section.json", as_json({"Name": a.name.strip(), "Order": max(orders, default=0) + 1}).encode())
    write(a)
    return "%s is a section now." % a.name.strip()


def add(a):
    sections, sites = load(a.tree)
    s, has_pages = read_site(a.file)
    old = next((x for x in sites if x["Address"] == s["Address"]), None)
    if old and old["Made"] > s["Made"]:
        raise Trouble("a newer edition of %s is listed, of %s" % (old["Name"], day(old["Made"])))
    if not has_pages:
        if not old:
            raise Trouble("its publisher took this site down, and it isn't listed")
        drop(a, old)
        return "%s was taken down by its publisher, so it's off the listing." % old["Name"]
    given = re.sub(r"\s", "", a.fingerprint or "").upper()
    if not old and not (a.publisher and a.section and given):
        raise Trouble("%s isn't listed yet, so give --from, --in and --fingerprint.\nThe file's fingerprint is %s. Give the one its publisher "
                      "told you, not this one." % (s["Name"], s["Fingerprint"]))
    if given and given != s["Fingerprint"].replace(" ", ""):
        raise Trouble("it's signed with another key than the publisher's. The file's fingerprint is %s." % s["Fingerprint"])
    s["From"] = a.publisher or old["From"]
    s["In"] = a.section or old["In"]
    if s["In"] not in sections:
        raise Trouble("there's no section %s. There's %s." % (s["In"], ", ".join(sections) or "none yet"))
    if old:
        s["File"] = old["File"]     # (hubs from before go on finding it)
    else:
        plain = unicodedata.normalize("NFKD", s["Name"]).encode("ascii", "ignore").decode().lower()
        name = re.sub(r"[^a-z0-9]+", "-", plain).strip("-")[:40].strip("-") or "site"
        s["File"] = "%s-%s.crimsonsite" % (name, s["Address"][:8])
    s["Size"] = os.path.getsize(a.file)
    put_copy(a.file, a.files / s["File"])
    if old and old["In"] != s["In"]:
        record(a.tree, old).unlink()
    replace(record(a.tree, s), as_json({k: s[k] for k in FIELDS}).encode())
    write(a)
    return "%s, from %s, is listed under %s." % (s["Name"], s["From"], sections[s["In"]])


def drop(a, s):
    record(a.tree, s).unlink()
    (a.files / s["File"]).unlink(missing_ok=True)
    write(a)


def remove(a):
    _, sites = load(a.tree)
    start = a.address.removeprefix("crimson-site://").strip("/")
    if len(start) < 6:
        raise Trouble("give at least the first 6 figures of the address")
    found = [s for s in sites if s["Address"].startswith(start)]
    if len(found) != 1:
        raise Trouble("%s sites listed have an address that starts like that" % (len(found) or "no"))
    drop(a, found[0])
    return "%s is off the listing." % found[0]["Name"]


def right_file(a, s):
    """Whether the site's file is here and is the edition listed. None: it isn't here."""
    path = a.files / s["File"]
    if not path.is_file():
        return None
    seen = read_site(path)[0]
    return path.stat().st_size == s["Size"] and seen == {k: s[k] for k in seen}


def check(a):
    (sections, sites), wrong = load(a.tree), []
    for name, words in written(a.pages, sections, sites, made_before(a.pages)).items():
        if (a.pages / name).read_text(encoding="utf-8") != words:
            wrong.append("%s doesn't match the tree: run tools/intranet-hub.py write" % name)
    for s in sites:
        if right_file(a, s) is False:
            wrong.append("%s isn't the edition listed" % (a.files / s["File"]))
    files = [p for p in a.pages.rglob("*") if p.is_file() and not any(x.startswith(".") for x in p.relative_to(a.pages).parts)]
    pages = {p.relative_to(a.pages).as_posix(): p.read_text(encoding="utf-8") for p in files if p.suffix == ".html"}
    for name, words in sorted(pages.items()):
        for w in re.findall(r'<mark class="fill">(.*?)</mark>', words, re.S):
            wrong.append("%s still has to be filled in: %s" % (name, w))
        for link in re.findall(r'(?:href|src)="([^":]+)"', words):
            path, _, part = link.partition("#")
            path = unquote(path) or name
            if not (a.pages / path).is_file():
                wrong.append("%s links to %s, which isn't there" % (name, path))
            elif part and path in pages and 'id="%s"' % part not in pages[path]:
                wrong.append("%s links to %s in %s, which isn't there" % (name, part, path))
    if wrong:
        raise Trouble("not ready to publish:\n  " + "\n  ".join(wrong))
    return "The hub is ready to publish: %s." % count(sites)


def bundle(a):
    sections, sites = load(a.tree)
    check(a)
    missing = [s["File"] for s in sites if right_file(a, s) is None]
    if missing:
        raise Trouble("these aren't in %s, so they can't go with it: %s" % (a.files, ", ".join(missing)))
    if sum(s["Size"] for s in sites) > MOST_BYTES - (4 << 20) or len(sites) > MOST_FILES - 20:
        raise Trouble("all the copies together are more than a site can hold (%d files, 2 GB)" % MOST_FILES)
    if a.folder.exists():
        raise Trouble("%s is there already" % a.folder)
    shutil.copytree(a.pages, a.folder)
    for name, words in written(a.pages, sections, sites, made_before(a.pages), "copies/").items():
        replace(a.folder / name, words.encode())
    for s in sites:
        put_copy(a.files / s["File"], a.folder / "copies" / s["File"])
    return "%s is the hub with its sites, %s. Make a site from it in Crimson Online to give it." % (a.folder, count(sites))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--tree", type=Path, default=ROOT / "intranet", help="another tree")
    p.add_argument("--pages", type=Path, default=ROOT / "browser/hub", help="another folder of the hub's pages")
    p.add_argument("--files", type=Path, default=FILES, help="another folder for the sites' files")
    does = p.add_subparsers(required=True, metavar="section | add | remove | write | check | bundle")
    x = does.add_parser("section")
    x.add_argument("id")
    x.add_argument("name")
    x.set_defaults(do=section)
    x = does.add_parser("add")
    x.add_argument("file")
    x.add_argument("--from", dest="publisher", help="the organisation that publishes it, as the hub should name it")
    x.add_argument("--in", dest="section", help="the section's folder in the tree")
    x.add_argument("--fingerprint", help="the publisher's, as they told it to you")
    x.set_defaults(do=add)
    x = does.add_parser("remove")
    x.add_argument("address")
    x.set_defaults(do=remove)
    does.add_parser("write").set_defaults(do=write)
    does.add_parser("check").set_defaults(do=check)
    x = does.add_parser("bundle")
    x.add_argument("folder", type=Path)
    x.set_defaults(do=bundle)
    a = p.parse_args()
    try:
        print(a.do(a))
    except (Trouble, OSError) as e:
        sys.exit("intranet-hub: %s" % e)


if __name__ == "__main__":
    main()
