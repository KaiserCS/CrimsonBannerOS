// SPDX-License-Identifier: GPL-3.0-or-later
// A site being made: its pages, the parts on them, undo, and the folder it's kept in. No GTK here, so it's tested anywhere.
//
// The folder is the site itself, ready to be signed (browser/SITES.md): index.html and the other pages, style.css, pictures/, media/ and files/.
// What they're made from is beside them in .crimson-site.json. Hidden files never go into a signed site, so neither does that.
namespace SiteBuilder {

public errordomain Trouble { UNREADABLE, NEWER, NOT_ALLOWED }

/// What somebody wrote in one part, or in one entry of it.
public class Values : Object {
    private HashTable<string, string> all = new HashTable<string, string> (str_hash, str_equal);
    public new string get (string key) { return all[key] ?? ""; }
    public new void set (string key, string value) { if (value == "") all.remove (key); else all[key] = value; }
    /// Nothing was written that a reader would see.
    public bool blank { get {
        foreach (var k in all.get_keys ()) if (k != "open" && k != "plain" && k != "size" && all[k].strip () != "") return false;
        return true;
    } }
}

public class Part : Object {
    public Kind kind;
    /// "" across the page, or "left" or "right" of two columns.
    public string place = "";
    public Values values = new Values ();
    public GenericArray<Values> entries = new GenericArray<Values> ();
    public Part (Kind kind) { this.kind = kind; }

    /// One as it's added: with its usual heading, and an entry to fill in.
    public static Part fresh (string id) {
        var p = new Part (Kind.find (id));
        p.values["title"] = p.kind.heading;
        if (p.kind.entry != "") p.entries.add (new Values ());
        return p;
    }
    /// The values asked for: the part's own (-1) or an entry's.
    public Values? at (int entry) { return entry < 0 ? values : entry < entries.length ? entries[entry] : null; }
    /// What it's called in the list of parts.
    public string name { owned get { return values["title"].strip () != "" ? values["title"].strip () : kind.name; } }
    /// There's nothing in it to show. A heading over nothing counts as nothing, except over words.
    public bool blank { get {
        if (kind.entry == "") return kind.id == "picture" ? values["picture"] == "" : kind.id == "sound" || kind.id == "video" ? values["file"] == "" : values.blank;
        for (int i = 0; i < entries.length; i++) if (!entries[i].blank) return false;
        return true;
    } }
}

public class Page : Object {
    /// index.html is the front page. A page keeps its file's name, so links to it stay right when its title changes.
    public string file;
    public string title;
    public bool in_menu = true;
    public GenericArray<Part> parts = new GenericArray<Part> ();
    public Page (string file, string title) { this.file = file; this.title = title; }
    public bool front { get { return file == "index.html"; } }
}

public class Site : Object {
    public const string SOURCE = ".crimson-site.json";
    public const string UNUSED = ".unused";
    /// Colours that white words show on, and that show as links on the light page: name, colour.
    public const string[,] COLOURS = { { "Crimson", "#c8102e" }, { "Rust", "#a03a00" }, { "Green", "#0b6a0b" }, { "Teal", "#00646b" },
        { "Blue", "#005a9e" }, { "Navy", "#1f3a6e" }, { "Purple", "#6b3fa0" }, { "Graphite", "#45454d" } };

    public string name = "";
    public string about = "";
    public string cloth = "#c8102e";
    public string accent = "#c8102e";
    public bool star = true;
    public GenericArray<Page> pages = new GenericArray<Page> ();
    /// Every picture, recording and document added so far, in use or not. Only these are ever put aside.
    public GenericArray<string> media = new GenericArray<string> ();
    /// Every page written so far. Only these are ever deleted.
    public GenericArray<string> written = new GenericArray<string> ();

    public Site (string name) {
        this.name = name;
        pages.add (new Page ("index.html", "Front page"));
    }

    public Page? page (string file) {
        for (int i = 0; i < pages.length; i++) if (pages[i].file == file) return pages[i];
        return null;
    }

    // ── its file ──

