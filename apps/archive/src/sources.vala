// SPDX-License-Identifier: GPL-3.0-or-later
// Where free books come from: Project Gutenberg (its catalogue file and mirror), Wikisource (its search and
// Wikimedia's EPUB export), the Marxists Internet Archive (its ebook index), ProleWiki's library (prolewiki.vala) and any
// OPDS catalogue a person adds.
// The network is used only at a person's request, through libsoup.
namespace PeoplesArchive {

/// A book a source offers.
public class Listing : Object {
    public string title = "";
    public string author = "";
    public string summary = "";
    public string language = "";
    /// The book's own page, where a person can read about it (also how the shelf knows it has it).
    public string page = "";
    /// The file to download, when known already.
    public string? download;
    /// An OPDS feed of the book's own, which names its files (when the download isn't known yet).
    public string? feed;
    public string licence = "";
    public string source = "";
    /// Not a book but a list of them: what to search for to open it.
    public string? shelf;
}

public class Results : Object {
    public GenericArray<Listing> books = new GenericArray<Listing> ();
    public string? next;
    public string? note;
}

public errordomain NetError {
    /// Busy, or turning programs away (503, 429).
    BUSY,
    /// Not there (404, 410).
    NOT_FOUND,
    /// Refused (401, 403).
    REFUSED,
    /// Anything else the source answered.
    FAILED,
    /// It sent a web page, not a book.
    NOT_A_BOOK,
    /// Larger than People's Archive takes.
    TOO_LARGE,
    /// No file of the book to be had.
    NO_FILE
}

/// Somewhere free books come from.
public abstract class Source : Object {
    public abstract string name { get; }
    public abstract string about { get; }
    /// The terms its books come under, as the source states them.
    public abstract string licence { get; }
    /// Who runs it (PRINCIPLES.md: who controls each thing we depend on).
    public abstract string run_by { get; }
    /// A search, or with an empty query what it offers to browse; next: a page of results after the first.
    public abstract async Results search (Net net, string query, string? next, Cancellable? c) throws Error;
    /// The file to download for a listing.
    public virtual async string? download_for (Net net, Listing l, Cancellable? c) throws Error { return l.download; }
    /// Puts a book in a file.
    public virtual async void fetch_book (Net net, Listing l, string file, Progress? progress, Cancellable? c) throws Error {
        var url = yield download_for (net, l, c);
        if (url == null) throw new NetError.NO_FILE ("the source doesn't offer this book as an EPUB or text file.");
        yield net.download (url, file, progress, c, user);
    }
    /// A search that has to read many pages first says how far it is.
    public signal void reading (int done, int of);
    /// The user name to sign in with, for a catalogue that asks.
    public virtual string? user { get { return null; } }
}

public delegate void Progress (double fraction);

/// The network, only ever at a person's request: a search or a download they asked for. Every request says who's
/// asking (People's Archive, and where its source is), as sources ask apps to.
public class Net : Object {
    public const string AGENT = "PeoplesArchive/1.0 (Crimson Banner OS; +https://github.com/KaiserCS/CrimsonBannerOS)";
    public const int64 MAX_DOWNLOAD = 300 * 1024 * 1024;
    private Soup.Session session;
    /// Tests: every request goes here instead (scheme and host replaced), with no proxy.
    private string? stand_in;

    public Net (string? stand_in = null) {
        this.stand_in = stand_in;
        session = new Soup.Session ();
        session.user_agent = AGENT;
        session.timeout = 90;
        if (stand_in != null) session.proxy_resolver = null;
    }

    private Soup.Message request (string method, string url, string? user = null) throws Error {
        var target = url;
        if (stand_in != null) {
            var u = Uri.parse (url, UriFlags.ENCODED);
            var q = u.get_query ();
            target = stand_in + u.get_path () + (q != null ? "?" + q : "");
        }
        var msg = new Soup.Message (method, target);
        if (msg == null) throw new NetError.FAILED ("%s isn't an address People's Archive can use.", url);
        if (user != null && user.strip ().length > 0)
            msg.request_headers.replace ("Authorization", "Basic " + Base64.encode ((user.strip () + ":").data));
        return msg;
    }

    public async string text (string url, Cancellable? c = null, string? user = null) throws Error {
        var msg = request ("GET", url, user);
        var bytes = yield session.send_and_read_async (msg, Priority.DEFAULT, c);
        if (msg.status_code == 401) throw new NetError.REFUSED ("This catalogue needs you to sign in (Sources: its user name or email).");
        check (msg, url);
        return as_text (bytes);
    }

    /// Whether a file is there (a HEAD request; 404 and 410: no).
    public async bool exists (string url, Cancellable? c = null) throws Error {
        var msg = request ("HEAD", url);
        yield session.send_and_read_async (msg, Priority.DEFAULT, c);
        if (msg.status_code == 404 || msg.status_code == 410) return false;
        check (msg, url);
        return true;
    }

