// SPDX-License-Identifier: GPL-3.0-or-later
// Site Builder without its window: the file, the folder, undo, the pages and what they let through, pictures, and the look over a site.
using SiteBuilder;

string temp () { try { return DirUtils.make_tmp ("sitebuilder-XXXXXX"); } catch (Error e) { error ("%s", e.message); } }
string at (string folder, string name) { return Path.build_filename (folder, name); }
bool there (string folder, string name) { return FileUtils.test (at (folder, name), FileTest.EXISTS); }
string text_of (string folder, string name) { string s; try { FileUtils.get_contents (at (folder, name), out s); } catch (Error e) { error ("%s", e.message); } return s; }
string refusal (string text) { try { Site.from_text (text); } catch (Error e) { return e.message; } return ""; }
void clear (string dir) {
    try { var d = Dir.open (dir); unowned string? n; while ((n = d.read_name ()) != null) { var p = at (dir, n); if (FileUtils.test (p, FileTest.IS_DIR)) clear (p); else FileUtils.unlink (p); } } catch (Error e) { }
    DirUtils.remove (dir);
}
bool says (GenericArray<Finding> list, string words, bool must) {
    for (int i = 0; i < list.length; i++) if (words in list[i].words && list[i].must == must) return true;
    return false;
}
double light (string c) {
    double sum = 0;
    double[] by = { 0.2126, 0.7152, 0.0722 };
    for (int i = 0; i < 3; i++) {
        long v; long.try_parse (c.substring (1 + 2 * i, 2), out v, null, 16);
        double x = v / 255.0;
        sum += by[i] * (x <= 0.03928 ? x / 12.92 : Math.pow ((x + 0.055) / 1.055, 2.4));
    }
    return sum;
}

