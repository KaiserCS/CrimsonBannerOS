// SPDX-License-Identifier: GPL-3.0-or-later
// ProleWiki's library as a source. Its server lets programs read pages but not search (robots.txt), so this reads the
// library's own lists (a page for each writer, country, subject and publisher) and searches them on this computer. Only
// the lists a search needs are read at once, and the rest when a person asks. A text is made into an EPUB here, from its page or
// pages (wikitext.vala), when they download it.
namespace PeoplesArchive {

/// The part of a robots.txt that is for every program.
public class Robots : Object {
    private string[] rules = {};        // "+/path" or "-/path"

    public Robots (string text) {
        bool ours = false, naming = false;
        foreach (var raw in text.split ("\n")) {
            int hash = raw.index_of_char ('#');
            string line = raw;
            if (hash >= 0) line = raw.substring (0, hash);
            int colon = line.index_of_char (':');
            if (colon < 0) continue;
            var field = line.substring (0, colon).strip ().down ();
            var value = line.substring (colon + 1).strip ();
            if (field == "user-agent") {
                if (!naming) ours = false;
                naming = true;
                if (value == "*") ours = true;
                continue;
            }
            naming = false;
            if (!ours || value == "") continue;
            if (field == "allow") rules += "+" + value;
            else if (field == "disallow") rules += "-" + value;
        }
    }

    /// The longest rule that fits decides, and between two as long, the one that allows.
    public bool allows (string path) {
        int best = -1;
        bool yes = true;
        foreach (var r in rules) {
            var rule = r.substring (1);
            if (rule.length < best || !fits (rule, path)) continue;
            yes = r[0] == '+' || rule.length == best && yes;
            best = rule.length;
        }
        return yes;
    }

    private static bool fits (string rule, string path) {
        bool whole = rule.has_suffix ("$");
        var pattern = string.joinv (".*", escaped ((whole ? rule.substring (0, rule.length - 1) : rule).split ("*")));
        return Regex.match_simple ("^" + pattern + (whole ? "$" : ""), path);
    }

    private static string[] escaped (string[] pieces) {
        string[] list = {};
        foreach (var p in pieces) list += Regex.escape_string (p);
        return list;
    }
}

/// One of the library's lists: a writer's works, a country's, a subject's.
public class WikiList : Object {
    public string name = "";
    /// Its address from the wiki's root.
    public string path = "";
    /// The list that led to it, for one inside another ("Capital volume I" in Karl Marx's).
    public string within = "";
    /// When it was read (Unix time); 0: not yet.
    public int64 read_at = 0;
    public GenericArray<Listing> works = new GenericArray<Listing> ();
}

public class ProleWikiSource : Source {
    public const string SITE = "https://en.prolewiki.org";
    private const string INDEX = "/wiki/ProleWiki:Library";
    private const int64 KEEP = 30 * 24 * 3600;      // seconds a list is kept
    private const int MOST_PARTS = 400;
    /// The least time between two pages, in milliseconds.
    public int pause = 500;
    /// The library's lists, those not read yet among them.
    public GenericArray<WikiList> lists = new GenericArray<WikiList> ();
    private int64 index_at = 0;
    private string cache;
    private bool loaded;
    private Robots? robots;
    private int64 last_asked = 0;

    public ProleWikiSource (string cache_folder) { cache = Path.build_filename (cache_folder, "prolewiki-library.json"); }

    public override string name { get { return "ProleWiki"; } }
    public override string about { get { return "The library of ProleWiki, a Marxist-Leninist encyclopedia: books, articles and speeches, sorted by writer, country and subject. ProleWiki doesn't let programs use its search, so People's Archive reads the library's lists, keeps them for a month and searches them here. A text is made into a book on this computer, without its pictures."; } }
    public override string licence { get { return "ProleWiki names no licence, and some texts may be under copyright. Check before you pass one on"; } }
    public override string run_by { get { return "ProleWiki's editors (volunteers)"; } }

    // ───────── asking its server ─────────

