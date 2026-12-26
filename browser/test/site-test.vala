// SPDX-License-Identifier: GPL-3.0-or-later
// Signed sites (src/site-model.vala), without the browser.
using Online;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "PASS" : "FAIL", what); if (!ok) failed++; }

string dir;
string at (string name) { return Path.build_filename (dir, name); }
void put (string name, string words) throws Error {
    DirUtils.create_with_parents (Path.get_dirname (at (name)), 0700);
    FileUtils.set_contents (at (name), words);
}
string card (string name, string key) {
    var code = Base64.encode ("{\"v\":1,\"name\":\"%s\",\"sign\":\"%s\"}".printf (name, key).data);
    return "CB1:" + code.replace ("+", "-").replace ("/", "_").replace ("=", "");
}
/// Somebody with Messenger, whose key is all this one letter.
Members person (string name, char letter, string directory = "") throws Error {
    put (name + "/identity.json", "{\"v\":1,\"name\":\"%s\",\"sign_secret\":\"%s\"}".printf (name, Base64.encode (string.nfill (32, letter).data)));
    if (directory != "") put (name + "/directory.json", directory);
    return new Members (at (name));
}
SignedSite take (SiteStand stand, string file) throws Error {
    var loop = new MainLoop ();
    AsyncResult? done = null;
    stand.take.begin (file, (o, r) => { done = r; loop.quit (); });
    loop.run ();
    return stand.take.end (done);
}
SignedSite publish (SiteStand stand, SignedSite s, string folder, Members me) throws Error {
    var loop = new MainLoop ();
    AsyncResult? done = null;
    stand.publish.begin (s, folder, me, (o, r) => { done = r; loop.quit (); });
    loop.run ();
    return stand.publish.end (done);
}
/// Why a file isn't taken; "" when it is.
string trouble (SiteStand stand, string file) {
    try { take (stand, file); return ""; }
    catch (SiteTrouble.FORGED e) { return "forged"; }
    catch (SiteTrouble.OLDER e) { return "older"; }
    catch (SiteTrouble.TOO_BIG e) { return "big"; }
    catch (SiteTrouble.NO_PAGES e) { return "no pages"; }
    catch (Error e) { return "unreadable"; }
}
/// The file again, with one of its parts changed, left out (null) or added.
void change (string file, string name, string? words, string to) throws Error {
    var from = new Ext.ZipRead (file, 1 << 30);
    var zip = new ZipStore ();
    bool there = false;
    foreach (unowned string n in new string[] { "site.json", "pages/index.html", "pages/more/index.html", "pages/more/é a.css" }) {
        there |= n == name;
        if (n != name) zip.add (n, from.read (n));
        else if (words != null) zip.add (n, words.data);
    }
    if (!there) zip.add (name, words.data);
    FileUtils.set_data (to, zip.finish ().get_data ());
}
string inside (string file, string name) throws Error { var b = new Ext.ZipRead (file, 1 << 30).read (name); b += 0; return (string) b; }

