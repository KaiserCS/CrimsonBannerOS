// SPDX-License-Identifier: GPL-3.0-or-later
// The parts of extensions that need no browser: manifests, which sites a pattern reaches, what the person chose, their
// data on disk, blocking rules (src/ext-model.vala) and the store's list. Arguments: the folder of test extensions, and the list.
using Online.Ext;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "PASS" : "FAIL", what); if (!ok) failed++; }

string dir;

string made (string name, string json) throws Error {
    var d = Path.build_filename (dir, name);
    DirUtils.create_with_parents (d, 0700);
    FileUtils.set_contents (Path.build_filename (d, "manifest.json"), json);
    return d;
}

string refusal (string json) {
    try { new Manifest (made ("bad", json)); return ""; } catch (Error e) { return e.message; }
}

string joined (string[] list) { return string.joinv (" ", list); }

void patterns () {
    var p = Pattern.read ("https://*.example.org/news/*");
    check (p.matches ("https://example.org/news/1") && p.matches ("https://a.b.example.org/news/"), "a pattern reaches the site and those under it");
    check (!p.matches ("http://example.org/news/1") && !p.matches ("https://example.org/other") && !p.matches ("https://badexample.org/news/1")
        && !p.matches ("https://example.org.evil.net/news/1"), "and nothing else");
    check (!p.matches ("https://evil.net/https://example.org/news/1") && !p.matches ("https://example.org@evil.net/news/1"), "not an address that only looks like it");
    var any = Pattern.read ("<all_urls>");
    check (any.matches ("http://a.net/x?y=1") && !any.matches ("file:///etc/passwd") && !any.matches ("redstar:start"), "every site means web pages, not files or the browser's own");
    foreach (var bad in new string[] { "file:///*", "*", "https://*", "https://a*b.net/*", "https:///x", "ftp://a.net/*", "https://a.net:80/*", "javascript:*" })
        check (Pattern.read (bad) == null, "\"%s\" can't be asked for".printf (bad));
    check (Pattern.glob ("/a*b*c", "/a1b2c") && !Pattern.glob ("/a*b", "/a") && !Pattern.glob ("/ab*b", "/ab") && Pattern.glob ("/x", "/x") && !Pattern.glob ("/x", "/xy"), "stars in a path");

    check (joined (any.for_webkit ("a.net")) == "http://a.net/* https://a.net/*", "for WebKit, every site narrowed to the one allowed");
    check (p.for_webkit ("other.net").length == 0 && joined (p.for_webkit ("news.example.org")) == "https://news.example.org/news/*", "never past what the pattern reaches");
    check (joined (p.for_webkit (null)) == "https://*.example.org/news/*", "or as it stands when it's on everywhere");
}

/// The store's list, as it ships.
void catalogue (string file) throws Error {
    string text;
    FileUtils.get_contents (file, out text);
    var c = new Catalogue (text);
    bool whole = true, once = true;
    int free = 0, trials = 0;
    for (int i = 0; i < c.all.length; i++) {
        var x = c.all[i];
        if (x.guid == "" || x.name == "" || x.by == "" || x.kind == "" || x.about == "" || x.version == "" || x.size <= 0 || !Regex.match_simple ("^[0-9a-f]{64}$", x.sha256)
            || !x.file.has_prefix ("https://addons.mozilla.org/firefox/downloads/file/") || !x.file.has_suffix (x.version + ".xpi")) { whole = false; print ("  not right: %s\n", x.id); }
        if (x.rating < 1 || x.rating > 5 || x.users <= 0 || !Regex.match_simple ("^#[0-9a-f]{6}$", x.paper) || !Regex.match_simple ("^#[0-9a-f]{6}$", x.shape)
            || (x.icon != "") != x.free || x.icon != "" && !FileUtils.test (Path.build_filename (Path.get_dirname (file), "icons", x.icon), FileTest.EXISTS)) { whole = false; print ("  no cover for: %s\n", x.id); }
        if (c.find (x.id) != x) once = false;
        if (x.free) free++;
        if (x.experimental) trials++;
    }
    check (c.all.length > 0 && whole, "each in the store's list says what it is, where its file is and what it has to be");
    check (once && free > 0 && c.find ("no-such") == null, "once each, and it's known which are free software");
    var most = c.shown (false);
    var every = c.shown (true);
    bool hidden = true, last = true;
    for (int i = 0; i < most.length; i++) if (most[i].experimental || most[i] != every[i]) hidden = false;
    for (int i = most.length; i < every.length; i++) if (!every[i].experimental || c.vouched (every[i].id)) last = false;
    check (trials > 0 && hidden && most.length == c.all.length - trials, "without developer mode the experimental ones aren't shown");
    check (last && every.length == c.all.length && c.vouched (most[0].id) && c.vouched ("no-such") && !c.vouched (null), "with it they come last, and need it");
    var l = new Listing ();
    l.size = 3;
    l.sha256 = Checksum.compute_for_string (ChecksumType.SHA256, "abc");
    check (l.is_this ({ 'a', 'b', 'c' }) && !l.is_this ({ 'a', 'b', 'd' }) && !l.is_this ({ 'a', 'b' }), "a file with one byte changed isn't it");
}

string newest (string updates, string have) {
    try {
        var u = Update.read ("{\"addons\":{\"a@b.org\":{\"updates\":[" + updates + "]}}}", "a@b.org", have, "https://addons.mozilla.org/firefox/downloads/file/");
        return u != null ? u.version + " " + u.file.substring (u.file.last_index_of_char ('/') + 1) : "none";
    } catch (Error e) { return "unreadable"; }
}