    /// A page, one at a time and not too fast, if the wiki lets programs have it.
    private async string page (Net net, string path, Cancellable? c) throws Error {
        if (robots == null) {
            string rules = "";
            try { rules = yield net.text (SITE + "/robots.txt", c); }
            catch (NetError.NOT_FOUND e) { }        // it has none
            robots = new Robots (rules);
        }
        if (!robots.allows (path)) throw new NetError.REFUSED ("ProleWiki asks programs not to read that page. Its page opens in the browser.");
        var wait = pause - (get_monotonic_time () - last_asked) / 1000;
        if (last_asked != 0 && wait > 0) {
            Timeout.add ((uint) wait, () => { page.callback (); return GLib.Source.REMOVE; });
            yield;
        }
        if (c != null) c.set_error_if_cancelled ();
        try { return yield net.text (SITE + path, c); }
        finally { last_asked = get_monotonic_time (); }
    }

    // ───────── the lists ─────────

    /// What a list is called here: "Library works by Karl Marx" → "Karl Marx".
    public static string list_name (string category) {
        string[] beginnings = { "Library works by ", "", "Library works about ", "About ", "Library documents from ", "Documents from ",
            "Library works published by ", "Published by " };
        for (int i = 0; i < beginnings.length; i += 2)
            if (category.has_prefix (beginnings[i])) return beginnings[i + 1] + category.substring (beginnings[i].length);
        return category;
    }

    private static string? category_path (Xml.Node* a) {
        var to = X.attr (a, "href");
        if (to == null || !to.has_prefix ("/wiki/Category:")) return null;
        return WikiText.without_fragment (to);
    }

    private static string category_of (string path) {
        var name = path.substring (15);
        return (Uri.unescape_string (name) ?? name).replace ("_", " ");
    }

    private WikiList? list_at (string path) {
        for (int i = 0; i < lists.length; i++) if (lists[i].path == path) return lists[i];
        return null;
    }

    private static Html.Doc* open (string html) {
        return Html.Doc.read_memory ((char[]) html.data, html.length, "", "utf-8",
            Html.ParserOption.RECOVER | Html.ParserOption.NOERROR | Html.ParserOption.NOWARNING | Html.ParserOption.NONET);
    }

    /// The library's front page: every list it leads to. Those known already keep what was read.
    public void read_index (string html) {
        Html.Doc* doc = open (html);
        if (doc == null) return;
        Xml.Node* root = doc->get_root_element ();
        Xml.Node* content = root != null ? WikiText.find (root, "mw-parser-output") : null;
        if (content != null)
            foreach (var a in X.collect (content, "a")) {
                var path = category_path (a);
                if (path == null || list_at (path) != null) continue;
                lists.add (new WikiList () { name = list_name (category_of (path)), path = path });
            }
        delete doc;
    }

    /// One list's page: a table (title, author, year, kind, what it's about), or a plain category's names.
    public void read_list (WikiList list, string html) {
        list.works = new GenericArray<Listing> ();
        Html.Doc* doc = open (html);
        if (doc == null) return;
        Xml.Node* root = doc->get_root_element ();
        Xml.Node* table = root != null ? WikiText.find (root, "library-cat-table") : null;
        if (table != null) {
            foreach (var row in X.collect (table, "tr")) {
                var cells = X.children (row, "td");
                if (cells.length == 0) continue;
                Xml.Node* a = X.descendant (cells[0], "a");
                if (a == null) continue;
                string[] about = {};
                for (int i = 1; i < cells.length; i++) about += WikiText.words (cells[i]);
                take (list, a, about);
            }
        } else if (root != null) {
            // names only, and a text's own parts among them
            Xml.Node* names = by_id (root, "mw-pages");
            if (names == null) names = WikiText.find (root, "mw-parser-output");
            var links = names != null ? X.collect (names, "a") : new Xml.Node*[0];
            var there = new GenericSet<string> (str_hash, str_equal);
            foreach (var a in links) { var p = WikiText.library_path (a); if (p != null) there.add (p); }
            foreach (var a in links) {
                var p = WikiText.library_path (a);
                if (p == null) continue;
                bool part = false;
                for (int i = p.last_index_of_char ('/'); i > 6 && !part; i = p.substring (0, i).last_index_of_char ('/')) part = there.contains (p.substring (0, i));
                if (!part) take (list, a, {});
            }
        }
        delete doc;
    }

