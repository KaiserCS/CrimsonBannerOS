// SPDX-License-Identifier: GPL-3.0-or-later
// What News keeps on this computer: the feeds a person follows, their articles (read or not, saved or not) and the
// settings, in one file, ~/.local/share/crimson-news/news.json. It's written whole to a new file that then takes
// the old one's place, so a failed write leaves the last good copy. A file that can't be read is put aside, not
// overwritten. Articles a feed no longer lists are let go a month after it last did, unless saved.
namespace News {

/// Days an article is kept after its feed stops listing it (saved ones are kept until unsaved).
public const int KEEP_DAYS = 30;
/// The most articles kept for one feed, besides saved ones.
public const int MAX_PER_FEED = 500;
/// A newly added feed's articles older than this come in as read, so a new feed doesn't bury the rest.
public const int FRESH_DAYS = 7;
/// The most of an article's HTML kept (a feed that carries whole books is cut short).
public const int MAX_CONTENT = 256 * 1024;
public const int FORMAT = 1;

public enum Shown { ALL, UNREAD, SAVED, FEED }

public class Store : Object {
    /// Where it's kept; null: nowhere (the samples), nothing written.
    public string? file;
    public GenericArray<Feed> feeds = new GenericArray<Feed> ();
    /// Check the feeds when News opens and every hour while it's open.
    public bool check_automatically = true;
    /// When every feed was last checked.
    public int64 checked;
    /// The reading size, in points.
    public double text_size = 12;
    public string paper = "system";
    public int measure = 760;
    public int leading = 45;

    // Lead with the newest unread story. Give two more sources a place
    // above the fold, then resume chronological order without repeats.
    public GenericArray<Article> edition () {
        var all = list (Shown.ALL);
        var stories = new GenericArray<Article> ();
        if (all.length == 0) return stories;
        var lead = all[0];
        foreach (var a in all) if (!a.read) { lead = a; break; }
        stories.add (lead);
        foreach (var a in all) {
            if (a.feed == lead.feed || (stories.length == 2 && a.feed == stories[1].feed)) continue;
            stories.add (a);
            if (stories.length == 3) break;
        }
        foreach (var a in all) {
            if (!stories.find (a)) stories.add (a);
            if (stories.length == 10) break;
        }
        return stories;
    }

    /// Set when the file couldn't be read: what happened, for the window to say.
    public string? problem;

    public Store (string? file) { this.file = file; }

    public static string default_file () {
        return Path.build_filename (Environment.get_user_data_dir (), "crimson-news", "news.json");
    }

    public Feed? find (string url) {
        foreach (var f in feeds) if (f.url == url) return f;
        return null;
    }

    // ── what's shown ──

    /// The articles to list, newest first: all of them, the unread, the saved, or one feed's; with a query, only
    /// those it's in (title, summary, author or feed, case and accents aside).
    public GenericArray<Article> list (Shown shown, Feed? only = null, string query = "") {
        var out_ = new GenericArray<Article> ();
        var q = fold (query.strip ());
        foreach (var f in feeds) {
            if (shown == Shown.FEED && f != only) continue;
            foreach (var a in f.articles) {
                if (shown == Shown.UNREAD && a.read) continue;
                if (shown == Shown.SAVED && !a.saved) continue;
                if (q.length > 0 && !(fold (a.title).contains (q) || fold (a.summary).contains (q) || fold (a.author).contains (q) || fold (f.name).contains (q))) continue;
                out_.add (a);
            }
        }
        out_.sort ((a, b) => a.when > b.when ? -1 : a.when < b.when ? 1 : 0);
        return out_;
    }

    public int unread () { int n = 0; foreach (var f in feeds) n += f.unread (); return n; }

    public int saved () {
        int n = 0;
        foreach (var f in feeds) foreach (var a in f.articles) if (a.saved) n++;
        return n;
    }

    public int count () { int n = 0; foreach (var f in feeds) n += f.articles.length; return n; }

    /// Lower case, without accents: "Café" finds "cafe".
    public static string fold (string s) {
        var n = s.normalize (-1, NormalizeMode.ALL);
        if (n == null) return s.casefold ();
        var b = new StringBuilder ();
        int i = 0;
        unichar c;
        while (n.get_next_char (ref i, out c)) {
            var t = c.type ();
            if (t == UnicodeType.NON_SPACING_MARK || t == UnicodeType.COMBINING_MARK || t == UnicodeType.ENCLOSING_MARK) continue;
            b.append_unichar (c);
        }
        return b.str.casefold ();
    }