/// What Mozilla says is newer.
void updates () throws Error {
    foreach (var pair in new string[] { "1.9 1.10", "1.0 1.0.1", "1.0b2 1.0", "1.0a1 1.0b1", "3.0.3.4 3.0.4", "2.0.136 2.0.136.1", "2026.9.15 2026.11.2", "1.0b2 1.0b10" }) {
        var two = pair.split (" ");
        check (compare_versions (two[0], two[1]) < 0 && compare_versions (two[1], two[0]) > 0, "%s is newer than %s".printf (two[1], two[0]));
    }
    check (compare_versions ("1.0", "1") == 0 && compare_versions ("4.14", "4.14") == 0, "1.0 and 1 are the same");
    var row = "{\"version\":\"%s\",\"update_link\":\"%s/a.xpi\",\"update_hash\":\"%s\"}";
    string there = "https://addons.mozilla.org/firefox/downloads/file/1", sum = "sha256:" + string.nfill (64, 'a');
    var two = row.printf ("2", there, sum);
    check (newest (two, "1") == "2 a.xpi" && newest (two + "," + row.printf ("1.5", there, sum), "1") == "2 a.xpi", "the newest that Mozilla names is taken");
    check (newest (two, "2") == "none" && newest (two, "3") == "none" && newest ("", "1") == "none", "never the same or an older one");
    check (newest (row.printf ("2", "https://example.org/file", sum), "1") == "none" && newest (row.printf ("2", "http://addons.mozilla.org/firefox/downloads/file/1", sum), "1") == "none", "nor one from anywhere else");
    check (newest (row.printf ("2", there, ""), "1") == "none" && newest (row.printf ("2", there, "sha1:abc"), "1") == "none", "nor one without its checksum");
    check (newest ("]", "1") == "unreadable" && Update.read ("{}", "a@b.org", "1", there) == null, "an answer that's broken says so, and one it doesn't list has none");

    var gecko = "{\"manifest_version\":3,\"name\":\"One\",\"version\":\"1\",\"browser_specific_settings\":{\"gecko\":{\"id\":\"a@b.org\"%s}}}";
    var plain = new Manifest (made ("unsigned", gecko.printf (""))), own = new Manifest (made ("elsewhere", gecko.printf (",\"update_url\":\"https://example.org/u.json\"")));
    check (!plain.signed && !plain.updates_elsewhere && own.updates_elsewhere, "it's known which its maker updates");
    var path = Path.build_filename (dir, "config", "updates.json");
    var c = new Choices (path);
    check (c.updates && c.checked == 0, "newer versions are looked for unless that's turned off");
    c.updates = false;
    c.checked = 1798329600;
    c.of ("own-0123456789abcdef").folder = "/x";
    c.of ("own-0123456789abcdef").newer = "2";
    c.save ();
    var again = new Choices (path);
    check (!again.updates && again.checked == 1798329600 && again.of ("own-0123456789abcdef").newer == "2", "which is kept, with when it was and what waits");
}

void manifests (string tests) throws Error {
    var m = new Manifest (Path.build_filename (tests, "notes"));
    check (m.name == "Page notes" && m.description.has_prefix ("Counts"), "the name comes from its messages");
    check (m.background.length == 1 && m.background[0] == "background.js" && m.popup == "popup.html" && m.options == "options.html", "its background, popup and settings are found");
    check (m.scripts.length == 1 && m.scripts[0].js.length == 2 && !m.scripts[0].at_start && m.scripts[0].excludes.length == 1, "and its scripts");
    check (joined (m.asks ()) == "*://*/* activeTab declarativeNetRequest scripting storage", "all it asks for is listed once");
    check (m.in_words ()[0] == "Read and change pages on any site you allow", "in plain words, pages first");

    check ("vpn" in refusal ("{\"manifest_version\":3,\"name\":\"a\",\"version\":\"1\",\"permissions\":[\"proxy\"]}").down (), "one that can't do its job without what isn't offered is refused, saying so");
    var some = new Manifest (made ("some", "{\"manifest_version\":3,\"name\":\"a\",\"version\":\"1\",\"permissions\":[\"bookmarks\",\"storage\",\"madeUp\"]}"));
    check (!some.has ("bookmarks") && some.has ("storage") && some.wont_work ().length == 2 && some.wont_work ()[0].has_prefix ("Using your bookmarks"), "one that may do without is told of first");
    check (refusal ("{\"manifest_version\":3,\"version\":\"1\"}") != "" && refusal ("[]") != "" && refusal ("{") != "", "and one that's broken");
    check (refusal ("{\"manifest_version\":3,\"name\":5,\"version\":{},\"permissions\":\"x\",\"background\":[],\"action\":7}") != "", "wrong types don't crash it");
}

