// SPDX-License-Identifier: GPL-3.0-or-later
// The shelf: books in a folder of the person's own (Documents/People's Archive), with library.json beside them.
// Books dropped into the folder by hand join the shelf the next time it's read.
namespace PeoplesArchive {

/// A book on the shelf: its file, where it came from and under what terms, and where its reader is up to.
public class ShelfBook : Object {
    public string id = "";
    public string title = "";
    public string author = "";
    public string language = "";
    /// The file's name in the shelf's folder.
    public string file = "";
    public string source = "";
    public string source_url = "";
    public string licence = "";
    public DateTime added = new DateTime.now_utc ();
    public DateTime? last_read;
    public int chapter;
    /// How far down the chapter (0–1).
    public double position;
    public int chapters;
    public GenericArray<int> bookmarks = new GenericArray<int> ();

    public double progress {
        get { return chapters <= 0 ? 0 : ((chapter + position) / chapters).clamp (0, 1); }
    }

    public DateTime recent { get { return last_read ?? added; } }

    public bool has_bookmark (int c) {
        for (int i = 0; i < bookmarks.length; i++) if (bookmarks[i] == c) return true;
        return false;
    }

    public void toggle_bookmark (int c) {
        for (int i = 0; i < bookmarks.length; i++) if (bookmarks[i] == c) { bookmarks.remove_index (i); return; }
        bookmarks.add (c);
        bookmarks.sort ((a, b) => a - b);
    }

    // library.json: the names the C# version wrote (camelCase), so a shelf carries over
    public Json.Node to_json () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("id"); b.add_string_value (id);
        b.set_member_name ("title"); b.add_string_value (title);
        b.set_member_name ("author"); b.add_string_value (author);
        b.set_member_name ("language"); b.add_string_value (language);
        b.set_member_name ("file"); b.add_string_value (file);
        b.set_member_name ("source"); b.add_string_value (source);
        b.set_member_name ("sourceUrl"); b.add_string_value (source_url);
        b.set_member_name ("licence"); b.add_string_value (licence);
        b.set_member_name ("added"); b.add_string_value (added.format_iso8601 ());
        b.set_member_name ("lastRead");
        if (last_read != null) b.add_string_value (last_read.format_iso8601 ()); else b.add_null_value ();
        b.set_member_name ("chapter"); b.add_int_value (chapter);
        b.set_member_name ("position"); b.add_double_value (position);
        b.set_member_name ("chapters"); b.add_int_value (chapters);
        b.set_member_name ("bookmarks");
        b.begin_array ();
        for (int i = 0; i < bookmarks.length; i++) b.add_int_value (bookmarks[i]);
        b.end_array ();
        b.end_object ();
        return b.get_root ();
    }

    public static ShelfBook from_json (Json.Object o) {
        var s = new ShelfBook ();
        s.id = str (o, "id"); s.title = str (o, "title"); s.author = str (o, "author"); s.language = str (o, "language");
        s.file = str (o, "file"); s.source = str (o, "source"); s.source_url = str (o, "sourceUrl"); s.licence = str (o, "licence");
        s.added = date (o, "added") ?? new DateTime.now_utc ();
        s.last_read = date (o, "lastRead");
        s.chapter = (int) num (o, "chapter");
        s.position = num (o, "position");
        s.chapters = (int) num (o, "chapters");
        if (o.has_member ("bookmarks") && o.get_member ("bookmarks").get_node_type () == Json.NodeType.ARRAY)
            o.get_array_member ("bookmarks").foreach_element ((a, i, n) => {
                if (n.get_value_type () == typeof (int64) || n.get_value_type () == typeof (double)) s.bookmarks.add ((int) n.get_double ());
            });
        return s;
    }

    internal static string str (Json.Object o, string k) {
        if (!o.has_member (k)) return "";
        var n = o.get_member (k);
        return n.get_value_type () == typeof (string) ? n.get_string () : "";
    }

    internal static double num (Json.Object o, string k) {
        if (!o.has_member (k)) return 0;
        var n = o.get_member (k);
        var t = n.get_value_type ();
        return t == typeof (int64) || t == typeof (double) ? n.get_double () : 0;
    }

    internal static DateTime? date (Json.Object o, string k) {
        var s = str (o, k);
        if (s.length == 0) return null;
        // .NET wrote times without a zone as local ones
        return new DateTime.from_iso8601 (s, new TimeZone.local ());
    }
}

public class Library : Object {
    public string folder { get; private set; }
    public GenericArray<ShelfBook> books = new GenericArray<ShelfBook> ();
    private string index { owned get { return Path.build_filename (folder, "library.json"); } }

    public Library (string folder) { this.folder = folder; }

    public static string default_folder () {
        var docs = Environment.get_user_special_dir (UserDirectory.DOCUMENTS);
        if (docs == null || docs.length == 0) docs = Path.build_filename (Environment.get_home_dir (), "Documents");
        return Path.build_filename (docs, "People's Archive");
    }