void run (string[] words) throws Error {
    int status;
    string said;
    Process.spawn_sync (null, words, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL, null, null, out said, out status);
    if (status != 0) throw new IOError.FAILED ("%s: %s", words[0], said);
}
/// The hub as tools/publish-hub.sh signs it, made at a given time.
uint8[] hub_file (string home, string key, int64 made, string extra = "") throws Error {
    var zip = new ZipStore ();
    zip.add ("index.html", @"<title>Hub $made</title>".data);
    zip.add ("listing.json", "{\"Made\":%s,\"Parts\":[{\"Id\":\"party\",\"Name\":\"The Party\",\"Sites\":1}]}".printf (made.to_string ()).data);
    if (extra != "") zip.add (extra, "x".data);
    FileUtils.set_data (at ("hub.zip"), zip.finish ().get_data ());
    run ({ "gpg", "--homedir", home, "--batch", "--yes", "-u", key, "--sign", "-o", at ("hub.gpg"), at ("hub.zip") });
    uint8[] all;
    FileUtils.get_data (at ("hub.gpg"), out all);
    return all;
}
/// What came of asking: "new", "same", or "refused".
string looked (HubNews news, int64 than) {
    var loop = new MainLoop ();
    AsyncResult? done = null;
    news.look.begin (than, (o, r) => { done = r; loop.quit (); });
    loop.run ();
    try { return news.look.end (done) ? "new" : "same"; } catch (Error e) { return "refused"; }
}
void hub_news () throws Error {
    if (Environment.find_program_in_path ("gpg") == null || Environment.find_program_in_path ("gpgv") == null) { print ("SKIP a newer hub: it needs gpg\n"); return; }
    var home = at ("gnupg");
    DirUtils.create (home, 0700);
    foreach (var who in new string[] { "committee", "eve" }) run ({ "gpg", "--homedir", home, "--batch", "--passphrase", "", "--quick-gen-key", who + "@example.invalid", "ed25519", "sign", "never" });
    run ({ "gpg", "--homedir", home, "--batch", "--yes", "--output", at ("key.gpg"), "--export", "committee@example.invalid" });
    uint8[]? there = null;
    int asked = 0;
    var server = new Soup.Server (null);
    server.add_handler ("/hub.gpg", (s, msg) => {
        asked++;
        msg.set_status (there != null ? 200 : 404, null);
        if (there != null) msg.set_response ("application/octet-stream", Soup.MemoryUse.COPY, there);
    });
    server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
    var news = new HubNews (at ("news"), server.get_uris ().data.to_string () + "hub.gpg", at ("key.gpg"));
    check (news.due (3600) && looked (news, 0) == "same" && !news.kept ().here, "no hub was published yet");
    check (!news.due (3600) && news.due (0) && asked == 1, "and it isn't time to look again");
    there = hub_file (home, "committee@example.invalid", 200);
    check (looked (news, 300) == "same" && !news.kept ().here, "one that's older than the installed one is left");
    check (looked (news, 100) == "new" && news.kept ().here && news.kept ().made == 200 && news.kept ().parts ()[0].sites == 1, "a newer one is taken");
    there = hub_file (home, "eve@example.invalid", 400);
    check (looked (news, 100) == "refused", "not when somebody else signed it");
    there = hub_file (home, "committee@example.invalid", 400);
    there[there.length / 2] ^= 1;
    check (looked (news, 100) == "refused", "nor when it was changed");
    FileUtils.get_data (at ("hub.zip"), out there);
    check (looked (news, 100) == "refused", "nor when nobody signed it");
    there = hub_file (home, "committee@example.invalid", 400, "../out.html");
    check (looked (news, 100) == "refused" && !FileUtils.test (at ("news/out.html"), FileTest.EXISTS), "nor with a file that would go outside");
    there = hub_file (home, "committee@example.invalid", 150);
    check (looked (news, 100) == "same" && news.kept ().made == 200, "an older edition can't come back");
    there = hub_file (home, "committee@example.invalid", 500);
    check (looked (news, 100) == "new" && news.kept ().made == 500 && !FileUtils.test (at ("news/coming"), FileTest.EXISTS), "and the next one takes its place");
    check (looked (new HubNews (at ("other"), server.get_uris ().data.to_string () + "hub.gpg", null), 0) == "refused", "without the project's key nothing is taken");
    Posix.system ("gpgconf --homedir '%s' --kill all >/dev/null 2>&1".printf (home));
}

