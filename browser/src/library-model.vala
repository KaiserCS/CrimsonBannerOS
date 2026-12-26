// SPDX-License-Identifier: GPL-3.0-or-later
// The Library: the pages a person keeps. Each is two files in one folder, named by the day and the title: the page (.html), which any
// browser opens with nothing else, and what's known about it (.json). A page's videos are in a folder beside it. No window and no WebKit in here (library.vala has those).
namespace Online {

/// One page as it was when it was kept.
public class Kept : Object {
    public string id;
    public string url;
    public string title;
    public string about;
    public int64 at;                // seconds since 1970
    public int64 size;
    public string stem;             // both files' path, without what follows the last dot
    /// Its videos' files, from the Library's folder.
    public string[] films = {};
    /// The title, the address and the page's words, as `LibraryShelf.fold` has them.
    internal string name;
    internal string where;
    internal string words;
    public string path { owned get { return stem + ".html"; } }
    public string file_uri { owned get { return File.new_for_path (path).get_uri (); } }
    /// "23 December 2026"
    public string day { owned get { return new DateTime.from_unix_local (at).format ("%e %B %Y").strip (); } }
}

/// One that has what was looked for, and the line it's in.
public class Found : Object {
    public Kept kept;
    public string line = "";
    internal int worth;
}

public class LibraryShelf : Object {
    public string dir { get; construct; }
    /// The videos have a folder of their own, as the processes that show pages can see into it (Library.open).
    public const string VIDEOS = "videos/";
    public string videos { owned get { return Path.build_filename (dir, VIDEOS); } }
    private GenericArray<Kept> all = new GenericArray<Kept> ();
    private string stamp = "none";

    public LibraryShelf (string dir) { Object (dir: dir); }

    /// Newest first.
    public GenericArray<Kept> pages () { refresh (); return all; }

    public Kept? find (string id) {
        refresh ();
        foreach (var k in all) if (k.id == id) return k;
        return null;
    }

    /// The page of this address kept last.
    public Kept? of (string? url) {
        if (url == null || url == "") return null;
        refresh ();
        var bare = plain (url);
        foreach (var k in all) if (plain (k.url) == bare) return k;
        return null;
    }

    /// The one whose file this is.
    public Kept? opened (string? uri) {
        if (uri == null || !uri.has_prefix ("file:")) return null;
        refresh ();
        var bare = plain (uri);
        foreach (var k in all) if (k.file_uri == bare) return k;
        return null;
    }

    private static string plain (string url) { return url.split ("#")[0]; }

    /// Small letters without their accents, so that "eglise" finds "Église".
    public static string fold (string text) {
        var out = new StringBuilder.sized (text.length);
        var apart = text.make_valid ().normalize (-1, NormalizeMode.ALL);
        unichar c;
        for (int i = 0; apart.get_next_char (ref i, out c);) if (c.type () != UnicodeType.NON_SPACING_MARK) out.append_unichar (c);
        return out.str.casefold ();
    }

    /// The pages with every one of these words, those with them in the title first and then the newest. `lines` finds where, for the
    /// first `most`.
    public GenericArray<Found> search (string text, int most, bool lines) {
        refresh ();
        var found = new GenericArray<Found> ();
        string[] terms = {};
        foreach (var t in fold (text).split_set (" \t\n")) if (t != "") terms += t;
        if (terms.length == 0) return found;
        foreach (var k in all) {
            int titles = 0;
            bool every = true;
            foreach (var t in terms) {
                if (k.name.contains (t)) titles++;
                else if (!k.where.contains (t) && !k.words.contains (t)) { every = false; break; }
            }
            if (every) found.add (new Found () { kept = k, worth = titles == terms.length ? 1 : 0 });
        }
        found.sort_with_data ((a, b) => a.worth != b.worth ? b.worth - a.worth : a.kept.at > b.kept.at ? -1 : a.kept.at < b.kept.at ? 1 : 0);
        if (found.length > most) found.remove_range (most, found.length - most);
        if (lines) foreach (var f in found) f.line = line_with (f.kept, terms);
        return found;
    }

