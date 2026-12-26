// SPDX-License-Identifier: GPL-3.0-or-later
// Encyclopedia's model: ZIM files read, also damaged ones, searches, the library, and Kiwix's lists and downloads
// through a stand-in server on this computer (no network in tests).
using Encyclopedia;

string dir;

void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}
void yes (bool ok, string what) { if (!ok) error ("%s", what); }

string at (string name) { return Path.build_filename (dir, name); }

Book example () {
    try {
        if (!FileUtils.test (at ("example.zim"), FileTest.EXISTS)) Example.write (at ("example.zim"));
        return new Book (at ("example.zim"));
    } catch (Error e) { error ("%s", e.message); }
}

string titles (GenericArray<Found> list) {
    string[] s = {};
    for (int i = 0; i < list.length; i++) s += list[i].title + (list[i].other_name != "" ? " (" + list[i].other_name + ")" : "");
    return string.joinv (" | ", s);
}

void test_reading () {
    var b = example ();
    eq (b.title, "Example encyclopedia", "title");
    eq (b.name, "example_en_all", "name");
    eq (b.month_text, "December 2026", "edition");
    yes (b.articles == 8, "articles counted");
    try {
        var e = b.zim.find ("Bread");
        yes (e != null && e.is_page, "an article found by its address");
        yes (b.zim.text (e).contains ("yeast makes the dough rise"), "a packed article's text");
        var r = b.zim.find ("Encyclopædia");
        yes (r != null && r.redirect, "a redirect found");
        eq (b.zim.resolve (r).path, "Encyclopedia", "and followed");
        yes (b.zim.text (b.zim.find ("pictures/books.svg")).has_prefix ("<svg"), "a picture that isn't packed");
        yes (b.zim.find ("Breadx") == null && b.zim.find ("") == null && b.zim.find ("zzz") == null, "what isn't there");
        eq (b.zim.main_page ().path, "Encyclopedia", "the first page");
        for (int i = 0; i < 40; i++) yes (b.zim.any_page ().is_page, "a page by chance");
        yes (b.by_chance (4).length == 4, "four by chance");
    } catch (Error e) { error ("%s", e.message); }
}

void test_search () {
    var b = example ();
    try {
        eq (titles (b.by_name ("encyclopedia", 10)), "Encyclopedia", "whatever the case");
        eq (titles (b.by_name ("STEAM E", 10)), "Steam engine", "an unfinished word, in capitals");
        eq (titles (b.by_name ("  low   tide ", 10)), "Tide (Low tide)", "another name, with stray spaces");
        eq (titles (b.by_name ("press", 10)), "Printing press", "a word inside a name");
        eq (titles (b.by_name ("8-hour", 10)), "Eight-hour day (8-hour day)", "a name with a figure");
        eq (titles (b.by_name ("qqq", 10)), "", "nothing");
        eq (titles (b.by_name ("", 10)), "", "nothing typed");
        yes (b.searches_text, "it has an index of the texts");
        var f = b.by_text ("condenser coal", 10);
        eq (titles (f), "Steam engine", "words in an article");
        var marked = f[0].words.replace ("\x01", "[").replace ("\x02", "]");
        yes (marked.contains ("[condenser]") && marked.contains ("[coal]"), "and where: " + marked);
        eq (titles (b.by_text ("condensers", 10)), "Steam engine", "another form of the word");
        eq (titles (b.by_text ("(coal\" -mines", 10)), "Steam engine", "signs aren't commands");
        // a file without indexes is still searched by name
        Example.write (at ("bare.zim"), "", false);
        var bare = new Book (at ("bare.zim"));
        yes (!bare.searches_text, "no index");
        eq (titles (bare.by_name ("print", 10)), "Printing press", "names without an index");
        yes (bare.by_text ("coal", 10).length == 0, "no texts without an index");
    } catch (Error e) { error ("%s", e.message); }
}