/// Version 2, as Firefox still takes it.
void older () throws Error {
    var m = new Manifest (made ("two", """{"manifest_version":2,"name":"Two","version":"1","applications":{"gecko":{"id":"two@example.org"}},
        "permissions":["storage","cookies","webRequest","webRequestBlocking","https://*.example.org/*","<nonsense>"],"optional_permissions":["tabs","https://other.net/*"],
        "background":{"scripts":["/js/b.js"]},"browser_action":{"default_popup":"p.html"},"web_accessible_resources":["seen/*.png"],
        "content_scripts":[{"matches":["https://example.org/*"],"js":["a.js"],"world":"MAIN","run_at":"document_start"}]}"""));
    check (m.version_two && m.for_firefox && !m.for_chrome && m.has_action && m.popup == "p.html" && m.background[0] == "js/b.js", "an older extension is read as a newer one");
    check (m.hosts.length == 1 && m.hosts[0].matches ("https://a.example.org/x") && !m.has ("https://*.example.org/*"), "its sites are told from its permissions");
    check (m.scripts[0].main_world && m.scripts[0].at_start, "a script may be among the page's own");
    check (m.open_files.length == 1 && m.open_files[0].gives ("/seen/a.png", "https://any.net/") && !m.open_files[0].gives ("/seen/a.js", "https://any.net/") && !m.open_files[0].gives ("/p.html", "https://any.net/"), "pages may have the files it opens to them, and no others");
    var words = string.joinv ("\n", m.in_words ());
    check ("act as you" in words && "stop or change" in words, "cookies and requests are named for what they are");
    check (m.may_ask ("tabs") && !m.may_ask ("history") && !m.has ("tabs"), "it may ask for more later, of what it listed");
    m.also ({ "tabs", "https://other.net/*" });
    bool there = false;
    for (int i = 0; i < m.hosts.length; i++) if (m.hosts[i].matches ("https://other.net/")) there = true;
    check (m.has ("tabs") && there, "and has it once the person agrees");
    var three = new Manifest (made ("three", """{"manifest_version":3,"name":"Three","version":"1","web_accessible_resources":[{"resources":["a.js"],"matches":["https://a.net/*"]}]}"""));
    check (three.open_files[0].gives ("/a.js", "https://a.net/x") && !three.open_files[0].gives ("/a.js", "https://b.net/x"), "in a newer one, only on the sites it names");
}

/// What it says it sends out, by Firefox's names.
void sending () throws Error {
    const string SAYS = """{"manifest_version":3,"name":"Sends","version":"1","browser_specific_settings":{"gecko":{"id":"s@example.org","data_collection_permissions":%s}}}""";
    var m = new Manifest (made ("sends", SAYS.printf ("""{"required":["none","locationInfo"],"optional":["browsingActivity","madeUp",5]}""")));
    check (m.sends.length == 1 && m.may_send.length == 1 && m.sends_now ("locationInfo") && !m.sends_now ("browsingActivity"), "what it always sends is told from what it may ask to");
    check ("Send out where you are" in m.in_words () && !("Send out which pages you open" in m.in_words ()), "and said before it's added");
    var asks = joined (m.asks ());
    check (asks == Manifest.SEND + "locationInfo", "a version that always sends more waits until that's agreed to");
    m.also ({ Manifest.SEND + "browsingActivity", Manifest.SEND + "browsingActivity", Manifest.SEND + "healthInfo" });
    check (m.sends_now ("browsingActivity") && m.sending.length == 1 && !m.sends_now ("healthInfo") && joined (m.asks ()) == asks, "it has what the person let it send, of what it listed, and stays agreed to");
    foreach (var bad in new string[] { "5", "[]", "{\"required\":\"none\",\"optional\":{}}" }) {
        var odd = new Manifest (made ("odd", SAYS.printf (bad)));
        check (odd.sends.length == 0 && odd.may_send.length == 0, "nonsense there is nothing");
    }
}

/// Keys, and what else a manifest says that has no words of its own.
void keys () throws Error {
    string[,] good = { { "Ctrl+Shift+Y", "Ctrl+Shift+Y", "<Control><Shift>y" }, { " command + shift+u", "Ctrl+Shift+U", "<Control><Shift>u" }, { "Shift+Alt+9", "Alt+Shift+9", "<Alt><Shift>9" },
        { "F2", "F2", "F2" }, { "Ctrl+Alt+PageUp", "Ctrl+Alt+PageUp", "<Control><Alt>Page_Up" }, { "Alt+comma", "Alt+Comma", "<Alt>comma" } };
    for (int i = 0; i < good.length[0]; i++) {
        var key = Shortcuts.read (good[i, 0]);
        check (key == good[i, 1] && Shortcuts.accelerator (key) == good[i, 2], "the key \"%s\"".printf (good[i, 0]));
    }
    foreach (var bad in new string[] { "", "+", "Y", "Shift+Y", "Ctrl", "Ctrl+", "Ctrl+Ctrl+Y", "Ctrl+Y+Shift", "Ctrl+Nonsense", "F0", "F13", "F1x", "Alt+ü", "MediaPlayPause", "Ctrl+C", "Ctrl+Shift+V" })
        check (Shortcuts.read (bad) == null, "\"%s\" isn't one it may have".printf (bad));
    check (Shortcuts.pressed ("Page_Up", true, true, false) == "Ctrl+Alt+PageUp" && Shortcuts.pressed ("y", true, false, true) == "Ctrl+Shift+Y" && Shortcuts.pressed ("Control_L", true, false, false) == null
        && Shortcuts.pressed ("a", false, false, false) == null, "a key as it's pressed");
    var m = new Manifest (made ("keys", """{"manifest_version":2,"name":"Keys","version":"1","permissions":["history","browsingData","clipboardRead","identity","idle"],
        "browser_specific_settings":{"gecko":{"id":"keys@example.org"}},"options_ui":{"page":"o.html","open_in_tab":true},
        "commands":{"_execute_browser_action":{"suggested_key":{"default":"Ctrl+Shift+Y"}},"_execute_sidebar_action":{"suggested_key":{"default":"Alt+S"}},
        "go":{"description":"Go","suggested_key":{"default":"Alt+G","linux":"Alt+L","mac":"Alt+M"}},"bad":{"suggested_key":{"default":"Q"}},"none":{},"wrong":5}}"""));
    var said = "";
    for (int i = 0; i < m.commands.length; i++) said += "%s=%s%s ".printf (m.commands[i].name, m.commands[i].key, m.commands[i].opens ? "!" : "");
    check (said == "_execute_browser_action=Ctrl+Shift+Y! go=Alt+L bad= none= ", "a manifest's keys, those for Linux first: " + said);
    check (m.commands[1].description == "Go" && m.options_in_tab && m.gecko_id == "keys@example.org" && m.wont_work ().length == 0, "with its name at Mozilla, and settings for a tab");
    check (m.in_words ().length >= 5, "each new thing it may do is said before it's added");
    check (Choice.is_here ("http://127.0.0.1:80/x") && Choice.is_here ("http://localhost/") && !Choice.is_here ("http://localhost.evil.net/") && !Choice.is_here ("http://127.0.0.1@evil.net/"), "this computer, and nothing that only looks like it");
}