/// Makes a recording with GStreamer.
void fill (string how) throws Error {
    var line = Gst.parse_launch (how);
    line.set_state (Gst.State.PLAYING);
    var m = line.get_bus ().timed_pop_filtered (30 * Gst.SECOND, Gst.MessageType.EOS | Gst.MessageType.ERROR);
    line.set_state (Gst.State.NULL);
    assert (m != null && m.type == Gst.MessageType.EOS);
}
/// A file with its zeros taken out, so that it can be looked through as text.
string bytes_of (string path) {
    uint8[] d;
    try { FileUtils.get_data (path, out d); } catch (Error e) { error ("%s", e.message); }
    var b = new StringBuilder ();
    foreach (var c in d) if (c != 0) b.append_c ((char) c);
    return b.str;
}
/// Where it went, or "" when it was refused.
string bring (Recording r, Site s, string dir) {
    var loop = new MainLoop ();
    var to = "";
    r.add.begin (s, dir, (o, done) => {
        try { to = r.add.end (done); } catch (Error e) { print ("# %s\n", e.message); }
        loop.quit ();
    });
    loop.run ();
    return to;
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/file/round-trip", () => {
        try {
            var s = Starts.example ();
            s.pages[0].parts[0].values["words"] = "“Quotes” & <tags>\n\nünïcode ✓";
            s.cloth = "#005a9e";
            s.star = false;
            s.pages[1].in_menu = false;
            var back = Site.from_text (s.to_text ());
            assert (back.to_text () == s.to_text ());
            assert (back.cloth == "#005a9e" && !back.star && !back.pages[1].in_menu && back.pages[0].parts[1].place == "left");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/file/refused", () => {
        var head = "{\"format\":\"crimson-site-draft\",\"version\":1,\"name\":\"x\",\"pages\":";
        assert (refusal ("") != "" && refusal ("[]") != "" && refusal ("{") == "Its file is damaged");
        assert (refusal ("{\"format\":\"other\"}") == "It isn't a site made here");
        assert (refusal ("{\"format\":\"crimson-site-draft\"}").contains ("which version"));
        assert (refusal ("{\"format\":\"crimson-site-draft\",\"version\":2}").contains ("newer version"));
        assert (refusal (head + "[]}").contains ("no front page"));
        assert (refusal (head + "[{\"file\":\"a.html\"}]}").contains ("no front page"));
        foreach (var bad in new string[] { "../x.html", "a/b.html", "A.html", ".x.html", "style.css", "a.html\\n", "" })
            assert (refusal (head + "[{\"file\":\"index.html\"},{\"file\":\"" + bad + "\"}]}").contains ("isn't allowed"));
        assert (refusal (head + "[{\"file\":\"index.html\"},{\"file\":\"index.html\"}]}").contains ("isn't allowed"));
        assert (refusal (head + "[{\"file\":\"index.html\",\"parts\":[{\"kind\":\"cube\"}]}]}").contains ("“cube”"));
        assert (refusal (head + "[{\"file\":\"index.html\",\"parts\":[4]}]}") != "");
        try {
            // what a save would move or delete is only ever the site's own
            var s = Site.from_text (head + "[{\"file\":\"index.html\"}],\"cloth\":\"red;}\",\"media\":[\"../secret\",\"files/../x\",\"files/.x\",\"files/ok.pdf\"],\"written\":[\"../a.html\",\"/etc/x.html\",\"b.html\"]}");
            assert (s.media.length == 1 && s.media[0] == "files/ok.pdf" && s.written.length == 1 && s.cloth == "#c8102e");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/names", () => {
        assert (Site.slug ("Rent & repairs") == "rent-repairs");
        assert (Site.slug ("  The Tenants' Union!  ") == "the-tenants-union");
        assert (Site.slug ("¿?") == "page" && Site.slug ("") == "page");
        assert (Site.page_name (Site.slug (string.nfill (300, 'x')) + ".html"));
        var s = new Site ("x");
        assert (s.new_page ("Index", null).file == "page.html");
        s.pages.add (s.new_page ("Minutes", null));
        assert (s.new_page ("Minutes", null).file == "minutes-2.html");
        var dir = temp ();
        try { FileUtils.set_contents (at (dir, "notes.html"), "by hand"); } catch (Error e) { assert_not_reached (); }
        assert (s.new_page ("Notes", dir).file == "notes-2.html");
        clear (dir);
    });

    Test.add_func ("/page/words", () => {
        var s = new Site ("Ann & Co <b>");
        s.pages.add (new Page ("agenda.html", "Agenda"));
        var w = new Writer (s, s.pages[0], false);
        assert (w.rich ("One\ntwo\n\nThree") == "<p>One<br>two</p>\n<p>Three</p>\n");
        assert (w.rich ("Bring:\n- a pen\n- **your card**") == "<p>Bring:</p>\n<ul><li>a pen</li><li><b>your card</b></li></ul>\n");
        assert (w.rich ("<script>alert(1)</script>") == "<p>&lt;script&gt;alert(1)&lt;/script&gt;</p>\n");
        assert (w.rich ("See [the agenda](agenda.html).") == "<p>See <a href=\"agenda.html\">the agenda</a>.</p>\n");
        assert (w.rich ("At https://example.org/a?b=1&c=2.") == "<p>At <a href=\"https://example.org/a?b=1&amp;c=2\">https://example.org/a?b=1&amp;c=2</a>.</p>\n");
        assert (w.rich ("[x](javascript:alert) [y](gone.html) [z](https://a\"b)") == "<p>x y z</p>\n");
        assert (w.rich ("2 ** 3 ** 4") == "<p>2 ** 3 ** 4</p>\n" && w.rich ("") == "");
        foreach (var bad in new string[] { "javascript:x", "data:text/html,x", "file:///etc/passwd", "../x", "files/../x", "crimson-site://1/", "http://a b", "/x" }) assert (w.address (bad) == "");
        foreach (var good in new string[] { "https://example.org", "mailto:a@example.org", "files/budget.csv", "agenda.html", "crimson-site://0000000000000000000000000000000000000000/" }) assert (w.address (good) == good);
        assert ("<h1>Ann &amp; Co &lt;b&gt;</h1>" in w.document () && "<title>Ann &amp; Co &lt;b&gt;</title>" in w.document ());
    });

    Test.add_func ("/page/example", () => {
        var s = Starts.example ();
        var front = new Writer (s, s.pages[0], false).document ();
        foreach (var part in new string[] { "<time class=\"leaf\" datetime=\"2027-01-14\"><span class=\"month\">January 2027</span> <span class=\"day\">14</span> <span class=\"weekday\">Thursday</span>",
            "<a class=\"key\" href=\"agenda.html\">Read the agenda</a>", "<section id=\"notices\">", "<details open>", "<time datetime=\"2026-12-29\">Tue 29 Dec</time>", "<div class=\"columns\">",
            "<a href=\"index.html\" aria-current=\"page\">Homepage</a>", "class=\"under\" href=\"#who-to-ask\"", "<dt>Dues and expenses</dt> <dd>Treasurer</dd>" }) { if (!(part in front)) print ("missing %s\n", part); assert (part in front); }
        // one h1, and nothing of the editor
        foreach (var p in new Page[] { s.pages[0], s.pages[1] }) {
            var h = new Writer (s, p, false).document ();
            assert (h.split ("<h1").length == 2);
            assert (!("data-" in h) && !("contenteditable" in h) && !("<script" in h) && !("style=" in h));
        }
        assert ("<main id=\"main\" class=\"reading\">" in new Writer (s, s.pages[1], false).document ());
    });

    Test.add_func ("/page/empty-parts", () => {
        // a new site publishes none of what it says goes in it
        for (int i = 0; i < Starts.LIST.length[0]; i++) {
            var s = Starts.make ("New", i);
            var h = new Writer (s, s.pages[0], false).document ();
            assert (!("<section" in h) && !("<figure" in h) && !("columns" in h) && !("#" in h.replace ("#main", "")));
            assert (i == 2 || "data-hint" in new Writer (s, s.pages[0], true).body ());
        }
        // two parts of one name have two places
        var s = new Site ("x");
        foreach (var t in new string[] { "Rent", "Rent", "Main" }) { var p = Part.fresh ("words"); p.values["title"] = t; p.values["words"] = "w"; s.pages[0].parts.add (p); }
        var h = new Writer (s, s.pages[0], false).document ();
        assert ("id=\"rent\"" in h && "id=\"rent-2\"" in h && "id=\"main-2\"" in h);
    });

    Test.add_func ("/colours", () => {
        // white words show on each, and each shows as a link on the lower, darker end of the light page
        for (int i = 0; i < Site.COLOURS.length[0]; i++) {
            assert (1.05 / (light (Site.COLOURS[i, 1]) + 0.05) >= 4.5);
            assert ((light ("#e8e8ec") + 0.05) / (light (Site.COLOURS[i, 1]) + 0.05) >= 4.5);
        }
        var s = new Site ("x");
        s.cloth = "#005a9e";
        s.accent = "#0b6a0b";
        var css = Writer.style (s);
        assert ("--cloth: #005a9e;" in css && "--accent: #0b6a0b;" in css && "--cloth: #000;" in css && "figcaption" in css);
    });

    Test.add_func ("/folder", () => {
        try {
            var dir = temp ();
            var home = at (dir, "sites");
            var folder = Site.free_folder (home, "Millbrook Branch");
            assert (folder == at (home, "millbrook-branch"));
            var s = Starts.example ();
            FileUtils.set_contents (at (dir, "Budget (draft).CSV"), "a,b");
            FileUtils.set_contents (at (dir, "run.js"), "1");
            DirUtils.create_with_parents (folder, 0755);
            var paper = s.add_document (folder, at (dir, "Budget (draft).CSV"));
            assert (paper == "files/budget-draft.csv");
            assert (s.add_document (folder, at (dir, "Budget (draft).CSV")) == "files/budget-draft-2.csv");
            try { s.add_document (folder, at (dir, "run.js")); assert_not_reached (); } catch (Trouble e) { }
            var v = new Values ();
            v["title"] = "Budget";
            v["link"] = paper;
            s.pages[0].parts[4].entries.add (v);
            s.save (folder);
            foreach (var n in new string[] { "index.html", "agenda.html", "style.css", "stitch.svg", paper, Site.SOURCE }) assert (there (folder, n));
            // the copy nothing links to is kept out of what's published
            assert (!there (folder, "files/budget-draft-2.csv") && there (folder, ".unused/files/budget-draft-2.csv"));
            assert (Site.free_folder (home, "Millbrook Branch") == at (home, "millbrook-branch-2"));

            // as much as Crimson Online takes, and no more (empty files that say they're large)
            Date today;
            Writer.day ("2027-01-02", out today);
            foreach (var size in new int[] { 1900, 2001 }) {
                Posix.close (Posix.creat (at (folder, "large.bin"), 0644));
                assert (Posix.truncate (at (folder, "large.bin"), (Posix.off_t) size << 20) == 0);
                assert (says (Review.of (s, folder, today), "up to 2 GB", true) == (size > 2000));
            }
            FileUtils.unlink (at (folder, "large.bin"));

            // a page and a paper taken out go, what somebody put there stays, and undo brings them back
            FileUtils.set_contents (at (folder, "mine.html"), "by hand");
            var h = new History ();
            s = Site.load (folder);
            h.before (s);
            s.pages.remove_index (1);
            s.pages[0].parts[4].entries.remove_index (1);
            s.save (folder);
            assert (!there (folder, "agenda.html") && !there (folder, paper) && there (folder, "mine.html"));
            assert (!("agenda.html" in text_of (folder, "index.html")));
            s = h.undo (s);
            s.save (folder);
            assert (there (folder, "agenda.html") && there (folder, paper) && text_of (folder, paper) == "a,b" && there (folder, "mine.html"));
            s = h.redo (s);
            assert (s.pages.length == 1 && !h.can_redo && h.can_undo);
            clear (dir);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/undo", () => {
        var s = new Site ("");
        var h = new History ();
        foreach (var t in new string[] { "a", "ab", "abc" }) { h.before (s, "name"); s.name = t; }
        h.rest ();
        h.before (s, "name");
        s.name = "abcd";
        s = h.undo (s);
        assert (s.name == "abc");
        s = h.undo (s);
        assert (s.name == "" && !h.can_undo && h.undo (s) == null);
        s = h.redo (h.redo (s));
        assert (s.name == "abcd" && !h.can_redo);
        for (int i = 0; i < 300; i++) { h.before (s); s.name = i.to_string (); }
        int n = 0;
        while (h.can_undo) { s = h.undo (s); n++; }
        assert (n == 200);
    });

    Test.add_func ("/pictures", () => {
        try {
            var dir = temp ();
            var s = new Site ("x");
            // a photo that says how it was held and where it was taken
            var p = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, 2000, 1000);
            p.fill (0x336699ff);
            uint8[] jpeg;
            p.save_to_buffer (out jpeg, "jpeg");
            uint8[] exif = { 0xFF, 0xE1, 0, 0, 'E', 'x', 'i', 'f', 0, 0, 'I', 'I', 42, 0, 8, 0, 0, 0, 1, 0, 0x12, 1, 3, 0, 1, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0, 'S', 'E', 'C', 'R', 'E', 'T' };
            exif[3] = (uint8) (exif.length - 2);
            var all = new ByteArray ();
            all.append (jpeg[0:2]);
            all.append (exif);
            all.append (jpeg[2:jpeg.length]);
            FileUtils.set_data (at (dir, "IMG 1.JPG"), all.data);
            string size;
            var to = Picture.add (s, dir, at (dir, "IMG 1.JPG"), out size);
            assert (to == "pictures/img-1.jpg" && size == "800x1600");
            uint8[] got;
            FileUtils.get_data (at (dir, to), out got);
            for (int i = 0; i + 5 < got.length; i++) assert (!(got[i] == 'S' && got[i + 1] == 'E' && got[i + 2] == 'C' && got[i + 3] == 'R') && !(got[i] == 'E' && got[i + 1] == 'x' && got[i + 2] == 'i' && got[i + 3] == 'f'));
            FileUtils.set_contents (at (dir, "not.png"), "words");
            try { Picture.add (s, dir, at (dir, "not.png"), out size); assert_not_reached (); } catch (Error e) { }
            assert (s.media.length == 1);

            var part = Part.fresh ("picture");
            part.values["picture"] = to;
            part.values["size"] = "800x1600";
            part.values["alt"] = "The hall \"in\" snow";
            s.pages[0].parts.add (part);
            assert ("<img src=\"pictures/img-1.jpg\" width=\"800\" height=\"1600\" alt=\"The hall &quot;in&quot; snow\">" in new Writer (s, s.pages[0], false).body ());
            clear (dir);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/recordings", () => {
        try {
            unowned string[]? none = null;
            Gst.init (ref none);
            var dir = temp ();
            var s = new Site ("x");
            // a film as a phone makes one: held upright, and saying where it was
            var tags = "taginject tags=\"title=SECRETNAME,geo-location-name=SECRETPLACE,comment=SECRETWORDS\"";
            fill (("qtmux name=m ! filesink location=\"%s\"  videotestsrc num-buffers=100 ! video/x-raw,width=1920,height=1080,framerate=50/1 ! " + tags
                + " ! jpegenc ! m.  audiotestsrc num-buffers=94 samplesperbuffer=1024 ! audio/x-raw,rate=48000,channels=2 ! " + tags + " ! opusenc ! m.").printf (at (dir, "My film.mov")));
            // (its first track's turn, a quarter round, 40 bytes after the name of its header)
            uint8[] raw, quarter = { 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x04, 0x38, 0, 0, 0, 0, 0, 0, 0x40, 0, 0, 0 };
            FileUtils.get_data (at (dir, "My film.mov"), out raw);
            int head = 0;
            while (!(raw[head] == 't' && raw[head + 1] == 'k' && raw[head + 2] == 'h' && raw[head + 3] == 'd')) head++;
            for (int i = 0; i < quarter.length; i++) raw[head + 44 + i] = quarter[i];
            FileUtils.set_data (at (dir, "My film.mov"), raw);
            assert ("SECRETNAME" in bytes_of (at (dir, "My film.mov")));
            var film = new Recording (at (dir, "My film.mov"), true);
            var made = bring (film, s, dir);
            assert (made == "media/my-film.webm" && film.size == "720x1280" && film.seconds == 2);
            var got = bytes_of (at (dir, "media/my-film.webm"));
            assert (got.length > 1000 && !("SECRET" in got) && "webm" in got && "V_VP8" in got && "A_OPUS" in got);
            // its sound by itself, as a recording
            var sound = new Recording (at (dir, "My film.mov"), false);
            assert (bring (sound, s, dir) == "media/my-film.ogg" && sound.size == "" && sound.seconds == 2);
            got = bytes_of (at (dir, "media/my-film.ogg"));
            assert (!("SECRET" in got) && "OpusHead" in got);
            // and what can't be one
            FileUtils.set_contents (at (dir, "words.mp4"), "words");
            FileUtils.set_contents (at (dir, "list.m3u8"), "#EXTM3U\n#EXT-X-TARGETDURATION:9\n#EXTINF:9,\nhttp://127.0.0.1:9/a.ts\n#EXT-X-ENDLIST\n");
            foreach (var bad in new string[] { "words.mp4", "list.m3u8", "nothing.mp4", "media/my-film.ogg" }) assert (bring (new Recording (at (dir, bad), true), s, dir) == "");
            var dropped = new Recording (at (dir, "My film.mov"), true);
            dropped.stop.cancel ();
            assert (bring (dropped, s, dir) == "" && !there (dir, ".unused/coming.webm") && s.media.length == 2);
            clear (dir);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/captions", () => {
        var said = "";
        assert (Captions.read ("1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>Tom & Ana</i>\r\n\r\n2\r\n00:00:03,000 --> 00:00:04,000\r\n{\\an8}5 < 6\r\n", out said)
            == "WEBVTT\n\n00:00:01.000 --> 00:00:02.500\nTom &amp; Ana\n\n00:00:03.000 --> 00:00:04.000\n5 &lt; 6\n" && said == "Tom & Ana 5 < 6");
        assert (Captions.read ("WEBVTT\n\nNOTE by Sam\n\nSTYLE\n::cue { background: url(x) }\n\n01:02.000 --> 01:03.000 line:0\nHello", out said) == "WEBVTT\n\n00:01:02.000 --> 00:01:03.000\nHello\n" && said == "Hello");
        assert (Captions.read ("only words", out said) == "" && Captions.read ("", out said) == "");
        try {
            var dir = temp ();
            var s = new Site ("x");
            FileUtils.set_data (at (dir, "old.srt"), "1\n00:00:01,000 --> 00:00:02,000\nCaf\xe9\n".data);
            assert (Captions.add (s, dir, at (dir, "old.srt"), out said) == "media/old.vtt" && said == "Café");

            var film = Part.fresh ("video");
            assert (film.blank);
            film.values["file"] = "media/a.webm";
            film.values["size"] = "720x1280";
            film.values["alt"] = "The \"new\" hall";
            film.values["captions"] = "media/old.vtt";
            film.values["words"] = "Welcome";
            s.pages[0].parts.add (film);
            var sound = Part.fresh ("sound");
            sound.values["file"] = "media/a.ogg";
            sound.values["title"] = "The song";
            sound.values["plain"] = "yes";
            s.pages[0].parts.add (sound);
            var h = new Writer (s, s.pages[0], false).document ();
            assert ("<video controls preload=\"metadata\" src=\"media/a.webm\" width=\"720\" height=\"1280\" aria-label=\"The &quot;new&quot; hall\"><track kind=\"captions\" src=\"media/old.vtt\" srclang=\"en\" label=\"Captions\" default></video>" in h);
            assert ("<audio controls preload=\"metadata\" src=\"media/a.ogg\" aria-label=\"The song\"></audio>" in h && h.split ("What's said").length == 2 && !("autoplay" in h));
            assert (s.uses ("media/old.vtt") && s.uses ("media/a.ogg") && Site.from_text (s.to_text ()).to_text () == s.to_text ());

            Date today;
            Writer.day ("2027-01-02", out today);
            assert (!says (Review.of (s, null, today), "", true));
            assert (says (Review.of (s, dir, today), "The file of “The song” on the front page is gone", true));
            foreach (var k in new string[] { "alt", "words", "captions" }) film.values[k] = "";
            sound.values["plain"] = "";
            var found = Review.of (s, null, today);
            assert (says (found, "“Video” on the front page doesn't say what it shows", true) && says (found, "“Video” on the front page has nothing for people who can't hear", true) && says (found, "has no captions", false));
            assert (says (found, "“The song” on the front page has nothing for people who can't hear", true));
            clear (dir);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/review", () => {
        Date today;
        assert (Writer.day ("2027-01-02", out today) && !Writer.day ("2027-02-30", out today) && !Writer.day ("soon", out today));
        assert (Writer.day ("2027-01-02", out today));
        var s = Starts.example ();
        assert (Review.of (s, null, today).length == 0);
        Date later;
        Writer.day ("2027-02-01", out later);
        assert (says (Review.of (s, null, later), "has passed", false));
        assert (says (Review.of (new Site (""), null, today), "no name", true) && says (Review.of (new Site ("x"), null, today), "front page is empty", true));
        var p = s.pages[0].parts;
        p[1].entries[0]["words"] = "Write to ana@example.org";
        assert (says (Review.of (s, null, today), "an email address", false));
        p[1].entries[0]["words"] = "Call (555) 010-4477 now";
        assert (says (Review.of (s, null, today), "a phone number", false));
        p[1].entries[0]["words"] = "From 2026-12-22 to 2027-01-04, 1200 of 3400 came. [Gone](gone.html)";
        var found = Review.of (s, null, today);
        assert (!says (found, "phone number", false) && says (found, "“Gone” on the front page has a link that goes nowhere", true));
        p[1].entries[0]["words"] = "";
        s.pages.remove_index (1);           // the agenda
        assert (says (Review.of (s, null, today), "“Read the agenda” on the front page has a link that goes nowhere", true));
        var pic = Part.fresh ("picture");
        pic.values["picture"] = "pictures/a.jpg";
        p.add (pic);
        assert (says (Review.of (s, null, today), "doesn't say what it shows", true));
        pic.values["plain"] = "yes";
        assert (!says (Review.of (s, null, today), "doesn't say what it shows", true));
        assert (says (Review.of (s, "/nowhere", today), "is gone", true));
    });

    return Test.run ();
}