void test_damaged () {
    example ();
    uint8[] whole;
    try { FileUtils.get_data (at ("example.zim"), out whole); } catch (Error e) { error ("%s", e.message); }
    var file = at ("damaged.zim");
    // cut short, as a stopped download is
    foreach (int n in new int[] { 0, 10, 80, 500, whole.length / 2 }) {
        try {
            FileUtils.set_data (file, whole[0 : n]);
            new Book (file);
            error ("a file cut to %d bytes was opened", n);
        } catch (ZimError e) { } catch (Error e) { error ("%s", e.message); }
    }
    // one byte changed anywhere outside the texts, a few hundred times over: refused or read, never a crash
    var chance = new Rand.with_seed (7);
    for (int i = 0; i < 300; i++) {
        var d = whole;
        // mostly the header, the entries and the lists; the indexes are the bulk of the rest
        int spot = i % 3 == 0 ? chance.int_range (0, 80) : i % 3 == 1 ? chance.int_range (80, 3200) : chance.int_range (0, d.length);
        d[spot] = (uint8) chance.int_range (0, 256);
        try {
            FileUtils.set_data (file, d);
            var b = new Book (file);
            for (uint32 k = 0; k < uint32.min (b.zim.entries, 60); k++) {
                try { b.zim.contents (b.zim.entry (k)); } catch (ZimError e) { }
            }
            b.by_name ("e", 10);
            b.by_text ("steam", 10);
            b.by_chance (2);
        } catch (Error e) { }
    }
}

void test_html () {
    var html = "<html class=\"a skin-theme-clientpref-os b\"><HEAD><title>T</title><SCRIPT>if (a < b) x()</SCRIPT></HEAD><body><h1 id=\"t\">T</h1><style>p{}</style><p> </p><p>One&nbsp;<b>t</b>wo &amp; three, four five six seven eight nine ten.<sup>[1]</sup></p><h2 id=\"A_b\">A <i>b</i> &#8211; c</h2><h3><span class=\"mw-headline\" id=\"old\">Old</span></h3><header>x</header></body></html>";
    var night = Html.adapt (html, true, "p{color:red}", "p{color:blue}");
    yes (night.contains ("skin-theme-clientpref-night") && !night.down ().contains ("<script") && !night.contains ("invert"), "dark, no scripts");
    yes (night.index_of ("p{color:red}") < night.index_of ("</HEAD>"), "our style is in the head");
    var turned = Html.adapt ("<p>x</p>", true, "p{color:red}", "p{color:blue}");
    yes (turned.contains ("invert") && turned.contains ("color:blue") && !turned.contains ("color:red"), "a page with no dark colours is turned dark");
    yes (Html.adapt (html, false, "", "").contains ("skin-theme-clientpref-day"), "light");
    var h = Html.headings (html);
    yes (h.length == 2 && h[0].id == "A_b" && h[0].text == "A b – c" && h[1].id == "old" && h[1].level == 3, "headings");
    eq (Html.beginning (html, 200), "One two & three, four five six seven eight nine ten.", "the first words");
    eq (Html.beginning (html, 20), "One two & three,…", "cut at a word");
    eq (Html.decode ("&lt;a&gt; &bogus; & &#x41;&#0;"), "<a> &bogus; & A&#0;", "entities");
    eq (Html.without ("a<script>b", "script"), "a", "a script with no end");
    eq (Html.plain ("a<!-- <b> --><i>b</i><br>c<"), "ab c", "tags with no end");
    yes (Html.headings ("<h2 id=\"x\"").length == 0 && Html.headings ("<h2 id=\"x\">y").length == 0, "headings with no end");
    yes (ZimFile.count_of ("image/png=4;text/html=9314;text/html;raw=true=3") == 9314, "articles counted");
}