/// A program's own file, and what it does as a script. Gives the folder.
string program (string name, string script, string more = "\"allowed_extensions\":[\"keys@example.org\"]") throws Error {
    var d = Path.build_filename (dir, "programs");
    DirUtils.create_with_parents (d, 0700);
    var run = Path.build_filename (d, name + ".sh");
    FileUtils.set_contents (run, "#!/bin/sh\n" + script + "\n");
    FileUtils.chmod (run, 0700);
    FileUtils.set_contents (Path.build_filename (d, name + ".json"), "{\"name\":\"%s\",\"type\":\"stdio\",\"path\":\"%s\",%s}".printf (name, run, more));
    return d;
}

string found (string place, string name, string id) { string path; try { return Program.find ({ place + "-none", place }, name, id, out path) != "" ? path : ""; } catch (Error e) { return "no: " + e.message; } }

/// What it says to `tell`, until it ends or has said `enough` things; what's too long only by its length.
string[] talk (string place, string name, string[] tell, int enough) throws Error {
    string path;
    var file = Program.find ({ place }, name, "keys@example.org", out path);
    string[] list = {};
    var loop = new MainLoop ();
    var p = new Program (file, path, "keys@example.org");
    p.said.connect ((t) => { list += t.length > 200 ? t.length.to_string () : t; if (list.length == enough) p.stop (); });
    p.ended.connect (() => { list += "."; loop.quit (); });
    uint late = Timeout.add_seconds (10, () => { list += "late"; loop.quit (); return Source.CONTINUE; });
    foreach (var t in tell) p.tell (t);
    loop.run ();
    Source.remove (late);
    return list;
}

/// Programs on the computer.
void programs () throws Error {
    var place = program ("org.test.echo", "exec cat");
    check (found (place, "org.test.echo", "keys@example.org") == place + "/org.test.echo.sh", "a program that lets an extension use it is found");
    check (found (place, "org.test.echo", "other@example.org").has_prefix ("no:") && found (place, "org.test.echo", "").has_prefix ("no:"), "one it doesn't name can't, nor one without a name");
    check (found (place, "org.test.none", "keys@example.org") == "no: No such native application org.test.none", "one that isn't there is said not to be");
    foreach (var bad in new string[] { "../programs/org.test.echo", "org..test", ".org", "org.", "", "org/test", "org.test.echo\n" }) check (found (place, bad, "keys@example.org").has_prefix ("no: That can't"), "\"%s\" can't be a program".printf (bad));
    program ("chrome", "exec cat", "\"allowed_origins\":[\"chrome-extension://x/\"]");
    check (found (place, "chrome", "keys@example.org").has_prefix ("no:"), "nor one made for another browser");
    FileUtils.set_contents (place + "/here.json", "{\"name\":\"here\",\"type\":\"stdio\",\"path\":\"here.sh\",\"allowed_extensions\":[\"keys@example.org\"]}");
    check (found (place, "here", "keys@example.org").has_prefix ("no:"), "nor one that doesn't say where it is");
    FileUtils.set_contents (place + "/hurt.json", "{");
    check (found (place, "hurt", "keys@example.org").has_prefix ("no:"), "nor a damaged file");

    check (joined (talk (place, "org.test.echo", { "{\"a\":\"é\"}", "2" }, 2)) == "{\"a\":\"é\"} 2 .", "what's said to it arrives whole and in order, and so does what it says");
    check (joined (talk (place, "org.test.echo", { "\"" + string.nfill (1000000, 'x') + "\"" }, 1)) == "1000002 .", "a long one too");
    check (joined (talk (place, "org.test.echo", { "\"" + string.nfill (1100000, 'x') + "\"" }, 1)) == ".", "but not past what Firefox takes");
    program ("args", "printf '%b' \"\\\\0$(printf %o ${#2})\\\\0000\\\\0000\\\\0000$2\"");
    check (joined (talk (place, "args", {}, 5)) == "keys@example.org .", "it's told who asks, and what it said is heard after it ends");
    program ("gone", "exit 0");
    check (joined (talk (place, "gone", { "\"" + string.nfill (900000, 'x') + "\"", "1" }, 1)) == ".", "one that ends at once takes nothing with it");
    program ("cut", "printf '\\011\\000\\000\\000\"a\"'");
    check (joined (talk (place, "cut", {}, 1)) == ".", "half a message isn't passed on");
    program ("stays", "trap '' TERM; printf '\\001\\000\\000\\0001'; while :; do read x || sleep 0.2; done");
    string path;
    var file = Program.find ({ place }, "stays", "keys@example.org", out path);
    var p = new Program (file, path, "keys@example.org");
    var loop = new MainLoop ();
    p.said.connect (() => p.stop ());
    int left = 80;
    Timeout.add (100, () => { if (p.alive && --left > 0) return Source.CONTINUE; loop.quit (); return Source.REMOVE; });
    loop.run ();
    check (!p.alive && left < 60, "one that won't end when it's asked to is made to");
}