int main (string[] args) {
    try {
        dir = DirUtils.make_tmp ("sites-XXXXXX");
        var ana = person ("Ana", 'a');
        var eve = person ("Eve", 'e');
        // RFC 8032's first test, so that Messenger's library and this one mean the same by a key
        uint8[] secret = { 0x9d, 0x61, 0xb1, 0x9d, 0xef, 0xfd, 0x5a, 0x60, 0xba, 0x84, 0x4a, 0xf4, 0x92, 0xec, 0x2c, 0xc4, 0x44, 0x49, 0xc5, 0x69, 0x7b, 0x32, 0x69, 0x19, 0x70, 0x3b, 0xac, 0x03, 0x1c, 0xae, 0x7f, 0x60 };
        check (Base64.encode (Keys.Member.public_half (secret).get_data ()) == "11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=", "a key's public half is the one the standard gives");

        put ("folder/index.html", "<title>Bulletin</title><p>One");
        put ("folder/more/index.html", "<p>More");
        put ("folder/more/é a.css", "p { color: red }");
        put ("folder/run.js", "alert (1)");
        put ("folder/.hidden", "secret");
        put ("outside", "secret");
        FileUtils.symlink (at ("outside"), at ("folder/link.html"));
        int left_out;
        int64 size;
        var list = SignedSite.gather (at ("folder"), out left_out, out size);
        check (list.length == 3 && left_out == 3, "scripts, hidden files and links out of the folder are left out (%d, %d)".printf (list.length, left_out));

        var hers = new SiteStand (at ("hers"));
        var s = new SignedSite ();
        s.name = "Bulletin";
        s.about = "News \"and\" notes";
        s = publish (hers, s, at ("folder"), ana);
        var first = at ("first.crimsonsite");
        FileUtils.set_contents (at ("x"), "");
        File.new_for_path (hers.file_of (s)).copy (File.new_for_path (first), FileCopyFlags.NONE);
        Posix.Stat st;
        Posix.stat (hers.file_of (s), out st);
        check ((st.st_mode & 0777) == 0600, "only their owner can read them");
        var again = new SiteStand (at ("hers"));
        check (again.all ().length == 1 && again.all ()[0].about == s.about && again.folder_of (again.all ()[0]) == at ("folder"), "it's there the next time, with the folder it's made from");

        var his = new SiteStand (at ("his"));
        var got = take (his, first);
        check (got.address == s.address && got.by == "Ana" && got.key == ana.key && got.address.length == 40 && his.folder_of (got) == null, "somebody else can take it in");
        var css = got.at ("/more/%C3%A9%20a.css");
        check (css != null && (string) Bytes.unref_to_data (got.read (css)) != "" && got.read (css).length == 16, "a file is found by its address");
        check (got.at ("/").path == "index.html" && got.at ("").path == "index.html" && got.at ("/more/").path == "more/index.html" && got.at ("/../outside") == null && got.at ("/nothing") == null, "so are a folder's front pages, and nothing else is");

        var bad = at ("bad.crimsonsite");
        change (first, "pages/index.html", "<title>Bulletin</title><p>Two", bad);
        check (trouble (his, bad) == "forged", "a changed page is refused");
        change (first, "pages/extra.html", "x", bad);
        check (trouble (his, bad) == "forged", "so is one that was added");
        change (first, "pages/more/index.html", null, bad);
        check (trouble (his, bad) == "forged", "or taken out");
        var words = inside (first, "site.json");
        change (first, "site.json", words.replace ("Bulletin", "Bulletim"), bad);
        check (trouble (his, bad) == "forged", "or a changed name");
        change (first, "site.json", words.replace (ana.key.replace ("/", "\\/"), eve.key.replace ("/", "\\/")).replace (ana.key, eve.key), bad);
        check (trouble (his, bad) == "forged", "or another's key");
        change (first, "site.json", words.replace ("\"Signature\"", "\"Signed\""), bad);
        check (trouble (his, bad) == "forged", "or no signature");
        change (first, "site.json", words.replace ("\"Format\" : 1", "\"Format\" : 2"), bad);
        check (trouble (his, bad) == "unreadable", "one from a later version says so");
        foreach (unowned string junk in new string[] { "", "PK", "not a zip, but long enough to look at" }) { FileUtils.set_contents (bad, junk); check (trouble (his, bad) == "unreadable", "what isn't a site is refused"); }
        check (his.all ().length == 1 && his.all ()[0].made == got.made, "and the one that was there stays");
        var d = Dir.open (at ("his"));
        int files = 0;
        while (d.read_name () != null) files++;
        check (files == 1, "with nothing left over beside it");

        put ("folder/index.html", "<title>Bulletin</title><p>Two");
        var second = publish (hers, hers.all ()[0], at ("folder"), ana);
        check (second.made > got.made && second.address == got.address, "a new edition is later, even in the same second");
        var newer = take (his, hers.file_of (second));
        check (his.all ().length == 1 && newer.made == second.made, "it takes the older one's place");
        check (trouble (his, first) == "older", "and the older one can't come back");

        var fake = new SignedSite ();
        fake.id = s.id;
        fake.name = "Bulletin";
        var theirs = new SiteStand (at ("theirs"));
        fake = publish (theirs, fake, at ("folder"), eve);
        take (his, theirs.file_of (fake));
        check (fake.address != s.address && his.all ().length == 2, "another's with the same number and name has its own place");

        var gone = new SignedSite ();
        gone.id = s.id;
        gone.name = "Bulletin";
        gone.made = second.made + 5;
        gone.pack (null, ana, bad);
        check (trouble (his, bad) == "" && his.find (s.address).withdrawn && trouble (his, hers.file_of (second)) == "older", "one its publisher takes down is emptied, and stays so");

        his.remove (his.find (s.address));
        check (new SiteStand (at ("his")).all ().length == 1, "one can be removed");
        put ("empty/a.html", "x");
        bool refused = false;
        try { SignedSite.gather (at ("empty"), out left_out, out size); } catch (SiteTrouble.NO_PAGES e) { refused = true; }
        check (refused, "a folder with no front page isn't a site");

        var directory = "{\"kind\":\"crimson-directory\",\"issued\":1,\"members\":[{\"code\":\"%s\"},{\"code\":\"CB1:?\"},7]}".printf (card ("Ana Ruiz", ana.key));
        var ben = person ("Ben", 'b', directory);
        check (ben.known (ana.key) == "Ana Ruiz" && ben.known (eve.key) == null && ben.taken ("ana ruiz", eve.key) && !ben.taken ("Ana Ruiz", ana.key), "the directory says whose key it is, and when a name is somebody else's");
        var nobody = new Members (at ("nowhere"));
        refused = false;
        try { new SignedSite ().pack (at ("folder"), nobody, at ("nobody")); } catch (SiteTrouble.NO_KEY e) { refused = true; }
        check (nobody.key == "" && refused, "without a key nothing is signed");

        // the homepage template (args[1]): all of it goes into a site, and its links lead somewhere in it
        var home = new SignedSite ();
        home.name = "Homepage";
        int linked = 0;
        var lost = "";
        SignedSite.gather (args[1], out left_out, out size);
        home = publish (hers, home, args[1], ana);
        foreach (var p in home.parts) {
            if (!p.path.has_suffix (".html")) continue;
            var html = Bytes.unref_to_data (home.read (p));
            html += 0;
            MatchInfo m;
            new Regex ("(?:href|src)=\"([^\"#:]+)[\"#]").match ((string) html, 0, out m);
            for (; m.matches (); m.next ()) { linked++; if (home.at (m.fetch (1)) == null) lost += m.fetch (1) + " "; }
        }
        check (left_out == 0 && linked > 0 && lost == "", "the homepage template makes a whole site (%d links, lost: %s)".printf (linked, lost));

        // one too big to have in memory twice over: a sparse file, so it takes no room here before it's packed
        put ("films/index.html", "<!doctype html><title>Films</title>");
        var long = File.new_for_path (at ("films/long.mp4")).create (FileCreateFlags.NONE);
        ((Seekable) long).seek ((300 << 20) - 3, SeekType.SET);
        long.write_all ("end".data, null);
        long.close ();
        var films = new SignedSite ();
        films.name = "Films";
        films = publish (hers, films, at ("films"), ana);
        films = take (his, hers.file_of (films));
        var film = films.at ("long.mp4");
        var end = films.read (film);
        check (film.size == 300 << 20 && !films.slow (film) && end.length == film.size && ((string) Bytes.unref_to_data (end.slice (end.length - 3, end.length))).has_prefix ("end"), "a film of 300 MB goes in and comes out whole");
        var opened = SignedSite.open (his.file_of (films));
        check (opened.slow (opened.at ("long.mp4")) && !opened.slow (opened.at ("")), "a big part is looked through once, when it's first shown");
        uint8[] one = { 7 };
        var spoiled = File.new_for_path (at ("spoiled.crimsonsite"));
        File.new_for_path (hers.file_of (films)).copy (spoiled, FileCopyFlags.OVERWRITE);
        var io = spoiled.open_readwrite ();
        io.seek (200 << 20, SeekType.SET);
        io.output_stream.write_all (one, null);
        io.close ();
        check (trouble (his, spoiled.get_path ()) == "forged", "and one byte of it changed is found");
        var left = Dir.open (at ("his"));
        unowned string? each;
        int coming = 0;
        while ((each = left.read_name ()) != null) if (each.has_prefix (".coming")) coming++;
        check (coming == 0, "nothing half done is left behind");

        hub_news ();

        // the hub as it comes with the browser (args[2])
        var hub = new HubFolder (args[2]);
        check (hub.here && hub.made > 0 && hub.at ("/sites.html") != null && hub.at ("/") == hub.at ("/index.html"), "the hub's pages are found");
        check (hub.at ("/../meson.build") == null && hub.at ("/%2e%2e/meson.build") == null && hub.at ("//etc/passwd") == null && hub.at ("/gone.html") == null, "and nothing outside it is");
        put ("hub/listing.json", "{\"Parts\":[{\"Id\":\"unions\",\"Name\":\"Unions\",\"Sites\":2},{\"Id\":\"x\"},{\"Id\":\"\",\"Name\":\"TBD\"},7],\"Sites\":[]}");
        var parts = new HubFolder (at ("hub")).parts ();
        check (hub.parts ().length == 5 && parts.length == 2 && parts[0].name == "Unions" && parts[0].sites == 2 && parts[1].id == "" && parts[1].name == "TBD", "with what's in each part of its listing");
        check (!new HubFolder (at ("hub")).here && new HubFolder (at ("none")).parts ().length == 0, "without its pages it isn't there");
    } catch (Error e) { check (false, e.message); }
    print ("%d failed\n", failed);
    return failed > 0 ? 1 : 0;
}
