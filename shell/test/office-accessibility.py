# SPDX-License-Identifier: GPL-3.0-or-later
"""Keyboard-only checks inside the disposable Wayland desktop in check.yml."""
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from xml.etree import ElementTree
from zipfile import ZipFile

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi

if os.environ.get("WLR_BACKENDS") != "headless" or not os.environ.get("REDSTAR_COMP_SOCKET"):
    sys.exit("Requires an isolated headless redstar-comp")
keys = os.environ["REDSTAR_TRUSTED_INPUT"]
Atspi.init()


def descendants(node):
    node.clear_cache()
    yield node
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child:
            yield from descendants(child)


def press(sequence):
    subprocess.run([keys, *sequence.split()], check=True)


# Use the GTK file chooser in this isolated session, even if a portal is installed.
os.environ["GDK_DEBUG"] = "no-portals"
build = Path(sys.argv[1]).resolve()
home = Path.home()


def expect(name, content=""):
    deadline = time.monotonic() + 8
    last = None
    while time.monotonic() < deadline:
        for app in Atspi.get_desktop(0):
            if app.get_name() != binary.name:
                continue
            for node in descendants(app):
                if node.get_state_set().contains(Atspi.StateType.FOCUSED):
                    last = (node.get_name(), node.get_description() or "")
                    if last[0] == name and content in last[1]:
                        print("Focused", *last, flush=True)
                        return
        time.sleep(.1)
    raise AssertionError(f"Expected {name} with {content}, last focus was {last}")


def exercise(program, suffix):
    global binary
    binary = build / ("crimson-" + program)
    path = None
    for step in ("create", "reopen"):
        print(step, binary, flush=True)
        app = subprocess.Popen([binary] + ([path] if path else []), cwd=home)
        try:
            time.sleep(2)
            if program == "writer":
                if not path:
                    press("+ctrl n -ctrl ~400")
                press("f6")
                expect("Document text", "hello" if path else "Blank paragraph")
                if not path:
                    press("h e l l o")
                    expect("Document text", "Column 6. hello")
            elif program == "sheets":
                expect("Cell A1", "hello" if path else "Blank")
                if not path:
                    press("f2")
                    expect("Edit A1")
                    press("h e l l o enter")
                    expect("Cell A2", "Blank")
                    press("up")
                    expect("Cell A1", "hello")
                    press("f6")
                    expect("Formula for A1")
                    press("f6")
                    expect("Cell A1", "hello")
            else:
                press("f6")
                expect("Slide 1")
                press("right")
                expect("Slide 1, object 1 of 3", "hello" if path else "Click to add title")
                if not path:
                    press("enter")
                    expect("Slide text")
                    press("+ctrl a -ctrl h e l l o esc")
                    expect("Slide 1, object 1 of 3", "hello")
            if path:
                return
            press("+ctrl s -ctrl")
            if program == "writer":
                expect("Document name")
            else:
                time.sleep(1.5)
            press("enter")
            for _ in range(70):
                files = list(home.glob("*." + suffix))
                if files and files[0].stat().st_size:
                    path = files[0]
                    break
                time.sleep(.1)
            assert path, f"Save failed for {program}"
        finally:
            app.terminate()
            app.wait(timeout=5)


def protected_writer():
    global binary
    binary = build / "crimson-writer"
    path = home / "review.docx"
    with ZipFile(path, "w") as archive:
        archive.writestr("word/document.xml",
                         '<document><body><p><r><t>Draft</t></r></p></body></document>')
        archive.writestr("word/comments.xml", "<comments/>")
    original = path.read_bytes()
    app = subprocess.Popen([binary, path], cwd=home)
    try:
        time.sleep(2)
        press("f6")
        expect("Document text", "Draft")
        press("x +ctrl s -ctrl")
        expect("Document name")
        assert any("cannot preserve comments" in (n.get_name() or "")
                   for a in Atspi.get_desktop(0) if a.get_name() == binary.name
                   for n in descendants(a)), "Missing copy warning"
        assert path.read_bytes() == original
        press("enter")
        copy = home / "review - copy.docx"
        for _ in range(70):
            if copy.is_file():
                break
            time.sleep(.1)
        with ZipFile(copy) as archive:
            root = ElementTree.fromstring(archive.read("word/document.xml"))
            assert "xDraft" in "".join(root.itertext())
        assert path.read_bytes() == original
        print("Writer protected the original and saved a copy", flush=True)
    finally:
        app.terminate()
        app.wait(timeout=5)