    /// Downloads any file (a catalogue) as it is.
    public async void fetch (string url, string file, Cancellable? c = null) throws Error {
        var msg = request ("GET", url);
        var input = yield session.send_async (msg, Priority.DEFAULT, c);
        check (msg, url);
        var output = File.new_for_path (file).replace (null, false, FileCreateFlags.NONE, c);
        yield output.splice_async (input, OutputStreamSpliceFlags.CLOSE_SOURCE | OutputStreamSpliceFlags.CLOSE_TARGET, Priority.DEFAULT, c);
    }

    /// Downloads a book to a file; it has to be an EPUB (a zip) or plain text, not a web page.
    public async void download (string url, string file, Progress? progress = null, Cancellable? c = null, string? user = null) throws Error {
        var msg = request ("GET", url, user);
        var input = yield session.send_async (msg, Priority.DEFAULT, c);
        check (msg, url);
        int64 total = msg.response_headers.get_encoding () == Soup.Encoding.CONTENT_LENGTH ? msg.response_headers.get_content_length () : 0;
        if (total > MAX_DOWNLOAD) throw new NetError.TOO_LARGE ("The book is larger than People's Archive takes (300 MB).");
        var type = msg.response_headers.get_content_type (null) ?? "";
        var output = File.new_for_path (file).replace (null, false, FileCreateFlags.NONE, c);
        var buf = new uint8[81920];
        int64 got = 0;
        try {
            while (true) {
                var got_now = yield input.read_async (buf, Priority.DEFAULT, c);
                if (got_now <= 0) break;
                int n = (int) got_now;
                got += n;
                if (got > MAX_DOWNLOAD) throw new NetError.TOO_LARGE ("The book is larger than People's Archive takes (300 MB).");
                size_t written;
                yield output.write_all_async (buf[0:n], Priority.DEFAULT, c, out written);
                if (total > 0 && progress != null) progress ((double) got / total);
            }
        } finally {
            try { output.close (); input.close (); } catch (Error e) { }
        }
        if (!Book.is_zip (file)) {
            string head;
            FileUtils.get_contents (file, out head);
            if (type.contains ("html") || head.chug ().has_prefix ("<"))
                throw new NetError.NOT_A_BOOK ("The source sent a web page, not a book. It may be busy, or no longer offer this book this way: try its page instead.");
        }
    }

    /// A refusal in plain words.
    private static void check (Soup.Message msg, string url) throws Error {
        uint code = msg.status_code;
        if (code >= 200 && code < 300) return;
        string host = "The source";
        try { var h = Uri.parse (url, UriFlags.NONE).get_host (); if (h != null && h.length > 0) host = h; } catch (Error e) { }
        if (code == 503 || code == 429) throw new NetError.BUSY ("%s is busy, or turning programs away for now (%u). Try again later.", host, code);
        if (code == 404 || code == 410) throw new NetError.NOT_FOUND ("%s doesn't have that (%u).", host, code);
        if (code == 401 || code == 403) throw new NetError.REFUSED ("%s refused the request (%u).", host, code);
        if (code >= 500) throw new NetError.FAILED ("%s had a problem (%u). Try again later.", host, code);
        if (code < 100) throw new NetError.FAILED ("%s couldn't be reached.", host);
        throw new NetError.FAILED ("%s answered %u.", host, code);
    }

    public static string as_text (Bytes b) {
        unowned uint8[] d = b.get_data ();
        var z = new uint8[d.length + 1];
        Memory.copy (z, d, d.length);
        z[d.length] = 0;
        string t = (string) z;
        if (t.has_prefix ("\xEF\xBB\xBF")) t = t.substring (3);
        return t.validate () ? t : t.make_valid ();
    }
}

namespace Web {
    /// An address from a page's link.
    public string abs (string base_url, string href) {
        try {
            var r = Uri.resolve_relative (base_url, href.strip (), UriFlags.PARSE_RELAXED | UriFlags.ENCODED);
            return r.replace ("%7BsearchTerms%7D", "{searchTerms}");
        } catch (Error e) { return href; }
    }

    /// Percent-escaped, every character but A–Z a–z 0–9 - . _ ~ (as .NET's Uri.EscapeDataString).
    public string escape (string s) {
        return Uri.escape_string (s, null, false);
    }

    /// HTML's characters (&amp;, &#8212;, &mdash;…) as text.
    public string decode (string s) {
        try {
            return /&(#[0-9]+|#[xX][0-9A-Fa-f]+|[A-Za-z][A-Za-z0-9]*);/.replace_eval (s, -1, 0, 0, (m, sb) => {
                var e = m.fetch (1);
                unichar c = 0;
                if (e.has_prefix ("#x") || e.has_prefix ("#X")) c = number (e.substring (2), 16);
                else if (e.has_prefix ("#")) c = number (e.substring (1), 10);
                else {
                    Html.EntityDesc* d = Html.EntityDesc.lookup (e);
                    if (d == null) d = Html.EntityDesc.lookup (e.down ());
                    if (d != null) c = (unichar) d->value;
                    else if (e == "apos") c = '\'';
                }
                if (c != 0 && c.validate ()) sb.append_unichar (c); else sb.append (m.fetch (0));
                return false;
            });
        } catch (RegexError e) { return s; }
    }