    public string to_text () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("format").add_string_value ("crimson-site-draft");
        b.set_member_name ("version").add_int_value (1);
        b.set_member_name ("name").add_string_value (name);
        b.set_member_name ("about").add_string_value (about);
        b.set_member_name ("cloth").add_string_value (cloth);
        b.set_member_name ("accent").add_string_value (accent);
        b.set_member_name ("star").add_boolean_value (star);
        b.set_member_name ("pages").begin_array ();
        for (int i = 0; i < pages.length; i++) {
            var p = pages[i];
            b.begin_object ();
            b.set_member_name ("file").add_string_value (p.file);
            b.set_member_name ("title").add_string_value (p.title);
            b.set_member_name ("menu").add_boolean_value (p.in_menu);
            b.set_member_name ("parts").begin_array ();
            for (int j = 0; j < p.parts.length; j++) {
                var t = p.parts[j];
                b.begin_object ();
                b.set_member_name ("kind").add_string_value (t.kind.id);
                if (t.place != "") b.set_member_name ("place").add_string_value (t.place);
                put (b, t.kind.fields, t.values);
                if (t.kind.entry != "") {
                    b.set_member_name ("entries").begin_array ();
                    for (int k = 0; k < t.entries.length; k++) { b.begin_object (); put (b, t.kind.entry_fields, t.entries[k]); b.end_object (); }
                    b.end_array ();
                }
                b.end_object ();
            }
            b.end_array ();
            b.end_object ();
        }
        b.end_array ();
        names (b, "media", media);
        names (b, "written", written);
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.root = b.get_root ();
        return g.to_data (null);
    }
    private static void put (Json.Builder b, Field[] fields, Values v) {
        foreach (var f in fields) if (v[f.key] != "") b.set_member_name (f.key).add_string_value (v[f.key]);
    }
    private static void names (Json.Builder b, string name, GenericArray<string> list) {
        b.set_member_name (name).begin_array ();
        for (int i = 0; i < list.length; i++) b.add_string_value (list[i]);
        b.end_array ();
    }

