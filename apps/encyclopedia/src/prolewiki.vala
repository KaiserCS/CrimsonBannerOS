// SPDX-License-Identifier: GPL-3.0-or-later
// ProleWiki has no ready-made copy to download, so this makes one, when a person asks and on their computer: it reads
// the wiki's pages one at a time, as its robots.txt allows, and writes them into a ZIM file like Kiwix's. Reading takes
// hours. What has come is kept in a folder beside the downloads, so a copy that was stopped goes on from there.
namespace Encyclopedia {

/// ProleWiki in one language.
public class WikiSite : Object {
    public string code { get; construct; }      // as in its address
    public string iso { get; construct; }       // as ZIM files have it
    public string name { get; construct; }
    public string special;                      // what its special pages' names begin with: those aren't to be read
    public WikiSite (string code, string iso, string name, string special) {
        Object (code: code, iso: iso, name: name);
        this.special = special;
    }
    public static WikiSite[] all () {
        return {
            new WikiSite ("en", "eng", "English", "Special"), new WikiSite ("es", "spa", "Español", "Especial"),
            new WikiSite ("pt", "por", "Português", "Especial"), new WikiSite ("de", "deu", "Deutsch", "Spezial"),
            new WikiSite ("fr", "fra", "Français", "Spécial"), new WikiSite ("ru", "rus", "Русский", "Служебная"),
            new WikiSite ("el", "ell", "Ελληνικά", "Ειδικό"), new WikiSite ("zh", "zho", "中文", "Special"),
            new WikiSite ("fa", "fas", "فارسی", "ویژه")
        };
    }
}

/// The part of robots.txt that is for every program.
public class Robots : Object {
    private string[] rules = {};        // "+/path" or "-/path"
    public double delay = 0;            // seconds between two requests, when it asks for that

    public Robots (string text) {
        bool ours = false, naming = false;
        foreach (var raw in text.split ("\n")) {
            int hash = raw.index_of_char ('#');
            var line = (hash < 0 ? raw : raw.substring (0, hash)).strip ();
            int colon = line.index_of_char (':');
            if (colon < 0) continue;
            var key = line.substring (0, colon).strip ().down ();
            var value = line.substring (colon + 1).strip ();
            if (key == "user-agent") {
                if (!naming) ours = false;
                naming = true;
                if (value == "*") ours = true;
                continue;
            }
            naming = false;
            if (!ours || value == "" || value == "$") continue;
            if (key == "allow") rules += "+" + value;
            else if (key == "disallow") rules += "-" + value;
            else if (key == "crawl-delay") delay = double.parse (value).clamp (0, 60);
        }
    }

    /// The longest rule that fits decides, and between two as long, the one that allows.
    public bool allows (string path) {
        int best = -1;
        bool yes = true;
        foreach (var r in rules) {
            var rule = r.substring (1);
            if (rule.length < best || !fits (rule, path)) continue;
            if (rule.length == best) yes = yes || r[0] == '+'; else yes = r[0] == '+';
            best = rule.length;
        }
        return yes;
    }

    private static bool fits (string rule, string path) {
        bool whole = rule.has_suffix ("$");
        var parts = (whole ? rule.substring (0, rule.length - 1) : rule).split ("*");
        if (!path.has_prefix (parts[0])) return false;
        int at = parts[0].length;
        for (int i = 1; i < parts.length; i++) {
            if (whole && i == parts.length - 1) return path.substring (at).has_suffix (parts[i]);
            at = path.index_of (parts[i], at);
            if (at < 0) return false;
            at += parts[i].length;
        }
        return !whole || at == path.length;
    }
}

public class ProleWiki : Object {
    public enum Stage { PAGES, PICTURES, WRITING }
    /// How far it is: of so many that are known by now.
    public delegate void Progress (Stage stage, int done, int known);

    // the kinds of page (WikiPage.part) that make up its library, its essays, its quotations and its portals
    private const int[] EXTRAS = { 3000, 3002, 3008, 3010 };
    private const int CATEGORY = 14;
    private const int64 SPARE = 256 * 1024 * 1024;
    private const int MOST = 64 * 1024 * 1024;          // the longest page or picture it takes