    private static Xml.Node* by_id (Xml.Node* n, string id) {
        for (Xml.Node* k = n->children; k != null; k = k->next) {
            if (k->type != Xml.ElementType.ELEMENT_NODE) continue;
            if (X.attr (k, "id") == id) return k;
            Xml.Node* d = by_id (k, id);
            if (d != null) return d;
        }
        return null;
    }

    private void take (WikiList list, Xml.Node* a, string[] about) {
        var inner = category_path (a);
        if (inner != null) {
            if (list_at (inner) == null) lists.add (new WikiList () { name = list_name (category_of (inner)), path = inner, within = list.name });
            return;
        }
        var path = WikiText.library_path (a);
        if (path == null) return;
        for (int i = 0; i < list.works.length; i++) if (list.works[i].page == SITE + path) return;
        var title = WikiText.words (a);
        if (title.has_prefix ("Library:")) title = title.substring (8);
        string author = "";
        if (about.length > 0) author = about[0];
        // some texts are kept in a folder with their writer's name
        int slash = title.index_of_char ('/');
        if (slash > 0 && (author == "" || author == title.substring (0, slash))) { author = title.substring (0, slash); title = title.substring (slash + 1); }
        if (title == "") return;
        string[] rest = {};
        for (int i = 1; i < about.length; i++) if (about[i] != "") rest += about[i];
        list.works.add (listing (title, author, string.joinv (" · ", rest), path));
    }

    private Listing listing (string title, string author, string summary, string path) {
        var l = new Listing ();
        l.title = title; l.author = author; l.summary = summary; l.page = SITE + path; l.language = "en";
        l.licence = licence; l.source = name;
        return l;
    }

    private static bool fresh (int64 when) {
        var age = get_real_time () / 1000000 - when;
        return when > 0 && age >= 0 && age < KEEP;
    }

    // ───────── searching ─────────

    public override async Results search (Net net, string query, string? next, Cancellable? c) throws Error {
        var q = Book.clean (query);
        var r = new Results ();
        // a text's own address: the lists don't have every text
        foreach (var site in new string[] { SITE, "https://prolewiki.org" })
            if (q.has_prefix (site + "/wiki/Library:")) {
                var path = WikiText.without_fragment (q.substring (site.length));
                int asks = path.index_of_char ('?');
                if (asks > 0) path = path.substring (0, asks);
                var name = path.substring (6);
                r.books.add (listing (WikiText.plain_title (Uri.unescape_string (name) ?? name), "", "", path));
                return r;
            }
        load ();
        if (!fresh (index_at) || lists.length == 0) {
            var front = yield page (net, INDEX, c);
            read_index (front);
            if (lists.length == 0) throw new NetError.FAILED ("ProleWiki's library page has no lists People's Archive can read.");
            index_at = get_real_time () / 1000000;
            save ();
        }
        if (q == "") {
            for (int i = 0; i < lists.length; i++) {
                var l = lists[i];
                if (l.read_at > 0 && l.works.length == 0) continue;
                var count = "";
                if (l.works.length == 1) count = "1 text";
                else if (l.read_at > 0) count = "%d texts".printf (l.works.length);
                var row = listing (l.name, "", count, l.path);
                row.shelf = l.name;
                r.books.add (row);
            }
            r.note = "The library's lists. Open one, or search by title, writer or subject.";
            return r;
        }
        var words = q.split (" ");
        try {
            // first the lists the words name, and those inside them (reading one can bring more)
            for (int i = 0; i < lists.length; i++)
                if (!fresh (lists[i].read_at) && named (lists[i], words)) yield read (net, lists[i], c);
            // then the others: until something is found, or all of them when asked to go on
            for (int i = 0; i < lists.length && (next != null || found (words).length == 0); i++)
                if (!fresh (lists[i].read_at)) yield read (net, lists[i], c);
        } finally { save (); }
        r.books = found (words);
        int left = lists.length - lists_read;
        if (left > 0) {
            r.next = "rest";
            r.note = "Looked in %d of the library's %d lists so far. More looks in the others, which takes a few minutes the first time.".printf (lists_read, lists.length);
        }
        return r;
    }

    private int lists_read {
        get { int n = 0; for (int i = 0; i < lists.length; i++) if (fresh (lists[i].read_at)) n++; return n; }
    }

