// SPDX-License-Identifier: GPL-3.0-or-later
// The parts of extensions that need no browser: manifests, which sites a pattern reaches, what the person chose, their
// data on disk and blocking rules (src/ext-model.vala). Argument: the folder of test extensions.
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

void manifests (string tests) throws Error {
    var m = new Manifest (Path.build_filename (tests, "notes"));
    check (m.name == "Page notes" && m.description.has_prefix ("Counts"), "the name comes from its messages");
    check (m.background.length == 1 && m.background[0] == "background.js" && m.popup == "popup.html" && m.options == "options.html", "its background, popup and settings are found");
    check (m.scripts.length == 1 && m.scripts[0].js.length == 2 && !m.scripts[0].at_start && m.scripts[0].excludes.length == 1, "and its scripts");
    check (joined (m.asks ()) == "*://*/* activeTab declarativeNetRequest scripting storage", "all it asks for is listed once");
    check (m.in_words ()[0] == "Read and change pages on any site you allow", "in plain words, pages first");

    check ("version 2" in refusal ("{\"manifest_version\":2,\"name\":\"a\",\"version\":\"1\"}"), "the older format is refused, saying so");
    check ("nativeMessaging" in refusal ("{\"manifest_version\":3,\"name\":\"a\",\"version\":\"1\",\"permissions\":[\"nativeMessaging\"]}"), "so is asking for what isn't offered");
    check (refusal ("{\"manifest_version\":3,\"version\":\"1\"}") != "" && refusal ("[]") != "" && refusal ("{") != "", "and one that's broken");
    check (refusal ("{\"manifest_version\":3,\"name\":\"a\",\"version\":\"1\",\"content_scripts\":[{\"matches\":[\"https://*/*\"],\"js\":[\"a.js\"],\"world\":\"MAIN\"}]}") != "", "and one that wants to be among the page's own scripts");
    check (refusal ("{\"manifest_version\":3,\"name\":5,\"version\":{},\"permissions\":\"x\",\"background\":[],\"action\":7}") != "", "wrong types don't crash it");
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
    check (c.of ("one").may_see (m, "https://example.org/x") && !c.of ("one").may_see (m, "https://sub.example.org/"), "then the one allowed, and not those under it");
    check (!c.of ("one").may_see (m, "https://other.net/"), "a site its manifest doesn't ask for is no use to it");
    c.save ();
    var again = new Choices (path);
    check (again.of ("one").on && again.of ("one").covers (m) && again.of ("one").has_site ("example.org") && !again.of ("one").in_private, "choices are kept");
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

int main (string[] args) {
    try {
        dir = DirUtils.make_tmp ("online-ext-XXXXXX");
        patterns ();
        manifests (args[1]);
        files ();
        chosen ();
        data ();
        rules ();
    } catch (Error e) { check (false, e.message); }
    try { Process.spawn_sync (null, { "rm", "-rf", dir }, null, SpawnFlags.SEARCH_PATH, null); } catch (Error e) { }
    print ("%d failed\n", failed);
    return failed > 0 ? 1 : 0;
}