    // the wiki's own sheet is among what programs may not fetch: this is enough for its boxes, pictures and tables, here and
    // in other readers of such files
    private const string STYLE = """body { font-family: sans-serif; line-height: 1.55; }
.infobox { float: right; clear: right; width: 280px !important; margin: 0 0 16px 22px; border: 1px solid #a2a9b1; }
.infobox th { text-align: left; vertical-align: top; } .infobox td { vertical-align: top; }
figure { margin: 4px 0 16px 22px; float: right; clear: right; max-width: 260px; } figure.mw-halign-left { float: left; clear: left; margin: 4px 22px 16px 0; }
figure.mw-halign-center, figure.mw-halign-none { float: none; margin: 8px auto 16px; }
.gallery { list-style: none; padding: 0; } .gallerybox { display: inline-block; vertical-align: top; margin: 0 12px 12px 0; }
.wikitable { border-collapse: collapse; } .wikitable th, .wikitable td { border: 1px solid #a2a9b1; padding: 4px 8px; }
blockquote { margin: 0 0 14px; padding-left: 16px; border-left: 3px solid #a2a9b1; }
.navbox, .metadata { clear: both; } .mw-references-columns { columns: 30em; } .noprint, .mw-empty-elt { display: none; }
""";

    public WikiSite site { get; construct; }
    public bool extras { get; construct; }
    public bool pictures { get; construct; }
    public string folder { get; construct; }
    /// Pages the server couldn't give, when a copy is finished.
    public int missing { get; private set; default = 0; }

    // for the tests, which have a wiki of their own; the least time between two requests in milliseconds
    public string address;
    public string[] picture_hosts;
    public int pause = 500;
    /// The most pages it reads (0: all), to try it without troubling the server much.
    public int most = 0;

    private class Kept { public string name; public string kind = ""; public int64 at; public int packed; public int size; public string heading = ""; }

    private Soup.Session session;
    private Cancellable cancel;
    private HashTable<string, Robots> robots = new HashTable<string, Robots> (str_hash, str_equal);
    private HashTable<string, int> parts = new HashTable<string, int> (str_hash, str_equal);     // what a name begins with → its kind
    private GenericArray<string> found = new GenericArray<string> ();                            // names in the order they were met
    private GenericSet<string> met = new GenericSet<string> (str_hash, str_equal);
    private GenericSet<string> done = new GenericSet<string> (str_hash, str_equal);
    private GenericArray<Kept> pages = new GenericArray<Kept> ();
    private HashTable<string, Kept> page_named = new HashTable<string, Kept> (str_hash, str_equal);
    private HashTable<string, string> other_names = new HashTable<string, string> (str_hash, str_equal);
    private GenericArray<string> pictures_met = new GenericArray<string> ();
    private HashTable<string, Kept> picture_at = new HashTable<string, Kept> (str_hash, str_equal);
    private string main = "";
    private FileOutputStream journal;
    private FileOutputStream bodies;
    private int64 bodies_end;
    private int waiting;                // found and not yet read
    private int64 told;
    private int failures;

    public ProleWiki (WikiSite site, bool extras, bool pictures, string folder) {
        Object (site: site, extras: extras, pictures: pictures, folder: folder);
        address = "https://%s.prolewiki.org".printf (site.code);
        picture_hosts = { "%s.prolewiki.org".printf (site.code), "shared.prolewiki.org" };
    }

    private string book_name { owned get { return "prolewiki_%s_%s".printf (site.code, extras ? "all" : "articles"); } }
    private string flavour { get { return pictures ? "maxi" : "nopic"; } }
    private string state { owned get { return Path.build_filename (folder, "%s_%s.part".printf (book_name, flavour)); } }

    /// Whether there's a copy of this kind that was stopped.
    public bool begun { get { return FileUtils.test (Path.build_filename (state, "journal"), FileTest.EXISTS); } }