def protected_slides():
    global binary
    binary = build / "crimson-slides"
    path = home / "briefing.odp"
    with ZipFile(path, "w") as archive:
        archive.writestr("mimetype", "application/vnd.oasis.opendocument.presentation")
        archive.writestr("content.xml", """<o:document-content
            xmlns:o="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
            xmlns:d="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"
            xmlns:t="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
            xmlns:p="urn:oasis:names:tc:opendocument:xmlns:presentation:1.0">
            <o:body><o:presentation><d:page>
            <d:frame><d:text-box><t:p>Briefing</t:p></d:text-box></d:frame>
            <p:notes><d:frame><d:text-box><t:p>Speaker notes</t:p></d:text-box></d:frame></p:notes>
            </d:page></o:presentation></o:body></o:document-content>""")
    original = path.read_bytes()
    app = subprocess.Popen([binary, path], cwd=home)
    try:
        expect("Cancel")
        press("tab")
        expect("Open copy")
        press("enter ~900 f6")
        expect("Slide 1")
        press("right")
        expect("Slide 1, object 1 of 1", "Briefing")
        press("+ctrl s -ctrl ~2000 enter")
        copy = home / "briefing - copy.rsslides"
        for _ in range(70):
            if copy.is_file():
                break
            time.sleep(.1)
        slide = json.loads(copy.read_text())["Slides"][0]
        assert slide["Notes"] == "Speaker notes" and slide["Items"][0]["Text"] == "Briefing"
        assert path.read_bytes() == original
        print("Slides protected the ODP and saved a native copy", flush=True)
    finally:
        app.terminate()
        app.wait(timeout=5)


def protected_powerpoint():
    global binary
    binary = build / "crimson-slides"
    path = home / "talk.pptx"
    office = "http://schemas.openxmlformats.org/"
    spaces = (f'xmlns:a="{office}drawingml/2006/main" xmlns:p="{office}presentationml/2006/main" '
              f'xmlns:r="{office}officeDocument/2006/relationships"')
    with ZipFile(path, "w") as archive:
        archive.writestr("ppt/presentation.xml", f"""<p:presentation {spaces}>
            <p:sldIdLst><p:sldId id="256" r:id="rId1"/></p:sldIdLst></p:presentation>""")
        archive.writestr("ppt/_rels/presentation.xml.rels", f"""<Relationships
            xmlns="{office}package/2006/relationships"><Relationship Id="rId1"
            Type="{office}officeDocument/2006/relationships/slide" Target="slides/slide1.xml"/></Relationships>""")
        archive.writestr("ppt/slides/slide1.xml", f"""<p:sld {spaces}><p:cSld><p:spTree><p:sp>
            <p:nvSpPr><p:cNvPr id="2" name="Text"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>
            <p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="952500" cy="952500"/></a:xfrm></p:spPr>
            <p:txBody><a:bodyPr/><a:p><a:r><a:t>Talk</a:t></a:r></a:p></p:txBody>
            </p:sp></p:spTree></p:cSld></p:sld>""")
    original = path.read_bytes()
    app = subprocess.Popen([binary, path], cwd=home)
    try:
        time.sleep(2)
        press("f6")
        expect("Slide 1")
        press("right")
        expect("Slide 1, object 1 of 1", "Talk")
        press("+ctrl s -ctrl ~2000 enter")
        copy = home / "talk - copy.pptx"
        for _ in range(70):
            if copy.is_file():
                break
            time.sleep(.1)
        with ZipFile(copy) as archive:
            root = ElementTree.fromstring(archive.read("ppt/slides/slide1.xml"))
            assert "Talk" in "".join(root.itertext())
        assert path.read_bytes() == original
        print("Slides protected the PowerPoint file and saved a copy", flush=True)
    finally:
        app.terminate()
        app.wait(timeout=5)


keyboard = subprocess.Popen([keys, "~130000"])
try:
    for program, suffix in (("slides", "rsslides"), ("writer", "cbdoc"), ("sheets", "xlsx")):
        exercise(program, suffix)
    protected_writer()
    protected_slides()
    protected_powerpoint()
finally:
    keyboard.terminate()
    keyboard.wait(timeout=5)