class Zip {
    private ByteArray all = new ByteArray ();
    private ByteArray list = new ByteArray ();
    private int count = 0;
    private static void put (ByteArray to, uint32 n, int size) { for (int i = 0; i < size; i++) to.append ({ (uint8) (n >> 8 * i) }); }
    /// `said`: the size it claims, if not the real one. `sum`: added to its checksum.
    public Zip add (string name, string text, uint32 said = 0, uint32 sum = 0) {
        uint32 crc = 0xffffffffu;
        foreach (uint8 b in text.data) { crc ^= b; for (int k = 0; k < 8; k++) crc = (crc & 1) != 0 ? crc >> 1 ^ 0xedb88320u : crc >> 1; }
        crc = ~crc + sum;
        uint32 at = all.len, size = said != 0 ? said : text.length;
        put (all, 0x04034b50, 4); put (all, 20, 2); put (all, 0, 8); put (all, crc, 4); put (all, text.length, 4); put (all, size, 4); put (all, name.length, 2); put (all, 0, 2);
        all.append (name.data);
        all.append (text.data);
        put (list, 0x02014b50, 4); put (list, 20, 2); put (list, 20, 2); put (list, 0, 8); put (list, crc, 4); put (list, text.length, 4); put (list, size, 4); put (list, name.length, 2); put (list, 0, 12); put (list, at, 4);
        list.append (name.data);
        count++;
        return this;
    }
    public string save (string name, string before = "") throws Error {
        uint32 at = all.len;
        all.append (list.data);
        put (all, 0x06054b50, 4); put (all, 0, 4); put (all, count, 2); put (all, count, 2); put (all, list.len, 4); put (all, at, 4); put (all, 0, 2);
        var path = Path.build_filename (dir, name);
        var whole = new ByteArray ();
        if (before != "") { whole.append ("Cr24".data); put (whole, 3, 4); put (whole, before.length, 4); whole.append (before.data); }
        whole.append (all.data);
        FileUtils.set_data (path, whole.data);
        return path;
    }
}

string unpacked (string file) { try { var p = new Package (file); p.unpack (Path.build_filename (dir, "out")); return ""; } catch (Error e) { return e.message; } }

void packages () throws Error {
    var plain = """{"manifest_version":3,"name":"Packed","version":"%s"}""";
    var one = new Zip ().add ("manifest.json", plain.printf ("1")).add ("js/a.js", "words").save ("one.xpi");
    var out_dir = Path.build_filename (dir, "out");
    check (unpacked (one) == "" && new Manifest (out_dir).name == "Packed", "a file from Firefox is unpacked");
    string text;
    FileUtils.get_contents (out_dir + "/js/a.js", out text);
    check (text == "words", "with what's in its folders");
    delete_folder (out_dir);
    check (!FileUtils.test (out_dir, FileTest.EXISTS), "and deleted whole");
    var two = new Zip ().add ("manifest.json", plain.printf ("2")).save ("two.crx", "signature");
    check (unpacked (two) == "", "so is one from Chrome, past its signature");
    check (new Package (one).key () == new Package (two).key () && new Package (one).key ().length == 24, "two versions are known to be one extension");
    delete_folder (out_dir);
    foreach (var bad in new string[] { "../out-of-it", "/tmp/out-of-it", "a/../../out-of-it", "a\\..\\b" })
        check (unpacked (new Zip ().add ("manifest.json", plain.printf ("1")).add (bad, "x").save ("bad.zip")) != "" && !FileUtils.test (Path.build_filename (dir, "out-of-it"), FileTest.EXISTS), "a file named \"%s\" isn't written".printf (bad));
    check (unpacked (new Zip ().add ("manifest.json", plain.printf ("1")).add ("big", "x", 0x7fffffff).save ("big.zip")) != "", "nor one that says it's enormous");
    check (unpacked (new Zip ().add ("manifest.json", plain.printf ("1")).add ("a", "x", 0, 1).save ("hurt.zip")) != "", "nor a damaged one");
    uint8[] bytes;
    FileUtils.get_data (one, out bytes);
    for (int cut = 0; cut < bytes.length; cut += 7) {
        FileUtils.set_data (Path.build_filename (dir, "cut.zip"), bytes[0:cut]);
        if (unpacked (Path.build_filename (dir, "cut.zip")) == "") { check (false, "cut short at %d".printf (cut)); break; }
    }
    check (true, "one cut short anywhere is refused");
}