    /// Deletes what a stopped copy left.
    public void forget () { remove_all (state); }

    private static void remove_all (string path) {
        if (!FileUtils.test (path, FileTest.IS_SYMLINK)) {
            try {
                var d = Dir.open (path);
                string? n;
                while ((n = d.read_name ()) != null) remove_all (Path.build_filename (path, n));
            } catch (Error e) { }       // a file
        }
        FileUtils.remove (path);
    }

    /// Makes the copy and gives its file.
    public async string copy (owned Progress progress, Cancellable cancel) throws Error {
        this.cancel = cancel;
        string? file = null;
        Error? wrong = null;
        SourceFunc back = copy.callback;
        new Thread<void> ("prolewiki", () => {
            try { file = run ((stage, n, of) => {
                var now = get_monotonic_time ();
                if (now - told < 200000 && n != of) return;
                told = now;
                Idle.add (() => { progress (stage, n, of); return Source.REMOVE; });
            }); }
            catch (Error e) { wrong = e; }
            Idle.add ((owned) back);
        });
        yield;
        if (wrong != null) throw wrong;
        return file;
    }

    private string run (Progress progress) throws Error {
        session = new Soup.Session ();
        session.user_agent = Kiwix.AGENT;
        session.timeout = 60;
        if (DirUtils.create_with_parents (state, 0755) != 0) throw new NetError.FAILED ("%s couldn't be made: %s.", state, strerror (errno));
        look_for_room ();
        try {
            open_state ();
            if (main == "") begin ();
            read_pages (progress);
            if (pictures) read_pictures (progress);
        } finally {
            try { if (journal != null) journal.close (); if (bodies != null) bodies.close (); } catch (Error e) { }
        }
        var file = write (progress);
        forget ();
        return file;
    }

    // ── what has come so far ──

    // One line for each thing learnt, its parts between tabs. A page's own line comes after those of what was found in it, so a
    // page that was being read when the program stopped is read again.
    //   M name                                      the page to begin with
    //   S beginning kind                            what names that begin so are
    //   F name                                      met in a link
    //   G address                                   a picture met in a page
    //   P name heading place packed size            read, and where its text is in the other file
    //   I address kind place packed size            a picture, the same
    //   R name other                                another name for a page
    //   N name                                      read, or not there, and not kept
    private void open_state () throws Error {
        var file = File.new_for_path (Path.build_filename (state, "journal"));
        if (file.query_exists ()) {
            uint8[] data;
            file.load_contents (null, out data, null);
            int whole = data.length;
            while (whole > 0 && data[whole - 1] != '\n') whole--;       // the last line may be cut short
            var text = new StringBuilder.sized (whole + 1);
            text.append_len ((string) data, whole);
            foreach (var line in text.str.split ("\n")) if (line != "") take (line.split ("\t"));
            journal = file.append_to (FileCreateFlags.NONE);
            if (whole < data.length) journal.truncate (whole, null);
        } else journal = file.append_to (FileCreateFlags.NONE);
        var second = File.new_for_path (Path.build_filename (state, "bodies"));
        bodies = second.append_to (FileCreateFlags.NONE);
        bodies_end = second.query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size ();
    }

    private void take (string[] p) {
        if (p.length < 2) return;
        switch (p[0]) {
        case "M": main = p[1]; break;
        case "S": if (p.length > 2) parts[p[1]] = int.parse (p[2]); break;
        case "F": if (met.add (p[1])) found.add (p[1]); break;
        case "G": if (met.add ("|" + p[1])) pictures_met.add (p[1]); break;
        case "P": case "I":
            if (p.length < 6) return;
            var k = new Kept () { name = p[1], at = int64.parse (p[3]), packed = int.parse (p[4]), size = int.parse (p[5]) };
            if (p[0] == "I") { k.kind = p[2]; picture_at[k.name] = k; }
            else if (!(k.name in page_named)) { k.heading = p[2]; pages.add (k); page_named[k.name] = k; done.add (k.name); }
            break;
        case "R": if (p.length > 2) { other_names[p[1]] = p[2]; done.add (p[1]); } break;
        case "N": done.add (p[1]); break;
        }
    }