    public static Site from_text (string text) throws Error {
        var p = new Json.Parser ();
        try { p.load_from_data (text); } catch (Error e) { throw new Trouble.UNREADABLE ("Its file is damaged"); }
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT || word (root.get_object (), "format") != "crimson-site-draft")
            throw new Trouble.UNREADABLE ("It isn't a site made here");
        var o = root.get_object ();
        var v = o.get_member ("version");
        if (v == null || v.get_value_type () != typeof (int64) || v.get_int () < 1) throw new Trouble.UNREADABLE ("Its file doesn't say which version it is");
        if (v.get_int () > 1) throw new Trouble.NEWER ("It was made with a newer version of Site Builder");
        var s = new Site (word (o, "name"));
        s.about = word (o, "about");
        if (colour (word (o, "cloth"))) s.cloth = word (o, "cloth");
        if (colour (word (o, "accent"))) s.accent = word (o, "accent");
        s.star = truth (o, "star", true);
        s.pages = new GenericArray<Page> ();
        foreach (var n in list (o, "pages")) {
            var q = thing (n);
            var page = new Page (word (q, "file"), word (q, "title"));
            if (!page_name (page.file) || s.page (page.file) != null) throw new Trouble.UNREADABLE ("One of its pages has a name that isn't allowed");
            page.in_menu = truth (q, "menu", true);
            foreach (var m in list (q, "parts")) {
                var t = thing (m);
                var kind = Kind.find (word (t, "kind"));
                if (kind == null) throw new Trouble.UNREADABLE ("It has a part of a kind that isn't known, “%s”".printf (word (t, "kind")));
                var part = new Part (kind);
                part.place = word (t, "place") == "left" || word (t, "place") == "right" ? word (t, "place") : "";
                take (t, kind.fields, part.values);
                if (kind.entry != "") foreach (var e in list (t, "entries")) {
                    var values = new Values ();
                    take (thing (e), kind.entry_fields, values);
                    part.entries.add (values);
                }
                page.parts.add (part);
            }
            s.pages.add (page);
        }
        if (s.pages.length == 0 || !s.pages[0].front) throw new Trouble.UNREADABLE ("It has no front page");
        foreach (var n in list (o, "media")) if (n.get_value_type () == typeof (string) && media_name (n.get_string ())) s.media.add (n.get_string ());
        foreach (var n in list (o, "written")) if (n.get_value_type () == typeof (string) && page_name (n.get_string ())) s.written.add (n.get_string ());
        return s;
    }
    private static string word (Json.Object o, string name) {
        var n = o.get_member (name);
        return n != null && n.get_value_type () == typeof (string) ? n.get_string () : "";
    }
    private static bool truth (Json.Object o, string name, bool otherwise) {
        var n = o.get_member (name);
        return n != null && n.get_value_type () == typeof (bool) ? n.get_boolean () : otherwise;
    }
    private static List<weak Json.Node> list (Json.Object o, string name) {
        var n = o.get_member (name);
        return n != null && n.get_node_type () == Json.NodeType.ARRAY ? n.get_array ().get_elements () : new List<weak Json.Node> ();
    }
    private static Json.Object thing (Json.Node n) throws Error {
        if (n.get_node_type () != Json.NodeType.OBJECT) throw new Trouble.UNREADABLE ("Its file is damaged");
        return n.get_object ();
    }
    private static void take (Json.Object o, Field[] fields, Values v) { foreach (var f in fields) v[f.key] = word (o, f.key); }

    public static bool colour (string s) { return Regex.match_simple ("^#[0-9a-f]{6}$", s, RegexCompileFlags.DOLLAR_ENDONLY); }
    public static bool page_name (string s) { return Regex.match_simple ("^[a-z0-9][a-z0-9-]{0,60}\\.html$", s, RegexCompileFlags.DOLLAR_ENDONLY); }
    /// pictures/, media/ or files/ and one plain name, never a way out of the folder.
    public static bool media_name (string s) { return Regex.match_simple ("^(pictures|media|files)/[A-Za-z0-9_][A-Za-z0-9._-]{0,120}$", s, RegexCompileFlags.DOLLAR_ENDONLY); }

    // ── names ──

    /// A title as a file's name: “Rent & repairs” is rent-repairs.
    public static string slug (string title) {
        var plain = (title.normalize (-1, NormalizeMode.ALL_COMPOSE) ?? "").to_ascii ().down ();
        var b = new StringBuilder ();
        for (int i = 0; i < plain.length && b.len < 40; i++) {
            if (plain[i].isalnum ()) b.append_c (plain[i]);
            else if (plain[i] != '\'' && plain[i] != '?' && b.len > 0 && b.str[b.len - 1] != '-') b.append_c ('-');
        }
        var s = b.str;
        while (s.has_suffix ("-")) s = s.substring (0, s.length - 1);
        return s != "" ? s : "page";
    }

    /// A page to add, whose file no other page has and nothing in the folder has either.
    public Page new_page (string title, string? folder) {
        var stem = slug (title);
        if (stem == "index") stem = "page";
        var file = stem + ".html";
        for (int n = 2; page (file) != null || (folder != null && !has (written, file) && FileUtils.test (Path.build_filename (folder, file), FileTest.EXISTS)); n++) file = "%s-%d.html".printf (stem, n);
        return new Page (file, title);
    }

    public static bool has (GenericArray<string> list, string s) { return list.find_with_equal_func (s, str_equal); }

    /// A name in pictures/, media/ or files/ that's free, near the one a file had.
    public string free_media (string under, string name, string folder) {
        int dot = name.last_index_of_char ('.');
        var stem = slug (dot > 0 ? name.substring (0, dot) : name);
        var end = "";
        if (dot > 0) { var e = slug (name.substring (dot + 1)); if (e != "page") end = "." + e; }
        for (int n = 1;; n++) {
            var path = "%s/%s%s%s".printf (under, stem, n == 1 ? "" : "-%d".printf (n), end);
            if (!has (media, path) && !FileUtils.test (Path.build_filename (folder, path), FileTest.EXISTS)) return path;
        }
    }

    // ── its folder ──

    public static Site load (string folder) throws Error {
        string text;
        var path = Path.build_filename (folder, SOURCE);
        if (!FileUtils.test (path, FileTest.EXISTS)) throw new Trouble.UNREADABLE ("It isn't a site made with Site Builder");
        FileUtils.get_contents (path, out text);
        if (!text.validate ()) throw new Trouble.UNREADABLE ("Its file is damaged");
        return from_text (text);
    }

    /// Where a new site of this name goes: a folder that isn't there yet.
    public static string free_folder (string home, string name) {
        var stem = slug (name);
        if (stem == "page") stem = "site";
        var path = Path.build_filename (home, stem);
        for (int n = 2; FileUtils.test (path, FileTest.EXISTS); n++) path = Path.build_filename (home, "%s-%d".printf (stem, n));
        return path;
    }

    /// A document to be handed out with the site: copied into its folder. The name it has there.
    public string add_document (string folder, string path) throws Error {
        var name = Path.get_basename (path);
        var low = name.down ();
        if (low.has_suffix (".js") || low.has_suffix (".mjs") || low.has_suffix (".wasm")) throw new Trouble.NOT_ALLOWED ("Scripts don't run in a signed site, so they're left out of one");
        var to = free_media ("files", name, folder);
        DirUtils.create_with_parents (Path.build_filename (folder, "files"), 0755);
        File.new_for_path (path).copy (File.new_for_path (Path.build_filename (folder, to)), FileCopyFlags.TARGET_DEFAULT_PERMS);
        media.add (to);
        return to;
    }

    /// Whether anything links to this picture or document.
    public bool uses (string path) {
        for (int i = 0; i < pages.length; i++) for (int j = 0; j < pages[i].parts.length; j++) {
            var p = pages[i].parts[j];
            for (int k = -1; k < p.entries.length; k++) {
                var v = p.at (k);
                foreach (var f in k < 0 ? p.kind.fields : p.kind.entry_fields)
                    if (v[f.key] == path || (f.ask == Ask.TEXT && ("](" + path + ")") in v[f.key])) return true;
            }
        }
        return false;
    }

    /// Writes all of it. What it's made from goes first, so that whatever happens after that, nothing written is lost.
    public void save (string folder) throws Error {
        if (DirUtils.create_with_parents (folder, 0755) != 0) throw new FileError.FAILED ("%s", strerror (errno));
        var old = written;
        var now = new GenericArray<string> ();
        for (int i = 0; i < pages.length; i++) now.add (pages[i].file);
        written = new GenericArray<string> ();
        for (int i = 0; i < now.length; i++) written.add (now[i]);
        // (one still to be deleted stays on the list until it's gone)
        for (int i = 0; i < old.length; i++) if (!has (now, old[i]) && FileUtils.test (Path.build_filename (folder, old[i]), FileTest.EXISTS)) written.add (old[i]);
        FileUtils.set_contents (Path.build_filename (folder, SOURCE), to_text ());

        for (int i = 0; i < pages.length; i++) put_file (Path.build_filename (folder, pages[i].file), new Writer (this, pages[i], false).document ());
        put_file (Path.build_filename (folder, "style.css"), Writer.style (this));
        put_file (Path.build_filename (folder, "stitch.svg"), Writer.data ("stitch.svg"));
        for (int i = 0; i < old.length; i++) if (!has (now, old[i])) FileUtils.unlink (Path.build_filename (folder, old[i]));
        // a picture or document nothing shows any more mustn't be published with the rest. It's kept for undo, where it isn't
        for (int i = 0; i < media.length; i++) {
            var here = Path.build_filename (folder, media[i]);
            var aside = Path.build_filename (folder, UNUSED, media[i]);
            var used = uses (media[i]);
            if (used == FileUtils.test (here, FileTest.EXISTS)) continue;
            var from = used ? aside : here;
            var to = used ? here : aside;
            if (!FileUtils.test (from, FileTest.EXISTS)) continue;
            DirUtils.create_with_parents (Path.get_dirname (to), 0755);
            if (FileUtils.rename (from, to) != 0) throw new FileError.FAILED ("%s", strerror (errno));
        }
    }
    private static void put_file (string path, string text) throws Error {
        string old;
        try { if (FileUtils.get_contents (path, out old) && old == text) return; } catch (Error e) { }      // not there yet
        FileUtils.set_contents (path, text);
    }
}