void files () throws Error {
    var root = made ("files", "{}");
    FileUtils.set_contents (Path.build_filename (dir, "secret"), "x");
    FileUtils.set_contents (Path.build_filename (root, "a b.js"), "x");
    FileUtils.symlink ("../secret", Path.build_filename (root, "link.js"));
    check (file_in (root, "/a%20b.js") != null, "an extension's file is found by its address");
    foreach (var bad in new string[] { "../secret", "%2e%2e/secret", "/..%2fsecret", "link.js", "", "/", "none.js", "a%00b", "." })
        check (file_in (root, bad) == null, "\"%s\" isn't".printf (bad));
    // a folder whose name only starts the same
    DirUtils.create_with_parents (root + "-other", 0700);
    FileUtils.set_contents (root + "-other/x", "x");
    check (file_in (root, "../files-other/x") == null, "nor one in the folder next door");
}

void chosen () throws Error {
    var m = new Manifest (made ("one", "{\"manifest_version\":3,\"name\":\"One\",\"version\":\"1\",\"permissions\":[\"storage\"],\"host_permissions\":[\"https://*.example.org/*\"]}"));
    var path = Path.build_filename (dir, "config", "choices.json");
    var c = new Choices (path);
    check (!c.of ("one").on && !c.of ("one").covers (m), "nothing is on at first");
    c.of ("one").on = true;
    c.of ("one").agreed = m.asks ();
    check (!c.of ("one").may_see (m, "https://example.org/"), "added, it still sees no site");
    c.of ("one").sites.add ("example.org");
    c.of ("one").sites.add ("other.net");
    check (!c.of ("one").off_bar, "its icon is on the bar unless it's kept off");
    c.of ("one").off_bar = true;
    c.of ("two").on = true;
    check (c.of ("one").may_see (m, "https://example.org/x") && !c.of ("one").may_see (m, "https://sub.example.org/"), "then the one allowed, and not those under it");
    check (!c.of ("one").may_see (m, "https://other.net/"), "a site its manifest doesn't ask for is no use to it");
    c.save ();
    var again = new Choices (path);
    check (again.of ("one").on && again.of ("one").covers (m) && again.of ("one").has_site ("example.org") && !again.of ("one").in_private && again.of ("one").off_bar && !again.of ("two").off_bar, "choices are kept");
    var more = new Manifest (made ("one", "{\"manifest_version\":3,\"name\":\"One\",\"version\":\"2\",\"permissions\":[\"storage\",\"tabs\"],\"host_permissions\":[\"https://*.example.org/*\"]}"));
    var less = new Manifest (made ("one", "{\"manifest_version\":3,\"name\":\"One\",\"version\":\"3\",\"host_permissions\":[\"https://*.example.org/*\"]}"));
    check (!again.of ("one").covers (more) && again.of ("one").covers (less), "a version that asks for more waits, one that asks for less doesn't");

    check (!again.developer && again.own ().length == 0, "developer mode is off until it's turned on");
    var mine = new Choice ();
    mine.folder = "/home/x/my extension";
    var id = Choices.own_id (mine.folder);
    again.developer = true;
    again.put (id, mine);
    again.save ();
    var third = new Choices (path);
    check (third.developer && third.own ().length == 1 && third.of (id).folder == mine.folder && !third.of (id).on, "it's kept, with the person's own folders");
    check (Choices.is_own (id) && id != Choices.own_id (mine.folder + "2") && !Choices.is_own ("one"), "each folder has a name no other has");
    third.forget (id);
    third.save ();
    check (new Choices (path).own ().length == 0, "and can be taken out");

    FileUtils.set_contents (path, "{ broken");
    var hurt = new Choices (path);
    bool refused = false;
    hurt.of ("one").on = true;
    try { hurt.save (); } catch (Error e) { refused = true; }
    string left;
    FileUtils.get_contents (path, out left);
    check (hurt.damaged && !new Choices (path).of ("one").on && refused && left == "{ broken", "a damaged file turns nothing on and is left as it was");
}

Json.Object parsed (string json) throws Error {
    var p = new Json.Parser ();
    p.load_from_data (json);
    return p.get_root ().dup_object ();
}

void data () throws Error {
    var path = Path.build_filename (dir, "data", "local.json");
    var s = new Shelf (path, true);
    var changes = s.change (parsed ("{\"a\":1,\"b\":{\"c\":[1,2]}}"), {}, false);
    check (changes.get_size () == 2 && object_text (changes.get_object_member ("a")) == "{\"newValue\":1}", "saving says what changed");
    check (s.change (parsed ("{\"b\":{\"c\":[1,2]}}"), {}, false).get_size () == 0, "and nothing when nothing did");
    check (object_text (new Shelf (path, true).read ({ "b" })) == "{\"b\":{\"c\":[1,2]}}", "it's there next time");
    Posix.Stat st;
    Posix.stat (path, out st);
    check ((st.st_mode & 0077) == 0, "and nobody else on the computer can read it");
    bool full = false;
    try { s.change (parsed ("{\"big\":\"" + string.nfill (11 * 1024 * 1024, 'x') + "\"}"), {}, false); } catch (Error e) { full = true; }
    check (full && !s.read (null).has_member ("big") && s.read (null).has_member ("a"), "too much is refused, and what was there stays");
    check (object_text (s.change (null, { "a" }, false)) == "{\"a\":{\"oldValue\":1}}" && s.change (null, {}, true).get_size () == 1 && s.read (null).get_size () == 0, "taking one out, and all");
    FileUtils.set_contents (path, "nonsense");
    bool refused = false;
    try { new Shelf (path, true).change (parsed ("{\"a\":2}"), {}, false); } catch (Error e) { refused = true; }
    string left;
    FileUtils.get_contents (path, out left);
    check (refused && left == "nonsense", "damaged data isn't written over");
}