    private void note (string[] p) throws Error {
        size_t n;
        foreach (var x in p) if (x.contains ("\t") || x.contains ("\n")) return;
        journal.write_all ((string.joinv ("\t", p) + "\n").data, out n);
        take (p);
    }

    private void keep (string letter, string name, string about, uint8[] data) throws Error {
        var packed = Packing.pack (data);
        size_t n;
        bodies.write_all (packed, out n);
        var at = bodies_end;
        bodies_end += packed.length;
        note ({ letter, name, about, at.to_string (), packed.length.to_string (), data.length.to_string () });
    }

    private void look_for_room () throws Error {
        var info = File.new_for_path (folder).query_filesystem_info (FileAttribute.FILESYSTEM_FREE);
        // the finished file is written beside what has come
        if ((int64) info.get_attribute_uint64 (FileAttribute.FILESYSTEM_FREE) < bodies_end * 2 + SPARE)
            throw new NetError.NO_ROOM ("There isn't enough room left in %s. What has come is kept: make room and carry on.", folder);
    }

    // ── the pages ──

    /// The kind of page a name is for, by how it begins: 0 also for one that can't be known yet.
    private int part_of (string name) {
        int colon = name.index_of_char (':');
        if (colon <= 0) return 0;
        var beginning = name.substring (0, colon);
        return beginning == site.special || beginning == "Special" ? -1 : parts[beginning];
    }

    private bool wanted (int part) { return part == 0 || part == CATEGORY || extras && part in EXTRAS; }

    private void begin () throws Error {
        string kind;
        var first = fetch ("/", out kind);
        var name = "";
        if (first != null) { var p = new WikiPage (first); name = p.name; }
        if (name == "") throw new NetError.FAILED ("ProleWiki's server didn't answer with its first page. Try again later.");
        if (extras && site.code == "en") note ({ "F", "ProleWiki:Library" });       // the way into its library
        read_page (name, first);
        note ({ "M", name });
    }

    private void read_pages (Progress progress) throws Error {
        waiting = 0;
        for (int i = 0; i < found.length; i++) if (!(found[i] in done)) waiting++;
        for (int i = 0; i < found.length; i++) {        // it grows while it's read
            var name = found[i];
            if (name in done) continue;
            waiting--;
            if (name[0] != '|' && name != "ProleWiki:Library" && !wanted (part_of (name))) { done.add (name); continue; }
            if (most > 0 && pages.length >= most) break;
            string kind;
            var html = fetch (name[0] == '|' ? name.substring (1) : "/wiki/" + WikiPage.escape (name), out kind);
            if (html != null && kind != "") read_page (name, html);
            else if (failures > 0) missing++;
            else {
                if (html != null) learn (new WikiPage (html));
                note ({ "N", name });
            }
            progress (Stage.PAGES, (int) done.length, (int) done.length + waiting);
            if (i % 50 == 0) look_for_room ();
        }
    }

    private void read_page (string asked, string html) throws Error {
        var p = new WikiPage (html);
        if (p.name == "") { note ({ "N", asked }); return; }
        if (p.name in page_named) {                 // another name for one that's here
            if (asked != p.name) note ({ "R", asked, p.name });
            return;
        }
        learn (p);
        bool first = main == "";                    // it's among the wiki's own pages, but it's where people begin
        if (wanted (p.part) || first || asked == "ProleWiki:Library") {
            foreach (var l in p.links) if (!(l in met) && wanted (part_of (l))) { note ({ "F", l }); if (!(l in done)) waiting++; }
            foreach (var m in p.more) if (!(("|" + m) in met)) { note ({ "F", "|" + m }); waiting++; }
        }
        if ((p.part != CATEGORY && wanted (p.part) || first) && p.content != "") {
            if (pictures) foreach (var src in p.pictures) {
                var full = picture_address (src);
                if (full != "" && !(("|" + full) in met)) note ({ "G", full });
            }
            keep ("P", p.name, p.heading, p.content.data);
            if (asked != p.name) note ({ "R", asked, p.name });
        } else note ({ "N", asked });
    }