    private unichar number (string digits, uint radix) {
        uint64 v = 0;
        for (int i = 0; i < digits.length && v < 0x110000; i++) {
            int d = ((unichar) digits[i]).xdigit_value ();
            if (d < 0 || d >= radix) return 0;
            v = v * radix + d;
        }
        return v < 0x110000 ? (unichar) v : 0;
    }

    public string strip_tags (string s) {
        try { return /<[^>]+>/.replace (s, -1, 0, " "); } catch (RegexError e) { return s; }
    }

    public bool contains_ci (string hay, string needle) {
        return hay.casefold ().contains (needle.casefold ());
    }

    /// 75000 → "75,000".
    public string thousands (int n) {
        var s = n.to_string ();
        var sb = new StringBuilder ();
        for (int i = 0; i < s.length; i++) {
            if (i > 0 && (s.length - i) % 3 == 0) sb.append_c (',');
            sb.append_c (s[i]);
        }
        return sb.str;
    }

    public bool parse_int (string? s, out int v) {
        v = 0;
        if (s == null || s.length == 0) return false;
        int64 r;
        if (!int64.try_parse (s, out r) || r < int.MIN || r > int.MAX) return false;
        v = (int) r;
        return true;
    }
}

// ───────── OPDS catalogues (Project Gutenberg's, and any a person adds) ─────────

public class OpdsFeed : Object {
    public GenericArray<Listing> entries = new GenericArray<Listing> ();
    public string? next;
    /// A search address with {searchTerms} in it, when the feed gives one.
    public string? search_template;
    /// An OpenSearch description to read the search address from.
    public string? search_description;
}

namespace Opds {
    /// An OPDS 1 (Atom) feed: its books, the next page, and how to search it.
    public OpdsFeed parse (string xml, string base_url, string source, string licence) {
        var feed = new OpdsFeed ();
        XDoc? doc = null;
        try { doc = new XDoc (xml); } catch (Error e) { return feed; }
        Xml.Node* root = doc.root;
        if (!X.named (root, "feed")) return feed;
        foreach (var link in X.children (root, "link")) {
            var rel = X.attr (link, "rel") ?? ""; var href = X.attr (link, "href"); var type = X.attr (link, "type") ?? "";
            if (href == null) continue;
            if (rel == "next") feed.next = Web.abs (base_url, href);
            else if (rel == "search" && href.contains ("{searchTerms}")) feed.search_template = Web.abs (base_url, href);
            else if (rel == "search" && type.contains ("opensearchdescription")) feed.search_description = Web.abs (base_url, href);
        }
        foreach (var e in X.children (root, "entry")) {
            var l = new Listing ();
            l.source = source; l.licence = licence;
            Xml.Node* t = X.child (e, "title");
            l.title = Book.clean (t != null ? X.text (t) : "");
            var authors = new GenericArray<string> ();
            foreach (var a in X.children (e, "author")) {
                Xml.Node* n = X.child (a, "name");
                var s = n != null ? Book.clean (X.text (n)) : "";
                if (s.length > 0) authors.add (s);
            }
            l.author = Book.join (authors, ", ");
            Xml.Node* sum = X.child (e, "summary");
            if (sum == null) sum = X.child (e, "content");
            l.summary = Book.clean (Web.strip_tags (Web.decode (sum != null ? X.text (sum) : "")));
            Xml.Node* lang = X.child (e, "language");
            l.language = lang != null ? X.text (lang).strip () : "";
            Xml.Node* rights = X.child (e, "rights");
            if (rights != null && X.text (rights).length > 0) l.licence = Book.clean (X.text (rights));
            string? epub = null, text = null, feed_link = null, page = null;
            int best = -1;
            foreach (var link in X.children (e, "link")) {
                var rel = X.attr (link, "rel") ?? ""; var href = X.attr (link, "href"); var type = X.attr (link, "type") ?? "";
                if (href == null) continue;
                var abs = Web.abs (base_url, href);
                if (rel.has_prefix ("http://opds-spec.org/acquisition")) {
                    if (type.has_prefix ("application/epub+zip")) {
                        // a publisher's choice of several: the newest EPUB, with its pictures
                        int score = (abs.contains ("epub3") ? 2 : 0) + (abs.contains ("noimages") ? 0 : abs.contains ("images") ? 1 : 0);
                        if (score > best) { best = score; epub = abs; }
                    } else if (type.has_prefix ("text/plain") && text == null) text = abs;
                } else if (type.contains ("opds-catalog") || (type.has_prefix ("application/atom+xml") && rel != "self")) {
                    if (feed_link == null) feed_link = abs;
                } else if (rel == "alternate" && type.contains ("html") && page == null) page = abs;
            }
            l.download = epub ?? text;
            l.feed = l.download == null ? feed_link : null;
            // a catalogue's own navigation (sort orders, categories) rather than a book: a feed with a query, no author
            if (l.download == null && l.author.length == 0 && feed_link != null && feed_link.contains ("?")) continue;
            if (page != null) l.page = page;
            else if (feed_link != null) l.page = feed_link.has_suffix (".opds") ? feed_link.substring (0, feed_link.length - 5) : feed_link;
            else if (l.download != null) l.page = l.download;
            else { Xml.Node* id = X.child (e, "id"); l.page = id != null ? X.text (id).strip () : ""; }
            if (l.title.length > 0 && (l.download != null || l.feed != null)) feed.entries.add (l);
        }
        return feed;
    }