    /// The first line of the page with the most of these words in it, cut to what a row has room for.
    private string line_with (Kept k, string[] terms) {
        var o = read (k.stem + ".json");
        if (o == null) return "";
        string best = "";
        int most = 0;
        foreach (var line in text (o, "Words").split ("\n")) {
            var f = fold (line);
            int n = 0;
            foreach (var t in terms) if (f.contains (t)) n++;
            if (n > most) { most = n; best = line; if (n == terms.length) break; }
        }
        if (best.char_count () <= 100) return best;
        // begin a little before the first of them (folding can move it by a letter or two)
        int at = best.char_count ();
        var f = fold (best);
        foreach (var t in terms) { int i = f.index_of (t); if (i >= 0) at = int.min (at, f.substring (0, i).char_count ()); }
        int from = at > 30 ? int.min (at - 24, best.char_count () - 60) : 0;
        var cut = best.substring (best.index_of_nth_char (from));
        if (cut.char_count () > 100) cut = cut.substring (0, cut.index_of_nth_char (99)) + "…";
        return (from > 0 ? "…" : "") + cut;
    }

    /// Its picture and icon as `Look` wants them, "" for none.
    public void pictures (Kept k, out string picture, out string icon) {
        var o = read (k.stem + ".json");
        picture = o != null ? text (o, "Picture") : "";
        icon = o != null ? text (o, "Icon") : "";
    }

    /// Puts a page on the shelf.
    public Kept add (string url, string title, string about, string html, string words, string picture, string icon) throws Error {
        refresh ();
        DirUtils.create_with_parents (dir, 0700);
        var now = new DateTime.now_utc ();
        var k = new Kept ();
        k.id = Uuid.string_random ().replace ("-", "").substring (0, 12);
        k.at = now.to_unix ();
        k.stem = Path.build_filename (dir, "%s %s %s".printf (now.to_local ().format ("%Y-%m-%d"), file_name (title != "" ? title : url), k.id));
        var o = new Json.Object ();
        o.set_int_member ("Format", 1);
        o.set_string_member ("Id", k.id);
        o.set_string_member ("Address", url);
        o.set_string_member ("Title", title);
        o.set_string_member ("About", about);
        o.set_int_member ("Kept", k.at);
        o.set_int_member ("Size", html.length);
        o.set_string_member ("Picture", picture);
        o.set_string_member ("Icon", icon);
        o.set_string_member ("Words", words);
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (o);
        // the page first: one without the other is only a file nobody lists
        FileUtils.set_contents_full (k.path, html, -1, FileSetContentsFlags.CONSISTENT, 0600);
        try { FileUtils.set_contents_full (k.stem + ".json", Json.to_string (n, false), -1, FileSetContentsFlags.CONSISTENT, 0600); }
        catch (Error e) { FileUtils.unlink (k.path); throw e; }
        fill (k, o);
        all.insert (0, k);
        stamp = now_stamp ();
        return k;
    }

    /// Puts a video beside its page: `file` is moved here, and the `place`th video of the page plays it. `kind` ends its name.
    public void film (Kept k, int place, string file, string kind) throws Error {
        if (find (k.id) == null) throw new IOError.NOT_FOUND ("Its page isn't in the Library any more.");
        var o = read (k.stem + ".json");
        string html;
        FileUtils.get_contents (k.path, out html);
        // (a quote inside an attribute is written &quot;, so only a mark of ours looks like this in a tag)
        var mark = " data-kept-film=\"%d\"".printf (place);
        if (o == null || !html.contains (mark)) throw new IOError.NOT_FOUND ("Its page has no place for it.");
        fill (k, o);                    // (it may have got others since)
        var name = VIDEOS + "%s%s.%s".printf (Path.get_basename (k.stem), place > 0 ? " %d".printf (place + 1) : "", kind);
        var to = Path.build_filename (dir, name);
        html = html.replace (mark, " controls=\"\" preload=\"metadata\" src=\"%s\"".printf (Uri.escape_string (name, "/"))).replace (" data-kept-over=\"%d\"".printf (place), " data-kept-off=\"\"");
        DirUtils.create_with_parents (videos, 0700);
        Posix.chmod (file, 0600);
        if (FileUtils.rename (file, to) != 0) throw new IOError.FAILED ("%s", strerror (errno));
        try {
            FileUtils.set_contents_full (k.path, html, -1, FileSetContentsFlags.CONSISTENT, 0600);
            var films = new Json.Array ();
            foreach (var f in k.films) films.add_string_element (f);
            films.add_string_element (name);
            int64 size = html.length;
            films.foreach_element ((a, i, n) => { Posix.Stat s; if (Posix.stat (Path.build_filename (dir, n.get_string ()), out s) == 0) size += (int64) s.st_size; });
            o.set_array_member ("Films", films);
            o.set_int_member ("Size", size);
            var n = new Json.Node (Json.NodeType.OBJECT);
            n.set_object (o);
            FileUtils.set_contents_full (k.stem + ".json", Json.to_string (n, false), -1, FileSetContentsFlags.CONSISTENT, 0600);
        } catch (Error e) { FileUtils.unlink (to); throw e; }
        fill (k, o);
        stamp = "none";
    }