    public void mark_all_read (Shown shown, Feed? only = null) {
        foreach (var a in list (shown, only)) a.read = true;
    }

    // ── taking in what a feed says ──

    /// A feed new to the list, from its first reading. Articles older than a week come in as read.
    public Feed add (Feed fresh, int64 now) {
        var have = find (fresh.url);
        if (have != null) { merge (have, fresh, now); return have; }
        var f = new Feed ();
        f.url = fresh.url;
        f.etag = fresh.etag;
        f.modified = fresh.modified;
        merge (f, fresh, now, true);
        feeds.add (f);
        return f;
    }

    public void remove (Feed f) { feeds.remove (f); }

    /// Takes a fresh reading of a feed into what's kept: known articles keep their state (read, saved) and take
    /// the feed's corrections; new ones come in unread. Returns how many came in unread.
    public int merge (Feed kept, Feed fresh, int64 now, bool first = false) {
        if (fresh.title.length > 0) kept.title = fresh.title;
        if (fresh.site.length > 0) kept.site = fresh.site;
        kept.description = fresh.description;
        kept.checked = now;
        kept.problem = "";
        int added = 0;
        foreach (var a in fresh.articles) {
            if (a.content.length > MAX_CONTENT) a.content = a.content.substring (0, a.content.index_of_nth_char (MAX_CONTENT / 4)) + "…";
            var old = kept.find (a.id);
            if (old != null) {
                old.title = a.title;
                old.link = a.link;
                old.author = a.author;
                old.content = a.content;
                old.summary = a.summary;
                if (a.published > 0) old.published = a.published;
                old.seen = now;
                continue;
            }
            a.found = now;
            a.seen = now;
            a.read = first && a.published > 0 && a.published < now - FRESH_DAYS * 86400;
            a.feed = kept;
            kept.articles.add (a);
            if (!a.read) added++;
        }
        prune (kept, now);
        return added;
    }

    /// Lets go of articles the feed stopped listing a month ago, and of the oldest past the most kept; never of
    /// saved ones.
    public void prune (Feed f, int64 now) {
        f.sort ();
        int kept = 0;
        for (int i = 0; i < f.articles.length; ) {
            var a = f.articles[i];
            bool gone = a.seen < now - KEEP_DAYS * 86400;
            if (!a.saved && (gone || kept >= MAX_PER_FEED)) { f.articles.remove_index (i); continue; }
            if (!a.saved) kept++;
            i++;
        }
    }

    // ── the file ──

    public void load () {
        if (file == null) return;
        string text;
        try { FileUtils.get_contents (file, out text); }
        catch (FileError e) {
            if (!(e is FileError.NOENT)) problem = "Your feeds couldn't be read (%s).".printf (e.message);
            return;
        }
        Json.Object? root = null;
        try {
            var p = new Json.Parser ();
            p.load_from_data (text);
            if (p.get_root () != null && p.get_root ().get_node_type () == Json.NodeType.OBJECT) root = p.get_root ().get_object ();
        } catch (Error e) { }
        if (root == null || num (root, "version") > FORMAT) {
            // put aside, never written over: a newer News's file, or a damaged one, may still be wanted
            var aside = "%s.%s".printf (file, new DateTime.now_local ().format ("unreadable-%Y%m%d-%H%M%S"));
            FileUtils.rename (file, aside);
            problem = root == null
                ? "Your feeds file couldn't be read, so News started with none. The file is kept as %s.".printf (aside)
                : "Your feeds file is from a newer News, so this one started with none. The file is kept as %s.".printf (aside);
            return;
        }
        check_automatically = !root.has_member ("check_automatically") || root.get_boolean_member ("check_automatically");
        checked = num (root, "checked");
        var size = root.has_member ("text_size") ? root.get_double_member ("text_size") : 12;
        if (size >= 9 && size <= 24) text_size = size;
        var colour = str (root, "paper");
        if (colour == "paper" || colour == "sepia" || colour == "dark") paper = colour;
        var width = num (root, "measure");
        if (width == 580 || width == 760 || width == 940) measure = (int) width;
        var spacing = num (root, "leading");
        if (spacing == 25 || spacing == 45 || spacing == 65) leading = (int) spacing;
        feeds = new GenericArray<Feed> ();
        foreach (var fo in array (root, "feeds")) {
            var f = new Feed ();
            f.url = str (fo, "url");
            if (f.url.length == 0 || find (f.url) != null) continue;
            f.title = str (fo, "title");
            f.site = str (fo, "site");
            f.description = str (fo, "description");
            f.etag = str (fo, "etag");
            f.modified = str (fo, "modified");
            f.checked = num (fo, "checked");
            f.problem = str (fo, "problem");
            foreach (var ao in array (fo, "articles")) {
                var a = new Article ();
                a.id = str (ao, "id");
                if (a.id.length == 0 || f.find (a.id) != null) continue;
                a.title = str (ao, "title");
                a.link = str (ao, "link");
                a.author = str (ao, "author");
                a.content = str (ao, "content");
                a.summary = str (ao, "summary");
                a.published = num (ao, "published");
                a.found = num (ao, "found");
                a.seen = num (ao, "seen");
                a.read = ao.has_member ("read") && ao.get_boolean_member ("read");
                a.saved = ao.has_member ("saved") && ao.get_boolean_member ("saved");
                a.feed = f;
                f.articles.add (a);
            }
            f.sort ();
            feeds.add (f);
        }
    }