    /// An OpenSearch description's search address for Atom results.
    public string? search_template_from (string osd, string base_url) {
        try {
            var doc = new XDoc (osd);
            foreach (var u in doc.all ("Url")) {
                var type = X.attr (u, "type") ?? ""; var t = X.attr (u, "template");
                if (t != null && (type.contains ("atom") || type.contains ("opds"))) return Web.abs (base_url, t);
            }
        } catch (Error e) { }
        return null;
    }
}

public class OpdsSource : Source {
    private string name_; private string about_; private string licence_; private string run_by_; private string? user_;
    public string start { get; private set; }
    public string? search_template { get; private set; }
    public bool custom { get; private set; }

    public OpdsSource (string name, string start, string? search_template, string about, string licence, string run_by, string? user = null, bool custom = false) {
        name_ = name; this.start = start; this.search_template = search_template; about_ = about; licence_ = licence; run_by_ = run_by;
        user_ = user; this.custom = custom;
    }

    public override string name { get { return name_; } }
    public override string about { get { return about_; } }
    public override string licence { get { return licence_; } }
    public override string run_by { get { return run_by_; } }
    public override string? user { get { return user_; } }

    public override async Results search (Net net, string query, string? next, Cancellable? c) throws Error {
        string url;
        if (next != null) url = next;
        else if (query.strip ().length == 0) url = start;
        else {
            if (search_template == null) {
                // the catalogue says how to search it on its first page
                var first_text = yield net.text (start, c, user_);
                var first = Opds.parse (first_text, start, name, licence);
                search_template = first.search_template;
                if (search_template == null && first.search_description != null) {
                    var osd = yield net.text (first.search_description, c, user_);
                    search_template = Opds.search_template_from (osd, first.search_description);
                }
                if (search_template == null) {
                    var none = new Results ();
                    none.note = "%s can't be searched, only browsed: clear the search to see what it offers.".printf (name);
                    return none;
                }
            }
            url = search_template.replace ("{searchTerms}", Web.escape (query.strip ()));
        }
        var text = yield net.text (url, c, user_);
        var feed = Opds.parse (text, url, name, licence);
        var r = new Results ();
        r.next = feed.next;
        r.books = feed.entries;
        return r;
    }

    public override async string? download_for (Net net, Listing l, Cancellable? c) throws Error {
        if (l.download != null) return l.download;
        if (l.feed == null) return null;
        // the book's own feed names its files
        var text = yield net.text (l.feed, c, user_);
        var feed = Opds.parse (text, l.feed, name, licence);
        for (int i = 0; i < feed.entries.length; i++) if (feed.entries[i].download != null) return feed.entries[i].download;
        return null;
    }
}

// ───────── Wikisource ─────────

/// Wikisource, the Wikimedia Foundation's library of free texts: searched through its own API, and downloaded as
/// EPUB through Wikimedia's export tool (WS Export), which assembles a work from its pages.
public class WikisourceSource : Source {
    public string language { get; private set; }
    public WikisourceSource (string language = "en") { this.language = language; }

    public override string name { get { return "Wikisource"; } }
    public override string about { get { return "The Wikimedia Foundation's library of free texts, transcribed and proofread by volunteers. Whole works come as EPUB through Wikimedia's own export tool."; } }
    public override string licence { get { return "Public domain or CC BY-SA, as marked on Wikisource"; } }
    public override string run_by { get { return "Wikimedia Foundation (non-profit)"; } }

    public string search_url (string query, int offset) {
        return "https://%s.wikisource.org/w/api.php?action=query&list=search&srsearch=%s&srnamespace=0&srlimit=30&sroffset=%d&format=json&formatversion=2"
            .printf (language, Web.escape (query), offset);
    }

    public string page_url (string title) {
        return "https://%s.wikisource.org/wiki/%s".printf (language, Web.escape (title.replace (" ", "_")).replace ("%2F", "/"));
    }

    /// WS Export's address for a work as EPUB 3.
    public string export_url (string title) {
        return "https://ws-export.wmcloud.org/?format=epub-3&lang=%s&page=%s".printf (language, Web.escape (title.replace (" ", "_")));
    }

