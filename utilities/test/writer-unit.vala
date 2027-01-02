// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/writer/native-saves", () => {
        try {
            var dir = DirUtils.make_tmp ("writer-saving-XXXXXX");
            var original = Path.build_filename (dir, "original.cbdoc");
            var copy = Path.build_filename (dir, "copy.cbdoc");
            var old = """{ "format": "crimson-document", "blocks": [], "title": "Old" }""";
            FileUtils.set_contents (original, old);
            var first = wdoc_open (original);
            var second = wdoc_open (original);
            assert (first.title == "Old" && Crimson.Core.read_text (original) == old);
            var undo = first.copy ();
            first.title = "New";
            assert (FileUtils.chmod (original, 0664) == 0);
            wdoc_save (first, original);
            Posix.Stat access;
            assert (Posix.stat (original, out access) == 0 && (access.st_mode & 0777) == 0664);
            assert (wdoc_open (original).title == "New");
            second.title = "Other";
            try { wdoc_save (second, original); assert_not_reached (); }
            catch (Crimson.Core.DocumentError.CHANGED e) { }
            assert (wdoc_open (original).title == "New");
            wdoc_save (second, copy);
            assert (wdoc_open (copy).title == "Other");
            wdoc_save (undo, original);
            assert (wdoc_open (original).title == "Old");
            var reviewed = new Crimson.Core.WorkingFile.loaded (copy, Crimson.Core.read_text (copy));
            second.title = "Changed during confirmation";
            wdoc_save (second, copy);
            try { wdoc_save (undo, copy, reviewed); assert_not_reached (); }
            catch (Crimson.Core.DocumentError.CHANGED e) { }
            assert (wdoc_open (copy).title == second.title);
            wdoc_save (undo, original);
            reviewed = new Crimson.Core.WorkingFile.loaded (copy, Crimson.Core.read_text (copy));
            wdoc_save (undo, copy, reviewed);
            var stable = Crimson.Core.read_text (copy);
            wdoc_save (undo, copy);
            assert (wdoc_open (copy).title == "Old" && Crimson.Core.read_text (copy) == stable);
            FileUtils.unlink (copy);
            try { wdoc_save (undo, copy); assert_not_reached (); }
            catch (Crimson.Core.DocumentError.CHANGED e) { }
            assert (!FileUtils.test (copy, FileTest.EXISTS));
            assert (FileUtils.unlink (original) == 0 && DirUtils.remove (dir) == 0);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/writer/native-input", () => {
        try {
            var dir = DirUtils.make_tmp ("writer-invalid-XXXXXX");
            var file = Path.build_filename (dir, "input.cbdoc");
            FileUtils.set_data (file, { 65, 0, 66 });
            try { wdoc_open (file); assert_not_reached (); }
            catch (IOError.INVALID_DATA e) { }
            var future = """{"format":"crimson-document","version":2,"blocks":[]}""";
            FileUtils.set_contents (file, future);
            try { wdoc_open (file); assert_not_reached (); }
            catch (Crimson.Core.DocumentError.NEWER_VERSION e) { }
            assert (Crimson.Core.read_text (file) == future);
            assert (cbdoc_parse ("""{"format":"crimson-document","version":"1","blocks":[]}""") == null);
            assert (cbdoc_parse ("""{"format":"crimson-document","blocks":{}}""") == null);
            assert (cbdoc_parse ("""{"format":"crimson-document","blocks":[null]}""") == null);
            // A malformed row, cell or run must never become an empty paragraph on the next save.
            foreach (var block in new string[] {
                """{"runs":{}}""", """{"runs":[null]}""", """{"runs":[{"t":42}]}""",
                """{"runs":[{"t":"words","b":"yes"}]}""", """{"runs":[{"size":[],"t":"words"}]}""",
                """{"level":false}""", """{"spacing":"1.2"}""", """{"table":[{}]}""",
                """{"table":[[false]]}""", """{"table":[[{"runs":"bad"}]]}""",
                """{"image":{},"w":50}""", """{"image":"AQ==","w":{}}"""
            }) {
                var broken = """{"format":"crimson-document","blocks":[%s]}""".printf (block);
                FileUtils.set_contents (file, broken);
                try { wdoc_open (file); assert_not_reached (); }
                catch (WriterError.UNREADABLE e) { }
                assert (cbdoc_parse (broken) == null && Crimson.Core.read_text (file) == broken);
            }
            assert (cbdoc_parse ("""{"format":"crimson-document","pageNumbers":[],"blocks":[]}""") == null);
            FileUtils.set_contents (file, """{"format":"crimson-document","blocks":[]}""");
            assert (wdoc_open (file).paper_label () == "A4");
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/writer/editing", () => {
        var p = new WPara.of_text ("Minutes of the meeting");
        p.format (0, 7, (r) => { r.bold = true; });
        eq ("%u %s".printf (p.runs.length, p.runs[0].text), "2 Minutes", "formatting a range splits the run");
        yes (p.all_have (0, 7, "bold") && !p.all_have (0, 10, "bold"), "bold across all, or not");
        p.insert (7, "!", p.format_at (7));
        yes (p.runs[0].text == "Minutes!" && p.runs[0].bold, "typing at the end of a bold word carries on bold");
        var tail = p.split_at (9);
        eq (p.text () + "|" + tail.text (), "Minutes! |of the meeting", "Enter cuts the paragraph in two");
        p.append (tail);
        eq (p.text (), "Minutes! of the meeting", "Backspace at the start joins them again");
        p.remove_range (7, 1);
        eq (p.text (), "Minutes of the meeting", "a range deleted");
        p.format (0, p.length (), (r) => { r.bold = false; });
        eq ("%u".printf (p.runs.length), "1", "runs in the same format merge");
        var u = new WPara.of_text ("Café naïve");
        u.format (0, 5, (r) => { r.italic = true; });
        eq (u.runs[0].text, "Café", "byte offsets keep whole characters");
        int w, c;
        var d = WDoc.empty ();
        d.blocks[0].para = new WPara.of_text ("Thirty-one members  from nine buildings");
        d.counts (out w, out c);
        eq ("%d %d".printf (w, c), "5 39", "words and characters");
        eq (wcolor ("#ABC"), "#aabbcc", "short colours");
        eq (wcolor ("rgb(200, 16, 46)"), "#c8102e", "rgb() colours");
        yes (wcolor ("nonsense") == null, "not a colour");
    });

    Test.add_func ("/writer/protected-imports", () => {
        try {
            var dir = DirUtils.make_tmp ("writer-protected-XXXXXX");
            foreach (var ext in new string[] { "odt", "docx" }) {
                var src = Path.build_filename (dir, "source." + ext);
                var copy = Path.build_filename (dir, "copy." + ext);
                var z = new WZip (src);
                if (ext == "docx") {
                    z.add ("word/document.xml", """<a:document xmlns:a="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><a:body><a:p><a:ins><a:r><a:t>Hello</a:t></a:r></a:ins></a:p></a:body></a:document>""".data);
                    z.add ("word/comments.xml", "<comments/>".data);
                    z.add ("word/header1.xml", "<header><fldSimple/></header>".data);
                } else {
                    z.add ("content.xml", """<document xmlns:t="urn:oasis:names:tc:opendocument:xmlns:text:1.0"><body><text><t:p>Hello<annotation/><t:date/><t:change-start/></t:p></text></body></document>""".data);
                }
                z.close ();
                uint8[] before, after;
                FileUtils.get_data (src, out before);
                var d = wdoc_open (src).copy ();
                eq (d.import_loss, "comments, tracked changes, dynamic fields", ext + " identifies unsupported content");
                d.title = "Edited";
                try { wdoc_save (d, src); error ("overwrote import"); } catch (IOError.EXISTS e) {}
                wdoc_save (d, copy);
                var back = wdoc_open (copy);
                eq (back.import_loss, "", "ordinary footer is supported");
                eq (back.title, "Edited", "saved edits");
                yes (back.plain_text ().contains ("Hello"), "retained supported text");
                try { wdoc_save (back, src); error ("overwrote original from copy"); } catch (IOError.EXISTS e) {}
                FileUtils.get_data (src, out after);
                yes (before.length == after.length && Memory.cmp (before, after, before.length) == 0, "original bytes unchanged");
                FileUtils.remove (src);
                FileUtils.remove (copy);
            }
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/writer/formats", () => {
        string dir;
        try { dir = DirUtils.make_tmp ("writer-XXXXXX"); }
        catch (FileError e) { error ("%s", e.message); }
        // one document with a bit of everything
        var d = new WDoc ();
        d.title = "Minutes";
        var h = new WPara.of_text ("Minutes of the general meeting", WStyle.H1);
        d.blocks.add (new WBlock.of (h));
        var p = new WPara.of_text ("The landlord has answered none of the requests.");
        p.align = WAlign.JUSTIFY;
        p.format (4, 8, (r) => { r.bold = true; r.color = "#c8102e"; });
        p.format (13, 3, (r) => { r.italic = true; });
        d.blocks.add (new WBlock.of (p));
        var l1 = new WPara.of_text ("to send one letter");
        l1.list = WList.BULLET;
        var l2 = new WPara.of_text ("signed by every tenant");
        l2.list = WList.BULLET;
        l2.level = 1;
        var n1 = new WPara.of_text ("first");
        n1.list = WList.NUMBER;
        d.blocks.add (new WBlock.of (l1));
        d.blocks.add (new WBlock.of (l2));
        d.blocks.add (new WBlock.of (n1));
        var t = new WBlock.table (2, 3);
        t.header_row = true;
        t.rows[0][0] = new WPara.of_text ("Flat");
        t.rows[1][1] = new WPara.of_text ("Damp in the bedroom");
        d.blocks.add (t);
        var link = new WPara.of_text ("See the council's page.");
        link.format (4, 9, (r) => { r.link = "https://example.org/council"; });
        d.blocks.add (new WBlock.of (link));
        var brk = new WBlock (); brk.kind = WKind.BREAK; d.blocks.add (brk);
        var q = new WPara.of_text ("No money without a vote.", WStyle.QUOTE);
        d.blocks.add (new WBlock.of (q));
        // a 2×1 PNG
        uint8[] png = { 0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 2, 0, 0, 0, 1, 8, 2, 0, 0, 0 };
        var img = new WBlock (); img.kind = WKind.IMAGE; img.image = new Bytes (png); img.img_w = 144; img.img_h = 72;
        d.blocks.add (img);
        d.ensure_valid ();
        int iw, ih;
        yes (wimage_size (img.image, out iw, out ih) && iw == 2 && ih == 1, "a PNG's size from its header");

        foreach (var ext in new string[] { "cbdoc", "odt", "docx", "html", "md" }) {
            var f = Path.build_filename (dir, "minutes." + ext);
            try { wdoc_save (d, f); } catch (Error e) { error ("saving %s: %s", ext, e.message); }
            WDoc back;
            try { back = wdoc_open (f); } catch (Error e) { error ("opening %s: %s", ext, e.message); }
            if (ext != "odt") FileUtils.remove (f);
            eq (back.import_loss, "", "supported " + ext);
            var paras = back.all_paras ();
            var texts = new StringBuilder ();
            foreach (var x in paras) if (x.text () != "") texts.append (x.text ()).append ("|");
            yes (texts.str.contains ("Minutes of the general meeting|The landlord has answered none of the requests.|to send one letter|signed by every tenant|first|"),
                 "%s: the words come back in order: %s".printf (ext, texts.str));
            yes (texts.str.contains ("Damp in the bedroom"), ext + ": the table's cells");
            WPara? heading = null, body = null, nested = null, quote = null;
            WBlock? table = null;
            int pictures = 0, breaks = 0;
            foreach (var b in back.blocks) {
                if (b.kind == WKind.TABLE) table = b;
                if (b.kind == WKind.IMAGE) pictures++;
                if (b.kind == WKind.BREAK) breaks++;
                if (b.kind != WKind.PARA) continue;
                var tx = b.para.text ();
                if (tx.has_prefix ("Minutes of")) heading = b.para;
                if (tx.has_prefix ("The landlord")) body = b.para;
                if (tx.has_prefix ("signed")) nested = b.para;
                if (tx.has_prefix ("No money")) quote = b.para;
            }
            yes (heading != null && heading.style == WStyle.H1, ext + ": a heading stays a heading");
            yes (nested != null && nested.list == WList.BULLET && nested.level == 1, ext + ": a list item keeps its level");
            yes (table != null && table.rows.length == 2 && table.columns () == 3, ext + ": the table's shape");
            if (ext == "md") continue;     // Markdown keeps words, headings, lists and tables only
            yes (body != null && body.run_at (5) != null && body.run_at (5).bold, ext + ": bold");
            yes (body.run_at (14) != null && body.run_at (14).italic, ext + ": italic");
            eq (body.run_at (5).color, "#c8102e", ext + ": a colour");
            yes (body.align == WAlign.JUSTIFY, ext + ": justified");
            yes (quote != null && quote.style == WStyle.QUOTE, ext + ": a quote");
            yes (pictures == 1, ext + ": the picture");
            var lp = back.blocks[0];
            foreach (var b in back.blocks) if (b.kind == WKind.PARA && b.para.text ().has_prefix ("See")) lp = b;
            eq (lp.para.run_at (6) != null ? lp.para.run_at (6).link : null, "https://example.org/council", ext + ": a link");
            if (ext != "html") yes (breaks == 1, ext + ": the page break");
            if (ext != "html") yes (table.header_row, ext + ": the header row");
        }
        // the page: US Letter unless told otherwise, and each paper either way up in every format with pages
        yes (WDoc.empty ().letter && !WDoc.empty ().landscape && wdoc_from_text ("a").letter, "a new document is US Letter, upright");
        foreach (var ext in new string[] { "cbdoc", "odt", "docx" })
            for (int i = 0; i < 4; i++) {
                var f = Path.build_filename (dir, "page%d.%s".printf (i, ext));
                d.letter = i % 2 == 0;
                d.landscape = i >= 2;
                eq (d.copy ().paper_label (), d.paper_label (), "a copy (Undo's) keeps the page");
                yes (d.landscape == (d.page_width > d.page_height), "a page on its side is wider than it's high");
                try {
                    wdoc_save (d, f);
                    eq (wdoc_open (f).paper_label (), d.paper_label (), ext + ": the paper and which way it lies");
                    FileUtils.remove (f);
                } catch (Error e) { error ("%s: %s", ext, e.message); }
            }
        // documents from before there was an orientation, or a paper
        yes (cbdoc_parse ("{\"format\":\"crimson-document\",\"paper\":\"letter\",\"blocks\":[]}").paper_label () == "US Letter", "an older document stays upright");
        eq (cbdoc_parse ("{\"format\":\"crimson-document\",\"blocks\":[]}").paper_label (), "A4", "one that names no paper stays A4");
        // an OpenDocument file starts with its type, uncompressed, as the standard asks
        try {
            uint8[] raw;
            var odt = Path.build_filename (dir, "minutes.odt");
            FileUtils.get_data (odt, out raw);
            FileUtils.remove (odt);
            // the zip's first entry: stored (method 0), named mimetype at byte 30, its content right after it
            var head = new StringBuilder ();
            if (raw.length > 77) head.append_len ((string) raw[30:77], 47);
            yes (raw.length > 77 && raw[8] == 0 && raw[9] == 0 && head.str == "mimetypeapplication/vnd.oasis.opendocument.text",
                 "the .odt's mimetype comes first, stored: «%s»".printf (head.str));
        } catch (Error e) { error ("%s", e.message); }
        // text and Markdown
        var md = wdoc_from_markdown ("# Agenda\n\n1. Repairs\n2. **The fund**, [notes](https://example.org)\n\n> Quoted\n\n```\ncode line\n```\n");
        eq (md.blocks[0].para.style == WStyle.H1 ? md.blocks[0].para.text () : "", "Agenda", "a Markdown heading");
        yes (md.blocks[2].para.list == WList.NUMBER && md.blocks[2].para.runs[0].bold, "a numbered item with bold");
        eq (md.blocks[2].para.run_at (md.blocks[2].para.length () - 2).link, "https://example.org", "a Markdown link");
        var txt = wdoc_from_text ("one\ntwo\n");
        eq ("%u".printf (txt.blocks.length), "2", "a text file's lines, no empty one at the end");
        yes (DirUtils.remove (dir) == 0, "all format fixtures removed");
    });

    Test.add_func ("/writer/damaged-archive", () => {
        try {
            var dir = DirUtils.make_tmp ("writer-damaged-XXXXXX");
            var bad = Path.build_filename (dir, "bad.docx");
            FileUtils.set_contents (bad, "not a zip");
            try {
                wdoc_open (bad);
                error ("a damaged .docx opened");
            } catch (WriterError.UNREADABLE e) {
                // The shared ZIP reader must preserve Writer's error domain.
            }
            FileUtils.remove (bad);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });

    return Test.run ();
}