    /// Writes the file whole, then puts it in the old one's place.
    public void save () throws Error {
        if (file == null) return;
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("version"); b.add_int_value (FORMAT);
        b.set_member_name ("check_automatically"); b.add_boolean_value (check_automatically);
        b.set_member_name ("checked"); b.add_int_value (checked);
        b.set_member_name ("paper"); b.add_string_value (paper);
        b.set_member_name ("measure"); b.add_int_value (measure);
        b.set_member_name ("leading"); b.add_int_value (leading);
        b.set_member_name ("text_size"); b.add_double_value (text_size);
        b.set_member_name ("feeds");
        b.begin_array ();
        foreach (var f in feeds) {
            b.begin_object ();
            b.set_member_name ("url"); b.add_string_value (f.url);
            b.set_member_name ("title"); b.add_string_value (f.title);
            b.set_member_name ("site"); b.add_string_value (f.site);
            b.set_member_name ("description"); b.add_string_value (f.description);
            if (f.etag.length > 0) { b.set_member_name ("etag"); b.add_string_value (f.etag); }
            if (f.modified.length > 0) { b.set_member_name ("modified"); b.add_string_value (f.modified); }
            b.set_member_name ("checked"); b.add_int_value (f.checked);
            if (f.problem.length > 0) { b.set_member_name ("problem"); b.add_string_value (f.problem); }
            b.set_member_name ("articles");
            b.begin_array ();
            foreach (var a in f.articles) {
                b.begin_object ();
                b.set_member_name ("id"); b.add_string_value (a.id);
                b.set_member_name ("title"); b.add_string_value (a.title);
                b.set_member_name ("link"); b.add_string_value (a.link);
                if (a.author.length > 0) { b.set_member_name ("author"); b.add_string_value (a.author); }
                b.set_member_name ("content"); b.add_string_value (a.content);
                b.set_member_name ("summary"); b.add_string_value (a.summary);
                b.set_member_name ("published"); b.add_int_value (a.published);
                b.set_member_name ("found"); b.add_int_value (a.found);
                b.set_member_name ("seen"); b.add_int_value (a.seen);
                if (a.read) { b.set_member_name ("read"); b.add_boolean_value (true); }
                if (a.saved) { b.set_member_name ("saved"); b.add_boolean_value (true); }
                b.end_object ();
            }
            b.end_array ();
            b.end_object ();
        }
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.set_root (b.get_root ());
        var text = g.to_data (null);
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        FileUtils.set_contents_full (file, text, text.length, FileSetContentsFlags.CONSISTENT | FileSetContentsFlags.DURABLE, 0600);
    }

    static string str (Json.Object o, string name) {
        if (!o.has_member (name) || o.get_member (name).get_value_type () != typeof (string)) return "";
        return o.get_string_member (name);
    }

    static int64 num (Json.Object o, string name) {
        if (!o.has_member (name)) return 0;
        var n = o.get_member (name);
        if (n.get_node_type () != Json.NodeType.VALUE) return 0;
        var t = n.get_value_type ();
        if (t == typeof (int64)) return n.get_int ();
        if (t == typeof (double)) return (int64) n.get_double ();
        return 0;
    }

    static GenericArray<Json.Object> array (Json.Object o, string name) {
        var list = new GenericArray<Json.Object> ();
        if (!o.has_member (name) || o.get_member (name).get_node_type () != Json.NodeType.ARRAY) return list;
        foreach (var n in o.get_array_member (name).get_elements ())
            if (n.get_node_type () == Json.NodeType.OBJECT) list.add (n.get_object ());
        return list;
    }
}

}