    private async void read (Net net, WikiList list, Cancellable? c) throws Error {
        reading (lists_read, lists.length);
        try {
            var html = yield page (net, list.path, c);
            read_list (list, html);
        } catch (NetError.NOT_FOUND e) { list.works = new GenericArray<Listing> (); }       // the front page leads to some that aren't there
        list.read_at = get_real_time () / 1000000;
    }

    private static bool every (string[] words, string text) {
        foreach (var w in words) if (!Web.contains_ci (text, w)) return false;
        return true;
    }

    private static bool named (WikiList l, string[] words) { return every (words, l.name + " " + l.within); }

    /// The texts found in the lists read so far: by title, then by writer or list, then by what's said of them.
    private GenericArray<Listing> found (string[] words) {
        var ranks = new GenericArray<Listing>[3];
        for (int k = 0; k < 3; k++) ranks[k] = new GenericArray<Listing> ();
        var seen = new GenericSet<string> (str_hash, str_equal);
        for (int k = 0; k < 3; k++)
            for (int i = 0; i < lists.length; i++) {
                bool whole = k == 1 && named (lists[i], words);
                var works = lists[i].works;
                for (int j = 0; j < works.length; j++) {
                    var l = works[j];
                    if (seen.contains (l.page)) continue;
                    var text = l.title;
                    if (k > 0) text += " " + l.author;
                    if (k > 1) text += " " + l.summary;
                    if (!whole && !every (words, text)) continue;
                    seen.add (l.page);
                    ranks[k].add (l);
                }
            }
        var all = new GenericArray<Listing> ();
        for (int k = 0; k < 3; k++) for (int i = 0; i < ranks[k].length; i++) all.add (ranks[k][i]);
        return all;
    }

    // ───────── what's kept ─────────

    private void load () {
        if (loaded) return;
        loaded = true;
        try {
            if (!FileUtils.test (cache, FileTest.EXISTS)) return;
            var p = new Json.Parser ();
            p.load_from_file (cache);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
            var o = root.get_object ();
            if (!o.has_member ("lists") || o.get_member ("lists").get_node_type () != Json.NodeType.ARRAY) return;
            index_at = (int64) ShelfBook.num (o, "read");
            o.get_array_member ("lists").foreach_element ((a, i, n) => {
                if (n.get_node_type () != Json.NodeType.OBJECT) return;
                var j = n.get_object ();
                var l = new WikiList () { name = ShelfBook.str (j, "name"), path = ShelfBook.str (j, "path"), within = ShelfBook.str (j, "within"),
                    read_at = (int64) ShelfBook.num (j, "read") };
                if (!l.path.has_prefix ("/wiki/")) return;
                if (j.has_member ("works") && j.get_member ("works").get_node_type () == Json.NodeType.ARRAY)
                    j.get_array_member ("works").foreach_element ((b, k, m) => {
                        if (m.get_node_type () != Json.NodeType.OBJECT) return;
                        var w = m.get_object ();
                        var path = ShelfBook.str (w, "path");
                        if (path.has_prefix ("/wiki/")) l.works.add (listing (ShelfBook.str (w, "title"), ShelfBook.str (w, "author"), ShelfBook.str (w, "about"), path));
                    });
                lists.add (l);
            });
        } catch (Error e) { lists = new GenericArray<WikiList> (); index_at = 0; }
    }

    /// Kept for later searches; when it can't be, they read the lists again.
    private void save () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("read"); b.add_int_value (index_at);
        b.set_member_name ("lists");
        b.begin_array ();
        for (int i = 0; i < lists.length; i++) {
            var l = lists[i];
            b.begin_object ();
            b.set_member_name ("name"); b.add_string_value (l.name);
            b.set_member_name ("path"); b.add_string_value (l.path);
            b.set_member_name ("within"); b.add_string_value (l.within);
            b.set_member_name ("read"); b.add_int_value (l.read_at);
            b.set_member_name ("works");
            b.begin_array ();
            for (int k = 0; k < l.works.length; k++) {
                var w = l.works[k];
                b.begin_object ();
                b.set_member_name ("title"); b.add_string_value (w.title);
                b.set_member_name ("author"); b.add_string_value (w.author);
                b.set_member_name ("about"); b.add_string_value (w.summary);
                b.set_member_name ("path"); b.add_string_value (w.page.substring (SITE.length));
                b.end_object ();
            }
            b.end_array ();
            b.end_object ();
        }
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.set_root (b.get_root ());
        try {
            DirUtils.create_with_parents (Path.get_dirname (cache), 0755);
            FileUtils.set_contents (cache, g.to_data (null));
        } catch (Error e) { }
    }