    public override async Results search (Net net, string query, string? next, Cancellable? c) throws Error {
        if (query.strip ().length == 0) {
            var r = new Results ();
            r.note = "Search Wikisource by title, author or a phrase from the text.";
            return r;
        }
        int offset;
        if (!Web.parse_int (next, out offset)) offset = 0;
        var json = yield net.text (search_url (query.strip (), offset), c);
        return parse (json, this);
    }

    /// The search API's answer: whole works first (pages of a work, "Work/Chapter", after).
    public static Results parse (string json, WikisourceSource src) {
        var r = new Results ();
        var p = new Json.Parser ();
        try { p.load_from_data (json); } catch (Error e) { return r; }
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return r;
        var o = root.get_object ();
        if (!o.has_member ("query") || o.get_member ("query").get_node_type () != Json.NodeType.OBJECT) return r;
        var q = o.get_object_member ("query");
        if (!q.has_member ("search") || q.get_member ("search").get_node_type () != Json.NodeType.ARRAY) return r;
        var works = new GenericArray<Listing> ();
        var parts = new GenericArray<Listing> ();
        q.get_array_member ("search").foreach_element ((a, i, n) => {
            if (n.get_node_type () != Json.NodeType.OBJECT) return;
            var h = n.get_object ();
            var title = ShelfBook.str (h, "title");
            if (title.length == 0) return;
            var l = new Listing ();
            l.title = title;
            try { l.summary = Book.clean (Web.decode (/<[^>]+>/.replace (ShelfBook.str (h, "snippet"), -1, 0, ""))); } catch (RegexError e) { }
            l.language = src.language; l.page = src.page_url (title); l.download = src.export_url (title);
            l.licence = src.licence; l.source = src.name;
            if (title.contains ("/")) parts.add (l); else works.add (l);
        });
        for (int i = 0; i < works.length; i++) r.books.add (works[i]);
        for (int i = 0; i < parts.length; i++) r.books.add (parts[i]);
        if (o.has_member ("continue") && o.get_member ("continue").get_node_type () == Json.NodeType.OBJECT) {
            var c = o.get_object_member ("continue");
            if (c.has_member ("sroffset")) r.next = ((int) ShelfBook.num (c, "sroffset")).to_string ();
        }
        return r;
    }
}

// ───────── the Marxists Internet Archive ─────────

/// The Marxists Internet Archive's ebook collection: its index page lists every EPUB it has. The index is fetched
/// when asked (and kept for a week), and searched on this computer.
public class MiaSource : Source {
    public const string INDEX_URL = "https://www.marxists.org/ebooks/index.htm";
    private string cache;
    private GenericArray<Listing>? all;

    public MiaSource (string cache_folder) { cache = Path.build_filename (cache_folder, "marxists-ebooks.htm"); }

    public override string name { get { return "Marxists Internet Archive"; } }
    public override string about { get { return "A volunteer archive of Marxist writers and others, run since 1990. Its ebook collection is listed on one page, which People's Archive keeps for a week and searches here."; } }
    public override string licence { get { return "Free to read and share, as the Marxists Internet Archive marks each work"; } }
    public override string run_by { get { return "Marxists Internet Archive (volunteers)"; } }

    public override async Results search (Net net, string query, string? next, Cancellable? c) throws Error {
        if (all == null) {
            string html = "";
            if (fresh (cache)) FileUtils.get_contents (cache, out html);
            else {
                html = yield net.text (INDEX_URL, c);
                DirUtils.create_with_parents (Path.get_dirname (cache), 0755);
                FileUtils.set_contents (cache, html);
            }
            all = parse (html, INDEX_URL, this);
        }
        var q = query.strip ();
        var hits = new GenericArray<Listing> ();
        for (int i = 0; i < all.length; i++)
            if (q.length == 0 || Web.contains_ci (all[i].title, q) || Web.contains_ci (all[i].author, q)) hits.add (all[i]);
        int skip;
        if (!Web.parse_int (next, out skip)) skip = 0;
        var r = new Results ();
        for (int i = skip; i < hits.length && i < skip + 60; i++) r.books.add (hits[i]);
        if (hits.length > skip + 60) r.next = (skip + 60).to_string ();
        if (q.length == 0) r.note = "%d ebooks in the archive's collection. Search by title or writer.".printf (all.length);
        return r;
    }