void test_library () {
    var b = example ();
    var folder = at ("kept"), settings = at ("config/settings.json"), other = at ("example.zim");
    DirUtils.create (folder, 0755);
    try {
        File.new_for_path (other).copy (File.new_for_path (Path.build_filename (folder, "own.zim")), FileCopyFlags.NONE);
        FileUtils.set_contents (Path.build_filename (folder, "bad.zim"), "not one");
        var l = new Library (folder, settings);
        l.look ();
        yes (l.books.length == 1 && l.troubles.length == 1 && l.troubles[0].has_prefix ("bad.zim: "), "one read, one refused");
        var o = l.add (other);
        l.add (other);
        yes (l.books.length == 2 && !l.ours (o) && l.ours (l.books[0]), "a file used where it is");
        l.keep_article (b, "Bread", "Bread");
        l.keep_article (b, "Bread", "Bread");
        l.text_size = 1.2;
        l.save ();
        l = new Library (folder, settings);
        l.look ();
        yes (l.books.length == 2 && l.saved.length == 1 && l.saved_at (b, "Bread") == 0 && l.text_size == 1.2, "kept and read back");
        yes (l.named (l.saved[0].book) != null, "a saved article's encyclopedia");
        l.drop_article (0);
        for (int i = 0; i < l.books.length; i++) if (l.books[i].file == other) { l.remove (l.books[i]); break; }
        yes (FileUtils.test (other, FileTest.EXISTS), "forgetting a file leaves it alone");
        DirUtils.create (at ("elsewhere"), 0755);
        l.move_to (at ("elsewhere"));
        l = new Library (null, settings);
        l.look ();
        eq (l.folder, at ("elsewhere"), "the new folder");
        yes (l.books.length == 1 && l.saved.length == 0, "what was in the old one is still listed");
        FileUtils.set_contents (settings, "{\"Folder\": 3, \"Files\": \"x\", \"Saved\": [1, {\"Book\": 2}], \"TextSize\": \"big\"}");
        l = new Library (null, settings);
        yes (l.saved.length == 0 && l.text_size == 1.0, "settings that make no sense are passed over");
    } catch (Error e) { error ("%s", e.message); }
}

string entry (string name, string flavour, string date, string url, int64 size, string title = "Wikipedia") {
    return "<entry><title>%s</title><summary>S &amp; s</summary><language>eng</language><name>%s</name><flavour>%s</flavour><author><name>Wikipedia</name></author><dc:issued>%sT00:00:00Z</dc:issued><link rel=\"http://opds-spec.org/image/thumbnail\" href=\"/x\"/><link rel=\"http://opds-spec.org/acquisition/open-access\" type=\"application/x-zim\" href=\"%s\" length=\"%lld\" /></entry>".printf (title, name, flavour, date, url, size);
}
string feed (string inner) { return "<?xml version=\"1.0\"?><feed xmlns=\"http://www.w3.org/2005/Atom\" xmlns:dc=\"http://purl.org/dc/terms/\"><title>All</title>%s</feed>".printf (inner); }

void test_lists () {
    string S = "https://lb.download.kiwix.org/zim/wikipedia/";
    try {
        var list = Kiwix.read_list (feed (
            entry ("wikipedia_en_chemistry", "maxi", "2026-10-01", S + "c.zim", 300, "Chemistry") + entry ("wikipedia_en_all", "maxi", "2026-08-25", S + "a.zim", 900)
            + entry ("wikipedia_en_all", "mini", "2026-09-09", S + "b.zim", 100) + entry ("wikipedia_en_all", "mini", "2026-05-09", S + "old.zim", 90)
            + entry ("wikipedia_en-simple_all", "mini", "2026-09-09", S + "s.zim", 50, "Simple")
            + entry ("x", "", "2026-09-09", "http://download.kiwix.org/x.zim", 5) + entry ("y", "", "2026-09-09", "https://kiwix.org.example.net/x.zim", 5)));
        yes (list.length == 5, "files from anywhere else are left out");
        eq (list[0].summary, "S & s", "a summary");
        eq (list[0].name, "wikipedia_en_chemistry", "the entry's name, not its author's");
        eq (list[0].date, "2026-10-01", "a date");
        var o = Kiwix.arrange (list);
        yes (o.length == 3 && o[0].name == "wikipedia_en_all" && o[1].name == "wikipedia_en-simple_all" && o[2].title == "Chemistry", "whole ones first");
        yes (o[0].editions.length == 2 && o[0].editions[0].file_name == "b.zim", "the newest of each flavour, the smallest first");
        var l = Kiwix.read_languages (feed ("<entry><title>Welsh</title><dc:language>cym</dc:language></entry><entry><title>English</title><dc:language>eng</dc:language></entry>"));
        yes (l.length == 2 && l[0].code == "eng" && l[1].name == "Welsh", "languages by name");
    } catch (Error e) { error ("%s", e.message); }
    try { Kiwix.read_list ("<feed><entry>"); error ("half a list was read"); } catch (Error e) { }
    yes (!Kiwix.safe ("https://download.kiwix.org/a.exe") && !Kiwix.safe ("file:///a.zim") && !Kiwix.safe (""), "addresses refused");
    eq (Kiwix.size_text (127418087648), "127 GB", "size");
    eq (Kiwix.size_text (3121060947), "3.1 GB", "size");
    eq (Kiwix.size_text (23322446), "23 MB", "size");
}