    // ───────── a text as a book ─────────

    /// Reads a text's page, and its parts' when it's spread over several, and writes them as an EPUB.
    public override async void fetch_book (Net net, Listing l, string file, Progress? progress, Cancellable? c) throws Error {
        var text = yield read_text (net, l.page.substring (SITE.length), true, 0, c);
        if (text.name == "") throw new NetError.NOT_A_BOOK ("ProleWiki sent something other than a text. Try its page instead.");
        var chapters = text.chapters;
        string[] missing = {};
        if (text.in_parts) {
            var parts = text.parts;
            if (parts.length > MOST_PARTS) throw new NetError.TOO_LARGE ("It's in %d parts, more than People's Archive takes at once. Read it on its page.", parts.length);
            int all = parts.length;
            var here = new GenericSet<string> (str_hash, str_equal);        // parts that came with the one above them
            for (int i = 0; i < all; i++) {
                var part = parts[i];
                if (here.contains (part.path)) continue;
                if (progress != null) progress ((double) i / all);
                var under = new GenericArray<WikiPart> ();
                for (int k = 0; k < all; k++) if (parts[k].path.has_prefix (part.path + "/")) under.add (parts[k]);
                WikiText t;
                try { t = yield read_text (net, part.path, under.length > 0, chapters.length / 2, c); }
                catch (NetError.NOT_FOUND e) { missing += part.title; continue; }
                if (t.chapters.length == 0) { missing += part.title; continue; }
                if (under.length > 0 && t.holds (under)) for (int k = 0; k < under.length; k++) here.add (under[k].path);
                for (int k = 0; k + 1 < t.chapters.length; k += 2) {
                    // words before its first heading go under the name it has in the contents
                    if (k == 0 && t.chapters[0] == t.title) chapters += part.title; else chapters += t.chapters[k];
                    chapters += t.chapters[k + 1];
                }
            }
            if (missing.length == all) chapters = {};
        }
        if (chapters.length == 0) throw new NetError.NO_FILE ("ProleWiki has no words on that page yet. It may be a list, or pictures: try its page.");
        chapters += "About this text";
        chapters += about_text (text, l, missing);
        Samples.write_epub (file, text.title != "" ? text.title : l.title, text.author != "" ? text.author : l.author, chapters, "en", null, l.page,
            licence);
    }

    /// A page as a text, through one that only points to it.
    private async WikiText read_text (Net net, string path, bool split, int first, Cancellable? c) throws Error {
        var html = yield page (net, path, c);
        var t = new WikiText (html, split, first);
        if (t.redirect == "" || t.redirect == path) return t;
        html = yield page (net, t.redirect, c);
        return new WikiText (html, split, first);
    }

    private string about_text (WikiText t, Listing l, string[] missing) {
        var sb = new StringBuilder ();
        for (int i = 0; i + 1 < t.facts.length; i += 2)
            sb.append (Markup.printf_escaped ("<p><b>%s:</b> %s</p>\n", t.facts[i], t.facts[i + 1]));
        if (t.origin != "") sb.append (Markup.printf_escaped ("<p><b>Taken from:</b> <a href=\"%s\">%s</a></p>\n", t.origin, t.origin));
        sb.append (Markup.printf_escaped ("<p><b>On ProleWiki:</b> <a href=\"%s\">%s</a></p>\n", l.page, l.page));
        sb.append (Markup.printf_escaped ("<p>People's Archive made this book from ProleWiki's page on %s. Pictures are left out. %s.</p>\n",
            new DateTime.now_local ().format ("%-d %B %Y"), licence));
        if (missing.length > 0) {
            sb.append ("<p>These parts are in its contents but have no text on ProleWiki yet:</p>\n<ul>");
            foreach (var m in missing) sb.append (Markup.printf_escaped ("<li>%s</li>", m));
            sb.append ("</ul>\n");
        }
        return sb.str;
    }
}

}