    /// Every EPUB the index links to: its title and writer from the file's name and folder
    /// (ebooks/WRITER/Title_-_Author.epub).
    public static GenericArray<Listing> parse (string html, string base_url, MiaSource? src) {
        var seen = new GenericSet<string> (str_hash, str_equal);
        var list = new GenericArray<Listing> ();
        try {
            MatchInfo m;
            new Regex ("href\\s*=\\s*[\"']([^\"']+\\.epub)[\"']", RegexCompileFlags.CASELESS).match (html, 0, out m);
            for (; m.matches (); m.next ()) {
                var url = Web.abs (base_url, Web.decode (m.fetch (1)));
                if (seen.contains (url)) continue;
                seen.add (url);
                string path;
                try { path = Uri.parse (url, UriFlags.ENCODED).get_path (); } catch (Error e) { path = url; }
                var segs = new GenericArray<string> ();
                foreach (var s in path.split ("/")) if (s.length > 0) segs.add (s);
                var file = segs.length > 0 ? segs[segs.length - 1] : "";
                var name = Book.clean ((Uri.unescape_string (Book.name_without_extension (file)) ?? file).replace ("_", " "));
                var folder = segs.length >= 2 ? segs[segs.length - 2] : "";
                string title = name, author = "";
                var dash = name.last_index_of (" - ");
                if (dash > 0) { title = name.substring (0, dash).strip (); author = name.substring (dash + 3).strip (); }
                else if (folder.length > 0 && folder != "ebooks") {
                    var words = new GenericArray<string> ();
                    foreach (var w in folder.replace ("_", "-").split ("-"))
                        words.add (w.length > 0 ? w.get_char (0).toupper ().to_string () + w.substring (w.index_of_nth_char (1)) : w);
                    author = Book.join (words, " ");
                }
                var l = new Listing ();
                l.title = title; l.author = author; l.page = url; l.download = url; l.language = "en";
                l.licence = src != null ? src.licence : ""; l.source = src != null ? src.name : "Marxists Internet Archive";
                list.add (l);
            }
        } catch (RegexError e) { }
        list.sort ((a, b) => {
            int r = a.author.ascii_casecmp (b.author);
            return r != 0 ? r : a.title.ascii_casecmp (b.title);
        });
        return list;
    }

    internal static bool fresh (string file) {
        try {
            var info = File.new_for_path (file).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
            var when = info.get_modification_date_time ();
            return when != null && new DateTime.now_utc ().difference (when) < 7 * TimeSpan.DAY;
        } catch (Error e) { return false; }
    }
}

// ───────── Project Gutenberg ─────────

/// Project Gutenberg, as it asks programs to use it: its catalogue file (pg_catalog.csv, public domain, updated
/// weekly) fetched once a week and searched on this computer, and each book from a mirror, never from the website,
/// which is for people (and turns programs away). The mirror is PGLAF's own (gutenberg.pglaf.org, at ibiblio).
public class GutenbergSource : Source {
    public const string DEFAULT_MIRROR = "https://gutenberg.pglaf.org";
    public string mirror { get; private set; }
    private string cache;
    private GenericArray<Listing>? all;

    public GutenbergSource (string cache_folder, string? mirror = null) {
        cache = Path.build_filename (cache_folder, "pg_catalog.csv");
        var m = mirror ?? DEFAULT_MIRROR;
        while (m.has_suffix ("/")) m = m.substring (0, m.length - 1);
        this.mirror = m;
    }

    public override string name { get { return "Project Gutenberg"; } }
    public override string about { get { return "Over 75,000 free ebooks, the oldest digital library, run by volunteers since 1971. Its catalogue is fetched once a week and searched here; books come from Project Gutenberg's own mirror."; } }
    public override string licence { get { return "Public domain in the USA (check your country's law), under Project Gutenberg's terms"; } }
    public override string run_by { get { return "Project Gutenberg Literary Archive Foundation (non-profit)"; } }

    public string catalogue_url { owned get { return mirror + "/cache/epub/feeds/pg_catalog.csv.gz"; } }

    /// The files to try for a book, best first: EPUB 3 with pictures, older EPUBs, plain text.
    public string[] files_for (int id) {
        var dir = "%s/cache/epub/%d/pg%d".printf (mirror, id, id);
        string[] files = { dir + "-images-3.epub", dir + "-images.epub", dir + ".epub", dir + ".txt" };
        return files;
    }