string? try_download (Kiwix k, Edition e, string folder) {
    string? result = null;
    var loop = new MainLoop ();
    k.download.begin (e, folder, () => {}, new Cancellable (), (o, r) => {
        try { result = "ok " + Path.get_basename (k.download.end (r)); } catch (Error x) { result = x.message; }
        loop.quit ();
    });
    loop.run ();
    return result;
}

void test_download () {
    example ();
    uint8[] whole;
    try { FileUtils.get_data (at ("example.zim"), out whole); } catch (Error e) { error ("%s", e.message); }
    var sum = Checksum.compute_for_data (ChecksumType.SHA256, whole);
    int stop_at = -1;           // the server stops there once
    string range = "", agent = "";
    bool wrong = false;
    var server = (Soup.Server) Object.new (typeof (Soup.Server));
    server.add_handler (null, (s, msg, path, query) => {
        agent = msg.get_request_headers ().get_one ("User-Agent") ?? "";
        msg.set_status (200, null);
        if (path.has_suffix (".sha256")) { msg.set_response ("text/plain", Soup.MemoryUse.COPY, (sum + "  example.zim\n").data); return; }
        if (path != "/zim/example.zim") { msg.set_status (404, null); return; }
        range = msg.get_request_headers ().get_one ("Range") ?? "";
        var d = whole;
        if (wrong) d[100] ^= 1;
        // (the server answers a Range by itself, from the whole)
        if (stop_at > 0) { d = d[0 : stop_at]; stop_at = -1; }
        msg.set_response ("application/x-zim", Soup.MemoryUse.COPY, d);
    });
    try { server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY); } catch (Error e) { error ("%s", e.message); }
    var base_url = "http://127.0.0.1:%d/".printf (server.get_uris ().data.get_port ());
    var k = new Kiwix (base_url);
    var e = new Edition () { name = "example_en_all", title = "Example", url = base_url + "zim/example.zim", size = whole.length };
    var folder = at ("downloads");
    stop_at = 5000;
    yes (try_download (k, e, folder).has_prefix ("The download stopped"), "a download cut short says so");
    yes (Kiwix.begun (e, folder) == 5000, "and keeps what came");
    eq (try_download (k, e, folder), "ok example.zim", "and is carried on");
    eq (range, "bytes=5000-", "from where it stopped");
    eq (agent, Kiwix.AGENT, "it says which program asks");
    try { new Book (Path.build_filename (folder, "example.zim")); } catch (Error x) { error ("%s", x.message); }
    wrong = true;
    FileUtils.remove (Path.build_filename (folder, "example.zim"));
    yes (try_download (k, e, folder).has_prefix ("What arrived isn't"), "a changed file is refused");
    yes (Kiwix.begun (e, folder) == 0 && !FileUtils.test (Path.build_filename (folder, "example.zim"), FileTest.EXISTS), "and deleted");
    var none = new Edition () { url = base_url + "zim/none.zim", size = 10 };
    yes (try_download (k, none, folder).has_prefix ("It isn't on"), "a file that's gone");
    var vast = new Edition () { url = base_url + "zim/vast.zim", size = int64.MAX / 4 };
    yes (try_download (k, vast, folder).has_prefix ("It takes "), "no room for it");
}

int main (string[] args) {
    Test.init (ref args);
    try { dir = DirUtils.make_tmp ("encyclopedia-XXXXXX"); } catch (Error e) { error ("%s", e.message); }
    Environment.set_variable ("XDG_DATA_HOME", at ("data"), true);
    Environment.set_variable ("XDG_CONFIG_HOME", at ("config"), true);
    Test.add_func ("/zim/reading", test_reading);
    Test.add_func ("/zim/damaged", test_damaged);
    Test.add_func ("/search", test_search);
    Test.add_func ("/html", test_html);
    Test.add_func ("/library", test_library);
    Test.add_func ("/kiwix/lists", test_lists);
    Test.add_func ("/kiwix/download", test_download);
    int r = Test.run ();
    try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
    return r;
}