    /// Names in the wiki's own language that begin like this one's are the same kind of page.
    private void learn (WikiPage p) throws Error {
        int colon = p.name.index_of_char (':');
        if (p.part != 0 && colon > 0 && !(p.name.substring (0, colon) in parts)) note ({ "S", p.name.substring (0, colon), p.part.to_string () });
    }

    private string picture_address (string src) {
        try {
            var u = Uri.parse_relative (Uri.parse (address, UriFlags.ENCODED), src, UriFlags.ENCODED);
            return u.get_host () in picture_hosts ? u.to_string () : "";
        } catch (Error e) { return ""; }
    }

    private void read_pictures (Progress progress) throws Error {
        for (int i = 0; i < pictures_met.length; i++) {
            var a = pictures_met[i];
            if (a in picture_at) continue;
            string kind;
            var b = fetch_bytes (a, out kind);
            if (b != null && kind.has_prefix ("image/")) keep ("I", a, kind, b.get_data ());
            else if (failures == 0) note ({ "I", a, "", "0", "0", "0" });      // not there
            progress (Stage.PICTURES, i + 1, pictures_met.length);
            if (i % 50 == 0) look_for_room ();
        }
    }

    // ── asking the server ──

    private void wait (double seconds) throws Error {
        var until = get_monotonic_time () + (int64) (seconds * 1000000);
        while (get_monotonic_time () < until) {
            cancel.set_error_if_cancelled ();
            Thread.usleep ((ulong) int64.min (50000, int64.max (1, until - get_monotonic_time ())));
        }
    }

    private Robots rules_of (Uri u) throws Error {
        var host = "%s://%s:%d".printf (u.get_scheme (), u.get_host (), u.get_port ());
        if (host in robots) return robots[host];
        var msg = new Soup.Message.from_uri ("GET", Uri.parse_relative (u, "/robots.txt", UriFlags.ENCODED));
        var b = session.send_and_read (msg, cancel);
        // no such file: nothing is forbidden. A server in trouble hasn't said so
        if (msg.status_code >= 500 || msg.status_code == 429) throw new NetError.FAILED ("ProleWiki's server is busy (%u). Try again in a while.", msg.status_code);
        var r = new Robots (msg.status_code == 200 ? text_of (b) : "");
        robots[host] = r;
        return r;
    }

    private static string text_of (Bytes b) {
        var s = new StringBuilder.sized (b.length + 1);
        s.append_len ((string) b.get_data (), (ssize_t) b.length);
        return s.str.make_valid ();
    }

    private string? fetch (string path, out string kind) throws Error {
        var b = fetch_bytes (address + path, out kind);
        return b != null ? text_of (b) : null;
    }