string rule (string action, string condition, out int left) throws Error {
    return rules_as_filters ("[{\"id\":1,\"action\":{\"type\":\"" + action + "\"},\"condition\":" + condition + "}]", out left);
}

void rules () throws Error {
    int left;
    check (rule ("block", "{\"urlFilter\":\"||ads.net^\",\"resourceTypes\":[\"script\",\"image\"]}", out left) == "||ads.net^*$script,image\n" && left == 0, "a blocking rule in the blocker's words");
    check (rule ("allow", "{\"requestDomains\":[\"Good.net\"],\"resourceTypes\":[\"font\"],\"initiatorDomains\":[\"a.org\"],\"excludedInitiatorDomains\":[\"b.a.org\"]}", out left)
        == "@@||good.net^$font,domain=a.org|~b.a.org\n", "an exception, on some sites");
    var wide = rule ("block", "{\"urlFilter\":\"/ad/\"}", out left);
    check ("subdocument,third-party" in wide && !("document," in wide.replace ("subdocument,", "")), "with no kinds named, never the page itself");
    foreach (var c in new string[] { "{\"regexFilter\":\"x\"}", "{}", "{\"urlFilter\":\"a\\n||b.net^\"}", "{\"urlFilter\":\"@@x\"}", "{\"urlFilter\":\"x##.y\"}", "{\"urlFilter\":\"a\",\"requestMethods\":[\"post\"]}", "{\"requestDomains\":[\"a,b\"]}" })
        check (rule ("block", c, out left) == "" && left == 1, "left out, and counted: " + c);
    check (rule ("modifyHeaders", "{\"urlFilter\":\"a\"}", out left) == "" && left == 1, "so is anything but blocking");
}

string turned (string rules, string url, string page, string kind, string method = "get", bool reaches = true) throws Error {
    int left;
    var t = new Turns ();
    rules_as_filters (rules, out left, t);
    var q = new Asking (url, page, kind, method);
    q.reaches = reaches;
    q.tab = 7;
    var a = t.look (q, "crimson-extension://x/");
    if (a.stop) return "stopped";
    var said = a.to;
    var names = a.set.get_keys ();
    names.sort (strcmp);
    foreach (unowned string n in names) said += " +" + n + "=" + a.set[n];
    for (int i = 0; i < a.gone.length; i++) said += " -" + a.gone[i];
    return said;
}

string one (string action, string condition, int rank = 1) { return "{\"id\":1,\"priority\":%d,\"action\":%s,\"condition\":%s}".printf (rank, action, condition); }