    public override async Results search (Net net, string query, string? next, Cancellable? c) throws Error {
        if (all == null) {
            string csv = "";
            if (MiaSource.fresh (cache)) FileUtils.get_contents (cache, out csv);
            else {
                var gz = Path.build_filename (Environment.get_tmp_dir (), "pg_catalog-%s.csv.gz".printf (Uuid.string_random ()));
                try {
                    yield net.fetch (catalogue_url, gz, c);
                    var conv = new ConverterInputStream (File.new_for_path (gz).read (c), new ZlibDecompressor (ZlibCompressorFormat.GZIP));
                    var mem = new MemoryOutputStream.resizable ();
                    yield mem.splice_async (conv, OutputStreamSpliceFlags.CLOSE_SOURCE | OutputStreamSpliceFlags.CLOSE_TARGET, Priority.DEFAULT, c);
                    csv = Net.as_text (mem.steal_as_bytes ());
                } finally { FileUtils.remove (gz); }
                DirUtils.create_with_parents (Path.get_dirname (cache), 0755);
                FileUtils.set_contents (cache, csv);
            }
            all = parse (csv, this);
        }
        var words = new GenericArray<string> ();
        foreach (var w in query.split (" ")) if (w.length > 0) words.add (w);
        var hits = new GenericArray<Listing> ();
        if (words.length == 0) {
            for (int i = all.length - 1; i >= 0; i--) hits.add (all[i]);     // the newest first, to browse
        } else {
            var titled = new GenericArray<Listing> ();
            var rest = new GenericArray<Listing> ();
            for (int i = 0; i < all.length; i++) {
                var l = all[i];
                bool every = true, in_title = true;
                for (int k = 0; k < words.length; k++) {
                    var w = words[k];
                    if (!Web.contains_ci (l.title, w)) in_title = false;
                    if (!Web.contains_ci (l.title, w) && !Web.contains_ci (l.author, w) && !Web.contains_ci (l.summary, w)) { every = false; break; }
                }
                if (every && in_title) titled.add (l);
                else if (every) rest.add (l);
            }
            for (int i = 0; i < titled.length; i++) hits.add (titled[i]);
            for (int i = 0; i < rest.length; i++) hits.add (rest[i]);
        }
        int skip;
        if (!Web.parse_int (next, out skip)) skip = 0;
        var res = new Results ();
        for (int i = skip; i < hits.length && i < skip + 60; i++) res.books.add (hits[i]);
        if (hits.length > skip + 60) res.next = (skip + 60).to_string ();
        if (words.length == 0) res.note = "%s books in Project Gutenberg's catalogue, the newest first. Search by title, author or subject.".printf (Web.thousands (all.length));
        return res;
    }

    /// The first of a book's files the mirror has.
    public override async string? download_for (Net net, Listing l, Cancellable? c) throws Error {
        int id;
        if (!Web.parse_int (l.download, out id)) return l.download;
        foreach (var url in files_for (id)) {
            var there = yield net.exists (url, c);
            if (there) return url;
        }
        throw new NetError.NO_FILE ("Project Gutenberg's mirror has no EPUB or text of book %d yet; its page may say more.", id);
    }

    /// pg_catalog.csv: Text#, Type, Issued, Title, Language, Authors, Subjects, LoCC, Bookshelves. Texts only.
    public static GenericArray<Listing> parse (string csv, GutenbergSource? src) {
        var rows = Csv.read (csv);
        var list = new GenericArray<Listing> ();
        if (rows.length == 0) return list;
        var head = new GenericArray<string> ();
        foreach (var h in rows[0].data) head.add (h.strip ().down ());
        int c_id = col (head, { "text#", "text", "id" }), c_type = col (head, { "type" }), c_title = col (head, { "title" }),
            c_lang = col (head, { "language" }), c_auth = col (head, { "authors", "author" }), c_subj = col (head, { "subjects" }),
            c_shelf = col (head, { "bookshelves" });
        if (c_id < 0 || c_title < 0) return list;
        for (int i = 1; i < rows.length; i++) {
            var r = rows[i];
            int id;
            if (!Web.parse_int (f (r, c_id), out id)) continue;
            var type = f (r, c_type);
            if (type.length > 0 && type.down () != "text") continue;
            var title = Book.clean (f (r, c_title));
            if (title.length == 0) continue;
            var sum = new GenericArray<string> ();
            if (f (r, c_shelf).strip ().length > 0) sum.add (f (r, c_shelf));
            if (f (r, c_subj).strip ().length > 0) sum.add (f (r, c_subj));
            var l = new Listing ();
            l.title = title; l.author = authors (f (r, c_auth)); l.language = f (r, c_lang).strip ();
            l.summary = Book.clean (Book.join (sum, "; "));
            l.page = "https://www.gutenberg.org/ebooks/%d".printf (id); l.download = id.to_string ();
            l.licence = src != null ? src.licence : ""; l.source = src != null ? src.name : "Project Gutenberg";
            list.add (l);
        }
        return list;
    }

    private static int col (GenericArray<string> head, string[] names) {
        foreach (var n in names)
            for (int i = 0; i < head.length; i++) if (head[i] == n) return i;
        return -1;
    }

    private static string f (GenericArray<string> r, int c) { return c >= 0 && c < r.length ? r[c] : ""; }

    /// "Marx, Karl, 1818-1883; Engels, Friedrich, 1820-1895" → "Karl Marx, Friedrich Engels".
    public static string authors (string field) {
        var list = new GenericArray<string> ();
        foreach (var a in field.split (";")) {
            string s = a;
            try {
                s = /\[[^\]]*\]/.replace (s, -1, 0, "");                                         // [Translator]
                s = /,\s*(active |approximately )?-?\d{1,4}\??(\s*BCE)?-?(\d{1,4}\??)?(\s*BCE)?\s*$/.replace (s, -1, 0, "");
            } catch (RegexError e) { }
            s = trim_commas (s);
            var comma = s.index_of (",");
            string name = s;
            if (comma >= 0) {
                var last = s.substring (0, comma).strip (); var first = s.substring (comma + 1).strip ();
                if (first.length > 0 && !first.contains ("(")) name = first + " " + last;
            }
            if (name.length > 0) list.add (name);
        }
        return Book.join (list, ", ");
    }

    private static string trim_commas (string s) {
        var t = s.strip ();
        while (t.has_prefix (",")) t = t.substring (1);
        while (t.has_suffix (",")) t = t.substring (0, t.length - 1);
        return t.strip ();
    }
}