    /// null when it may not be read, and when the server failed at it (failures is above 0 then). For a page that isn't
    /// there it gives what the server says about that, with no kind.
    private Bytes? fetch_bytes (string from, out string kind) throws Error {
        kind = "";
        var u = Uri.parse (from, UriFlags.ENCODED);
        for (int tries = 0, moves = 0; ; ) {
            cancel.set_error_if_cancelled ();
            var rules = rules_of (u);
            if (!rules.allows (u.get_path () + (u.get_query () != null ? "?" + u.get_query () : ""))) { failures = 0; return null; }
            var msg = new Soup.Message.from_uri ("GET", u);
            msg.add_flags (Soup.MessageFlags.NO_REDIRECT);
            var began = get_monotonic_time ();
            Bytes? b = null;
            string trouble = "";
            try { b = read_whole (session.send (msg, cancel)); }
            catch (Error e) {
                if (cancel.is_cancelled ()) throw e;
                trouble = e.message;
            }
            uint code = trouble == "" ? msg.status_code : 0;
            // it waits as long as the server took, so a server under strain is asked less
            double rest = double.max (double.max (pause / 1000.0, (get_monotonic_time () - began) / 1e6), rules.delay);
            if (code == 200) {
                kind = (msg.response_headers.get_content_type (null) ?? "").down ();
                failures = 0;
                wait (rest);
                return b;
            }
            if (code >= 300 && code < 400 && moves++ < 5) {
                var to = msg.response_headers.get_one ("Location");
                var next = to != null ? Uri.parse_relative (u, to, UriFlags.ENCODED) : null;
                wait (rest);
                if (next == null || !(next.get_host () in picture_hosts) || next.get_scheme () != u.get_scheme ()) { failures = 0; return null; }
                u = next;
                continue;
            }
            if (code == 401 || code == 403) throw new NetError.FAILED ("ProleWiki's server doesn't let programs read this now. What has come is kept.");
            if (code >= 300 && code < 500 && code != 429 && code != 408) { failures = 0; wait (rest); return b; }
            if (++tries >= 3) {
                if (code == 429 || code == 503) throw new NetError.FAILED ("ProleWiki's server asks to wait. What has come is kept: carry on in a few hours.");
                if (code == 0) throw new NetError.FAILED ("ProleWiki couldn't be reached. What has come is kept: carry on when the connection is back. (%s)", trouble);
                if (++failures >= 5) throw new NetError.FAILED ("ProleWiki's server is in trouble (%u). What has come is kept: carry on later.", code);
                return null;
            }
            double asked = double.parse (msg.response_headers.get_one ("Retry-After") ?? "0");
            if (asked > 600) throw new NetError.FAILED ("ProleWiki's server asks to wait. What has come is kept: carry on in a few hours.");
            wait (double.max (asked, rest * 10 * tries));
        }
    }

    private Bytes read_whole (InputStream input) throws Error {
        var all = new ByteArray ();
        var buf = new uint8[1 << 16];
        ssize_t n;
        while ((n = input.read (buf, cancel)) > 0) {
            all.append (buf[0 : n]);
            if (all.len > MOST) throw new IOError.FAILED ("too long");
        }
        input.close ();
        return ByteArray.free_to_bytes ((owned) all);
    }

    // ── writing the file ──

    private uint8[] body (FileInputStream from, Kept k) throws Error {
        var packed = new uint8[k.packed];
        size_t n;
        from.seek (k.at, SeekType.SET);
        from.read_all (packed, out n);
        var data = n == packed.length ? Packing.unpack (packed, k.size) : null;
        if (data == null) throw new NetError.WRONG ("What was kept of the copy is damaged. Start again.");
        return data;
    }

    private string here (string name) {
        if (name in page_named) return name;
        var other = other_names[name];
        return other != null && other in page_named ? other : "";
    }

    private static string picture_path (string from) {
        var end = from.split ("?")[0];
        int dot = end.last_index_of_char ('.');
        var kind = dot > 0 && end.length - dot <= 5 ? end.substring (dot).down () : "";
        return "_pictures/" + Checksum.compute_for_string (ChecksumType.SHA1, from).substring (0, 20) + kind;       // no page's name begins with _
    }