/// Rules that WebKit's filter can't carry out.
void turns () throws Error {
    const string PAGE = "https://site.org/";
    int left;
    var old = one ("{\"type\":\"redirect\",\"redirect\":{\"transform\":{\"host\":\"old.site.org\"}}}", "{\"urlFilter\":\"||www.site.org/r/\",\"resourceTypes\":[\"main_frame\"]}");
    check (turned ("[" + old + "]", "https://www.site.org/r/a?b=1#c", "https://www.site.org/r/a?b=1#c", "main_frame") == "https://old.site.org/r/a?b=1#c", "a rule sends a page to another host, and keeps the rest");
    check (turned ("[" + old + "]", "https://www.site.org/r/a", PAGE, "image") == "" && turned ("[" + old + "]", "https://notwww.site.org/r/a", PAGE, "main_frame") == "", "only for what it names");
    check (turned ("[" + old + "]", "https://www.site.org/r/a", PAGE, "main_frame", "get", false) == "", "and only at places it asked for");
    var spare = one ("{\"type\":\"allow\"}", "{\"urlFilter\":\"/r/keep\",\"resourceTypes\":[\"main_frame\"]}");
    check (turned ("[" + old + "," + spare + "]", "https://www.site.org/r/keep", PAGE, "main_frame") == "", "an exception of the same rank wins");
    var strip = one ("{\"type\":\"redirect\",\"redirect\":{\"transform\":{\"queryTransform\":{\"removeParams\":[\"utm_source\"],\"addOrReplaceParams\":[{\"key\":\"udm\",\"value\":\"1 4\"},{\"key\":\"no\",\"value\":\"x\",\"replaceOnly\":true}]}}}}", "{\"requestDomains\":[\"site.org\"]}");
    check (turned ("[" + strip + "]", "https://a.site.org/s?q=x&utm_source=y&udm=2", PAGE, "script") == "https://a.site.org/s?q=x&udm=1%204", "parts of a question are taken out and put in");
    check (turned ("[" + strip + "]", "https://a.site.org/s?q=x&udm=1%204", PAGE, "script") == "", "where nothing changes, it goes ahead");
    var sub = one ("{\"type\":\"redirect\",\"redirect\":{\"regexSubstitution\":\"https://b.net/\\\\2/\\\\1\"}}", "{\"regexFilter\":\"^https://a\\\\.net/(\\\\w+)/(\\\\w+)$\"}");
    check (turned ("[" + sub + "]", "https://a.net/one/two", PAGE, "image") == "https://b.net/two/one", "parts of the address put in a new one");
    var file = one ("{\"type\":\"redirect\",\"redirect\":{\"extensionPath\":\"/none.js\"}}", "{\"urlFilter\":\"ads.js|\"}");
    check (turned ("[" + file + "]", "https://a.net/ads.js", PAGE, "script") == "crimson-extension://x/none.js" && turned ("[" + file + "]", "https://a.net/ads.json", PAGE, "script") == "", "a file of its own instead");
    var bad = one ("{\"type\":\"redirect\",\"redirect\":{\"url\":\"file:///etc/passwd\"}}", "{\"urlFilter\":\"*\"}");
    check (turned ("[" + bad + "]", "https://a.net/", PAGE, "script") == "", "never to a file of the person's");
    check (turned ("[" + one ("{\"type\":\"upgradeScheme\"}", "{\"urlFilter\":\"|http://\"}") + "]", "http://a.net/x", PAGE, "image") == "https://a.net/x", "a rule makes it secure");
    var heads = one ("{\"type\":\"modifyHeaders\",\"requestHeaders\":[{\"header\":\"User-Agent\",\"operation\":\"set\",\"value\":\"Low\"},{\"header\":\"Bad\",\"operation\":\"set\",\"value\":\"a\\r\\nb: c\"}]}", "{}");
    var more = one ("{\"type\":\"modifyHeaders\",\"requestHeaders\":[{\"header\":\"user-agent\",\"operation\":\"set\",\"value\":\"High\"},{\"header\":\"referer\",\"operation\":\"remove\"}]}", "{\"tabIds\":[7]}", 5);
    check (turned ("[" + heads + "," + more + "]", "https://a.net/", PAGE, "script") == " +user-agent=High -referer", "headers are set and taken out, by rank, and none slips in another");
    check (turned ("[" + more.replace ("[7]", "[8]") + "]", "https://a.net/", PAGE, "script") == "", "in the tabs it names");
    var post = one ("{\"type\":\"block\"}", "{\"urlFilter\":\"||a.net^\",\"requestMethods\":[\"post\"],\"excludedInitiatorDomains\":[\"good.org\"]}");
    check (turned ("[" + post + "]", "https://a.net/", PAGE, "script", "POST") == "stopped" && turned ("[" + post + "]", "https://a.net/", PAGE, "script") == "" && turned ("[" + post + "]", "https://a.net/", "https://www.good.org/", "script", "post") == "",
        "stopping by what the filter can't look at");
    var whole = one ("{\"type\":\"block\"}", "{\"urlFilter\":\"||a.net^\",\"resourceTypes\":[\"main_frame\",\"script\"]}");
    check (turned ("[" + whole + "]", "https://a.net/", "https://a.net/", "main_frame") == "stopped" && turned ("[" + whole + "]", "https://a.net/", PAGE, "script") == "", "a page is stopped here, and the rest by the filter");
    var all = one ("{\"type\":\"allowAllRequests\"}", "{\"urlFilter\":\"||site.org^\",\"resourceTypes\":[\"main_frame\"]}", 9);
    check (turned ("[" + post + "," + all + "]", "https://a.net/", PAGE, "script", "post") == "", "a page can be spared as a whole");
    check (turned ("[" + one ("{\"type\":\"block\"}", "{\"regexFilter\":\"^https://(a+)+$\"}") + "]", "https://" + string.nfill (3000, 'a') + "!", PAGE, "script") == "", "a pattern that would take for ever is given up");
    rules_as_filters ("[" + one ("{\"type\":\"modifyHeaders\",\"responseHeaders\":[{\"header\":\"x\",\"operation\":\"remove\"}]}", "{}") + "]", out left, new Turns ());
    check (left == 1, "changing what comes back is left out, and counted");
}

void kinds () {
    string[,] cases = { { "http://a.org/x", "text/html,*/*;q=0.8", "sub_frame" }, { "http://a.org/lib.JS?v=1.css", "*/*", "script" }, { "http://a.org/a", "text/css,*/*;q=0.1", "stylesheet" },
        { "http://a.org/pixel", "image/webp,*/*;q=0.8", "image" }, { "http://a.org/f.woff2#x", "*/*", "font" }, { "http://a.org/v/clip.mp4", "*/*", "media" },
        { "http://a.org/api.json", "*/*", "xmlhttprequest" }, { "http://a.org/v1.2/collect", "*/*", "other" }, { "http://a.js", "*/*", "other" } };
    for (int i = 0; i < cases.length[0]; i++) check (guess_type (cases[i, 0], cases[i, 1], false) == cases[i, 2], "what a request is for: " + cases[i, 0]);
    check (guess_type ("http://a.org/", "text/html", true) == "main_frame", "the page itself");
}

int main (string[] args) {
    Posix.signal (Posix.Signal.PIPE, Posix.SIG_IGN);           // as the browser does
    try {
        dir = DirUtils.make_tmp ("online-ext-XXXXXX");
        patterns ();
        manifests (args[1]);
        catalogue (args[2]);
        updates ();
        older ();
        sending ();
        keys ();
        programs ();
        packages ();
        files ();
        chosen ();
        data ();
        rules ();
        turns ();
        kinds ();
    } catch (Error e) { check (false, e.message); }
    try { Process.spawn_sync (null, { "rm", "-rf", dir }, null, SpawnFlags.SEARCH_PATH, null); } catch (Error e) { }
    print ("%d failed\n", failed);
    return failed > 0 ? 1 : 0;
}