    /// Takes one off the shelf and deletes it.
    public void remove (Kept k) {
        foreach (var f in k.films) FileUtils.unlink (Path.build_filename (dir, f));
        FileUtils.unlink (k.stem + ".json");
        FileUtils.unlink (k.path);
        all.remove (k);
        stamp = now_stamp ();
    }

    /// A title as part of a file's name: short, and with nothing in it that some other system can't have there.
    public static string file_name (string title) {
        var out = new StringBuilder ();
        unichar c;
        var valid = title.make_valid ();
        for (int i = 0; valid.get_next_char (ref i, out c) && out.len < 100;) {
            if (c.iscntrl () || c.isspace () || c < 128 && "/\\:*?\"<>|".index_of_char (c) >= 0) c = ' ';
            if (c == ' ' && (out.len == 0 || out.str.has_suffix (" ")) || c == '.' && out.len == 0) continue;
            out.append_unichar (c);
        }
        var name = out.str.strip ();
        return name != "" ? name : "Page";
    }

    // ── the folder ──

    private string now_stamp () {
        var s = Posix.Stat ();
        if (Posix.stat (dir, out s) != 0) return "none";
        // files' times move on only every few milliseconds, so two changes can bear the same one: a folder changed just now is
        // read again the next time too
        int64 age = GLib.get_real_time () - ((int64) s.st_mtim.tv_sec * 1000000 + s.st_mtim.tv_nsec / 1000);
        if (age >= 0 && age < 100000) return "none";
        return "%lld.%ld".printf (s.st_mtim.tv_sec, s.st_mtim.tv_nsec);
    }

    /// Reads the folder again if something was put in it or taken out: a backup brought back, or another window's.
    private void refresh () {
        var now = now_stamp ();
        if (now == stamp && now != "none") return;
        stamp = now;
        all = new GenericArray<Kept> ();
        try {
            var d = Dir.open (dir);
            unowned string? n;
            while ((n = d.read_name ()) != null) {
                if (!n.has_suffix (".json")) continue;
                var stem = Path.build_filename (dir, n.substring (0, n.length - 5));
                var o = read (stem + ".json");
                if (o == null || text (o, "Id") == "" || text (o, "Address") == "" || !FileUtils.test (stem + ".html", FileTest.IS_REGULAR)) continue;
                var k = new Kept ();
                k.stem = stem;
                fill (k, o);
                all.add (k);
            }
        } catch (Error e) { }           // nothing's been kept yet
        all.sort ((a, b) => a.at > b.at ? -1 : a.at < b.at ? 1 : strcmp (b.stem, a.stem));
    }

    private static void fill (Kept k, Json.Object o) {
        k.id = text (o, "Id");
        k.url = text (o, "Address");
        k.title = text (o, "Title");
        k.about = text (o, "About");
        k.at = number (o, "Kept");
        k.size = number (o, "Size");
        string[] films = {};
        var list = o.get_member ("Films");
        // only what's named after its page is ever deleted with it. (The first ones kept have theirs right beside them)
        if (list != null && list.get_node_type () == Json.NodeType.ARRAY) list.get_array ().foreach_element ((a, i, n) => {
            var f = n.get_value_type () == typeof (string) ? n.get_string () : "";
            int from = f.has_prefix (VIDEOS) ? VIDEOS.length : 0;
            if (f.offset (from).has_prefix (Path.get_basename (k.stem)) && !f.offset (from).contains ("/")) films += f;
        });
        k.films = films;
        k.name = fold (k.title);
        k.where = fold (k.url);
        k.words = fold (text (o, "Words"));
    }

    private static Json.Object? read (string file) {
        try {
            var p = new Json.Parser ();
            p.load_from_file (file);
            var o = p.get_root ();
            return o != null && o.get_node_type () == Json.NodeType.OBJECT ? o.dup_object () : null;
        } catch (Error e) { return null; }
    }

    private static string text (Json.Object o, string name) {
        var n = o.get_member (name);
        return n != null && n.get_value_type () == typeof (string) ? n.get_string () : "";
    }

    private static int64 number (Json.Object o, string name) {
        var n = o.get_member (name);
        return n != null && n.get_value_type () == typeof (int64) ? n.get_int () : 0;
    }
}

}