    private string write (Progress progress) throws Error {
        look_for_room ();
        var now = new DateTime.now_local ();
        var final = Path.build_filename (folder, "%s_%s_%s.zim".printf (book_name, flavour, now.format ("%Y-%m")));
        var unfinished = Path.build_filename (state, "whole");
        var from = File.new_for_path (Path.build_filename (state, "bodies")).read ();
        var w = new ZimWriter (unfinished);
        string[] kinds = { "title", "fulltext" };
        foreach (var k in kinds) remove_all (Path.build_filename (state, k));
        var titles = IndexWriter.make (Path.build_filename (state, "title"), site.iso, false);
        var texts = IndexWriter.make (Path.build_filename (state, "fulltext"), site.iso, true);
        bool ok = titles != null && texts != null;
        var rtl = site.code == "fa" ? " dir=\"rtl\"" : "";
        for (int i = 0; ok && i < pages.length; i++) {
            cancel.set_error_if_cancelled ();
            var p = pages[i];
            var data = body (from, p);
            var s = new StringBuilder.sized (data.length + 1);
            s.append_len ((string) data, data.length);
            var content = s.str;
            if (!pictures) {                        // without the frames and captions of pictures that aren't there
                content = Html.without (content, "figure");
                content = WikiPage.without_class (content, "ul", "gallery");
            }
            content = WikiPage.linked (content, p.name, address, here, (src) => {
                var full = pictures ? picture_address (src) : "";
                var k = full != "" ? picture_at[full] : null;
                return k != null && k.size > 0 ? picture_path (full) : "";
            });
            var up = "";
            for (int c = 0; c < p.name.length; c++) if (p.name[c] == '/') up += "../";
            var html = new StringBuilder ("<!DOCTYPE html><html class=\"client-nojs skin-theme-clientpref-day\" lang=\"%s\"%s><head><meta charset=\"utf-8\"><title>".printf (site.code, rtl));
            var heading = Markup.escape_text (p.heading);
            html.append (heading);
            html.append ("</title><link rel=\"stylesheet\" href=\"%s_style.css\"></head><body><h1 id=\"firstHeading\" class=\"firstHeading\">".printf (up == "" ? "./" : up));
            html.append (heading);
            html.append ("</h1><div class=\"mw-parser-output\">");
            html.append (content);
            html.append ("</div><div class=\"zim-footer\">From <a href=\"%s/wiki/%s\">ProleWiki</a>, which names its writers in the page's history. Copied in %s.</div></body></html>".printf (
                address, WikiPage.escape (p.name), Book.month (now.format ("%Y-%m-%d"))));
            var title = p.name.replace ("_", " ");
            w.add ('C', p.name, title, "text/html", html.str.data);
            ok = titles.add ("C/" + p.name, title, null) && texts.add ("C/" + p.name, title, Html.reading (html.str));
            progress (Stage.WRITING, i + 1, pages.length);
        }
        foreach (var name in other_names.get_keys ()) {
            var to = here (name);
            if (to == "" || name in page_named || name[0] == '|') continue;
            var title = name.replace ("_", " ");
            w.redirect (name, title, to);
            ok = ok && titles.add ("C/" + name, title, null);
        }
        foreach (var a in pictures_met.data) {
            var k = picture_at[a];
            if (k != null && k.size > 0) w.add ('C', picture_path (a), "", k.kind, body (from, k), false);
        }
        w.add ('C', "_style.css", "", "text/css", STYLE.data);
        w.main = main;
        string[] about = {
            "Name", book_name, "Title", "ProleWiki", "Language", site.iso, "Date", now.format ("%Y-%m-%d"), "Flavour", flavour,
            "Description", extras ? "The communist encyclopedia, with its library and essays" : "The communist encyclopedia",
            "Creator", "ProleWiki's editors", "Publisher", "Copied on this computer by Encyclopedia", "Source", address.replace ("https://", ""),
            "Counter", "text/html=%d".printf (pages.length)
        };
        for (int i = 0; i < about.length; i += 2) w.add ('M', about[i], "", "text/plain", about[i + 1].data);
        var whole = Path.build_filename (state, "title.db");
        ok = ok && titles.finish (whole);
        if (ok) w.add_file ('X', "title/xapian", "application/octet-stream+xapian", whole);
        whole = Path.build_filename (state, "fulltext.db");
        ok = ok && texts.finish (whole);
        if (ok) w.add_file ('X', "fulltext/xapian", "application/octet-stream+xapian", whole);
        if (!ok) throw new NetError.FAILED ("The copy couldn't be put together: there may be no room left in %s. What has come is kept.", folder);
        w.finish ();
        if (FileUtils.rename (unfinished, final) != 0) throw new NetError.FAILED ("%s couldn't be given its name: %s.", unfinished, strerror (errno));
        return final;
    }
}

}