    /// Reads the shelf, adds books found in the folder that it doesn't list, drops ones whose file is gone.
    public void load () {
        DirUtils.create_with_parents (folder, 0755);
        books = new GenericArray<ShelfBook> ();
        try {
            if (FileUtils.test (index, FileTest.EXISTS)) {
                var p = new Json.Parser ();
                p.load_from_file (index);
                var root = p.get_root ();
                if (root != null && root.get_node_type () == Json.NodeType.ARRAY)
                    root.get_array ().foreach_element ((a, i, n) => {
                        if (n.get_node_type () == Json.NodeType.OBJECT) books.add (ShelfBook.from_json (n.get_object ()));
                    });
            }
        } catch (Error e) { books = new GenericArray<ShelfBook> (); }
        for (int i = books.length - 1; i >= 0; i--)
            if (!FileUtils.test (Path.build_filename (folder, books[i].file), FileTest.EXISTS)) books.remove_index (i);
        try {
            var d = Dir.open (folder);
            string? name;
            var found = new GenericArray<string> ();
            while ((name = d.read_name ()) != null) found.add (name);
            found.sort (strcmp);
            foreach (var n in found.data) {
                var f = Path.build_filename (folder, n);
                if (!is_book (f) || !FileUtils.test (f, FileTest.IS_REGULAR) || by_file (n) != null) continue;
                try { books.add (describe (f, "This computer", "", "")); } catch (Error e) { }
            }
        } catch (Error e) { }
        save ();
    }

    public void save () {
        DirUtils.create_with_parents (folder, 0755);
        var arr = new Json.Node (Json.NodeType.ARRAY);
        var a = new Json.Array ();
        for (int i = 0; i < books.length; i++) a.add_element (books[i].to_json ());
        arr.set_array (a);
        var g = new Json.Generator ();
        g.pretty = true;
        g.set_root (arr);
        var tmp = index + ".saving";
        try {
            g.to_file (tmp);
            FileUtils.rename (tmp, index);
        } catch (Error e) { warning ("The shelf couldn't be saved: %s", e.message); }
    }

    public static bool is_book (string file) {
        var f = file.down ();
        return f.has_suffix (".epub") || f.has_suffix (".txt");
    }

    /// A shelf entry for a file, from what the book says about itself.
    public static ShelfBook describe (string file, string source, string url, string licence) throws Error {
        var b = Book.open (file);
        var s = new ShelfBook ();
        s.id = Uuid.string_random ().replace ("-", "").substring (0, 12);
        s.title = b.title; s.author = b.author; s.language = b.language;
        s.file = Path.get_basename (file); s.source = source; s.source_url = url;
        s.licence = licence.length > 0 ? licence : b.rights;
        s.added = new DateTime.now_utc ();
        s.chapters = b.chapters.length;
        return s;
    }

    /// Puts a downloaded (or chosen) file on the shelf: copied into the folder under a tidy name.
    public ShelfBook add (string file, string source, string url, string licence, string? title = null, string? author = null) throws Error {
        DirUtils.create_with_parents (folder, 0755);
        var ext = Book.is_zip (file) ? ".epub" : ".txt";
        var info = describe (file, source, url, licence);
        if (title != null && title.strip ().length > 0 && (info.title.length == 0 || info.title == Book.name_without_extension (file))) info.title = title;
        if (author != null && author.strip ().length > 0 && info.author.length == 0) info.author = author;
        var name = safe (info.author.length > 0 ? "%s - %s".printf (info.title, info.author) : info.title);
        var dest = Path.build_filename (folder, name + ext);
        var src = full (file);
        for (int k = 2; FileUtils.test (dest, FileTest.EXISTS) && full (dest) != src; k++)
            dest = Path.build_filename (folder, "%s %d%s".printf (name, k, ext));
        if (full (dest) != src)
            File.new_for_path (file).copy (File.new_for_path (dest), FileCopyFlags.NONE);
        info.file = Path.get_basename (dest);
        for (int i = books.length - 1; i >= 0; i--) if (books[i].file == info.file) books.remove_index (i);
        books.add (info);
        save ();
        return info;
    }

    private static string full (string p) {
        return File.new_for_path (p).get_path () ?? p;
    }

    public void remove (ShelfBook b) {
        var f = path_of (b);
        if (FileUtils.test (f, FileTest.EXISTS)) FileUtils.remove (f);
        books.remove (b);
        save ();
    }

    public string path_of (ShelfBook b) { return Path.build_filename (folder, b.file); }

    public ShelfBook? by_file (string name) {
        for (int i = 0; i < books.length; i++) if (books[i].file == name) return books[i];
        return null;
    }

    /// Already on the shelf from this address (so a search can say so).
    public ShelfBook? from_url (string url) {
        if (url.length == 0) return null;
        for (int i = 0; i < books.length; i++) if (books[i].source_url == url) return books[i];
        return null;
    }

    public GenericArray<ShelfBook> search (string query) {
        var q = query.strip ().casefold ();
        var list = new GenericArray<ShelfBook> ();
        for (int i = 0; i < books.length; i++) {
            var b = books[i];
            if (q.length == 0 || b.title.casefold ().contains (q) || b.author.casefold ().contains (q) || b.source.casefold ().contains (q))
                list.add (b);
        }
        list.sort_with_data ((a, b) => b.recent.compare (a.recent));
        return list;
    }

    public static string safe (string name) {
        var sb = new StringBuilder ();
        unichar c;
        int i = 0;
        while (name.get_next_char (ref i, out c)) {
            if (c == '/' || c == '\\' || c == ':' || c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|' || c == 0 || c.iscntrl ())
                sb.append_c (' ');
            else sb.append_unichar (c);
        }
        var s = Book.clean (sb.str);
        while (s.has_suffix (".")) s = s.substring (0, s.length - 1);
        if (s.char_count () > 120) s = s.substring (0, s.index_of_nth_char (120)).chomp ();
        return s.length == 0 ? "Book" : s;
    }
}

}