/// Undo: the site as it was before each change. Letters typed one after another in one place are one change.
public class History : Object {
    private const int MOST = 200;
    private GenericArray<string> back = new GenericArray<string> ();
    private GenericArray<string> ahead = new GenericArray<string> ();
    private string at = "";

    /// To be called before a change. `where` names the place typed in; "" for a change that stands by itself.
    public void before (Site s, string where = "") {
        ahead.length = 0;
        if (where != "" && where == at) return;
        at = where;
        back.add (s.to_text ());
        if (back.length > MOST) back.remove_index (0);
    }
    /// The next letter begins a new change.
    public void rest () { at = ""; }
    public bool can_undo { get { return back.length > 0; } }
    public bool can_redo { get { return ahead.length > 0; } }
    public Site? undo (Site now) { return go (now, back, ahead); }
    public Site? redo (Site now) { return go (now, ahead, back); }

    private Site? go (Site now, GenericArray<string> from, GenericArray<string> to) {
        if (from.length == 0) return null;
        at = "";
        var text = from[from.length - 1];
        from.remove_index (from.length - 1);
        to.add (now.to_text ());
        try {
            var s = Site.from_text (text);
            // what's in the folder isn't undone: it's still ours to look after
            s.written = now.written;
            s.media = now.media;
            return s;
        } catch (Error e) { return null; }
    }
}

}