namespace Csv {
    /// RFC 4180 CSV: quoted fields with commas, doubled quotes and line breaks in them.
    public GenericArray<GenericArray<string>> read (string text) {
        var rows = new GenericArray<GenericArray<string>> ();
        var row = new GenericArray<string> ();
        var f = new StringBuilder ();
        bool q = false;
        // a string's length is counted afresh each time it's asked for: once here, not once a character, or Project
        // Gutenberg's catalogue (21 MB) takes hours
        int n = text.length;
        for (int i = 0; i < n; i++) {
            char c = text[i];
            if (q) {
                if (c == '"' && i + 1 < n && text[i + 1] == '"') { f.append_c ('"'); i++; }
                else if (c == '"') q = false;
                else f.append_c (c);
            } else if (c == '"') q = true;
            else if (c == ',') { row.add (f.str); f.truncate (); }
            else if (c == '\n' || c == '\r') {
                if (c == '\r' && i + 1 < n && text[i + 1] == '\n') i++;
                row.add (f.str); f.truncate ();
                if (row.length > 1 || row[0].length > 0) rows.add (row);
                row = new GenericArray<string> ();
            } else f.append_c (c);
        }
        if (f.len > 0 || row.length > 0) { row.add (f.str); rows.add (row); }
        return rows;
    }
}

/// A catalogue a person added (Sources), kept in ~/.config/peoples-archive/catalogues.json.
public class SavedCatalogue : Object {
    public string name = "";
    public string url = "";
    public string user = "";
    public SavedCatalogue (string name = "", string url = "", string user = "") { this.name = name; this.url = url; this.user = user; }
}

/// The sources People's Archive starts with, and those a person adds.
namespace Sources {
    public string config_folder () { return Path.build_filename (Environment.get_user_config_dir (), "peoples-archive"); }
    public string cache_folder () { return Path.build_filename (Environment.get_user_cache_dir (), "peoples-archive"); }

    public GenericArray<SavedCatalogue> load_catalogues (string? folder = null) {
        var list = new GenericArray<SavedCatalogue> ();
        var f = Path.build_filename (folder ?? config_folder (), "catalogues.json");
        try {
            if (!FileUtils.test (f, FileTest.EXISTS)) return list;
            var p = new Json.Parser ();
            p.load_from_file (f);
            var root = p.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.ARRAY)
                root.get_array ().foreach_element ((a, i, n) => {
                    if (n.get_node_type () != Json.NodeType.OBJECT) return;
                    var o = n.get_object ();
                    list.add (new SavedCatalogue (ShelfBook.str (o, "name"), ShelfBook.str (o, "url"), ShelfBook.str (o, "user")));
                });
        } catch (Error e) { }
        return list;
    }

    public void save_catalogues (GenericArray<SavedCatalogue> list, string? folder = null) throws Error {
        var dir = folder ?? config_folder ();
        DirUtils.create_with_parents (dir, 0755);
        var b = new Json.Builder ();
        b.begin_array ();
        for (int i = 0; i < list.length; i++) {
            b.begin_object ();
            b.set_member_name ("name"); b.add_string_value (list[i].name);
            b.set_member_name ("url"); b.add_string_value (list[i].url);
            b.set_member_name ("user"); b.add_string_value (list[i].user);
            b.end_object ();
        }
        b.end_array ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.set_root (b.get_root ());
        g.to_file (Path.build_filename (dir, "catalogues.json"));
    }

    public OpdsSource from (SavedCatalogue c) {
        string host = c.url;
        try { host = Uri.parse (c.url, UriFlags.NONE).get_host () ?? c.url; } catch (Error e) { }
        return new OpdsSource (c.name, c.url, null, "An OPDS catalogue you added.", "As the catalogue states for each book",
            "Whoever runs " + host, c.user.strip ().length == 0 ? null : c.user, true);
    }

    /// Every source: the four built in, then the catalogues a person added.
    public GenericArray<Source> all (string wikisource_language = "en", string? config = null) {
        var list = new GenericArray<Source> ();
        list.add (gutenberg ());
        list.add (new WikisourceSource (wikisource_language));
        list.add (new MiaSource (cache_folder ()));
        list.add (new ProleWikiSource (cache_folder ()));
        var saved = load_catalogues (config);
        for (int i = 0; i < saved.length; i++) {
            try {
                var u = Uri.parse (saved[i].url, UriFlags.NONE);
                if (u.get_scheme () == null || u.get_host () == null) continue;
            } catch (Error e) { continue; }
            list.add (from (saved[i]));
        }
        return list;
    }

    public GutenbergSource gutenberg (string? cache = null) { return new GutenbergSource (cache ?? cache_folder ()); }
}

}
