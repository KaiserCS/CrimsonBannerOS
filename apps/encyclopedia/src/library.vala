// SPDX-License-Identifier: GPL-3.0-or-later
// The encyclopedias on this computer, the articles a person saved and Encyclopedia's settings. What was read or looked
// for isn't written down anywhere.
namespace Encyclopedia {

public class Saved : Object {
    public string book;         // Book.name
    public string address;
    public string title;
}

public class Library : Object {
    public GenericArray<Book> books = new GenericArray<Book> ();
    public GenericArray<Saved> saved = new GenericArray<Saved> ();
    /// Files here that can't be opened, with why.
    public GenericArray<string> troubles = new GenericArray<string> ();
    public string folder { get; private set; }      // where downloads go
    public string open_book = "";                   // the file open last
    public double text_size = 1.0;
    /// false: samples and tests, where nothing is written.
    public bool keep = true;

    private string settings_file;
    private string[] elsewhere = {};        // files used where they are

    public Library (string? folder = null, string? settings_file = null) {
        this.folder = folder ?? own_folder ();
        this.settings_file = settings_file ?? Path.build_filename (Environment.get_user_config_dir (), "crimson-encyclopedia", "settings.json");
        load ();
    }

    /// Nothing but one file: a sample, with nothing read or written.
    public Library.only (string? file) {
        folder = own_folder ();
        settings_file = "";
        keep = false;
        if (file != null) take (file);
    }

    private static string own_folder () { return Path.build_filename (Environment.get_user_data_dir (), "crimson-encyclopedia"); }

    private void load () {
        try {
            var p = new Json.Parser ();
            p.load_from_file (settings_file);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
            var o = root.get_object ();
            var f = str (o, "Folder");
            if (Path.is_absolute (f)) folder = f;
            open_book = str (o, "Open");
            if (o.has_member ("TextSize") && o.get_member ("TextSize").get_value_type () == typeof (double)) text_size = o.get_double_member ("TextSize").clamp (0.7, 2.5);
            foreach (var n in list (o, "Files")) if (n.get_value_type () == typeof (string) && Path.is_absolute (n.get_string ())) elsewhere += n.get_string ();
            foreach (var n in list (o, "Saved")) if (n.get_node_type () == Json.NodeType.OBJECT) {
                var s = new Saved ();
                s.book = str (n.get_object (), "Book");
                s.address = str (n.get_object (), "Address");
                s.title = str (n.get_object (), "Title");
                if (s.book != "" && s.address != "" && s.title != "") saved.add (s);
            }
        } catch (Error e) { }       // none yet
    }

    private static string str (Json.Object o, string name) {
        return o.has_member (name) && o.get_member (name).get_value_type () == typeof (string) ? o.get_string_member (name) : "";
    }

    private static List<weak Json.Node> list (Json.Object o, string name) {
        return o.has_member (name) && o.get_member (name).get_node_type () == Json.NodeType.ARRAY ? o.get_array_member (name).get_elements () : new List<weak Json.Node> ();
    }

    public void save () throws Error {
        if (!keep) return;
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("Folder"); b.add_string_value (folder == own_folder () ? "" : folder);
        b.set_member_name ("Open"); b.add_string_value (open_book);
        b.set_member_name ("TextSize"); b.add_double_value (text_size);
        b.set_member_name ("Files");
        b.begin_array ();
        foreach (var f in elsewhere) b.add_string_value (f);
        b.end_array ();
        b.set_member_name ("Saved");
        b.begin_array ();
        for (int i = 0; i < saved.length; i++) {
            b.begin_object ();
            b.set_member_name ("Book"); b.add_string_value (saved[i].book);
            b.set_member_name ("Address"); b.add_string_value (saved[i].address);
            b.set_member_name ("Title"); b.add_string_value (saved[i].title);
            b.end_object ();
        }
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.set_root (b.get_root ());
        DirUtils.create_with_parents (Path.get_dirname (settings_file), 0700);
        g.to_file (settings_file);
    }

    // ── the files ──

    private Book? take (string file) {
        for (int i = 0; i < books.length; i++) if (books[i].file == file) return books[i];
        try {
            var b = new Book (file);
            books.add (b);
            return b;
        } catch (Error e) { troubles.add ("%s: %s".printf (Path.get_basename (file), e.message)); return null; }
    }

    /// Looks at what's there now. A drive that isn't connected is only passed over, so its files are back when it is.
    public void look () {
        if (!keep) return;
        books = new GenericArray<Book> ();
        troubles = new GenericArray<string> ();
        foreach (var f in new string[] { folder, own_folder () }) {
            try {
                var d = Dir.open (f);
                string? n;
                while ((n = d.read_name ()) != null) if (n.down ().has_suffix (".zim")) take (Path.build_filename (f, n));
            } catch (Error e) { }
        }
        foreach (var f in elsewhere) if (FileUtils.test (f, FileTest.EXISTS)) take (f);
        books.sort ((a, b) => {
            int d = a.title.casefold ().collate (b.title.casefold ());
            return d != 0 ? d : strcmp (b.date, a.date);
        });
    }

    /// Uses a file where it is: these are too large to copy without being asked.
    public Book add (string file) throws Error {
        var b = new Book (file);
        for (int i = 0; i < books.length; i++) if (books[i].file == file) return books[i];
        books.add (b);
        if (Path.get_dirname (file) != folder && Path.get_dirname (file) != own_folder () && !(file in elsewhere)) {
            elsewhere += file;
            save ();
        }
        return b;
    }

    /// Whether removing it deletes the file (it was downloaded here) or only forgets it.
    public bool ours (Book b) { return !(b.file in elsewhere); }

    public void remove (Book b) throws Error {
        if (ours (b)) File.new_for_path (b.file).delete ();
        else {
            string[] rest = {};
            foreach (var f in elsewhere) if (f != b.file) rest += f;
            elsewhere = rest;
        }
        if (open_book == b.file) open_book = "";
        books.remove (b);           // last: the list may be all that holds it
        save ();
    }

    /// Downloads go to another folder from now on; what's here stays where it is and stays in the list.
    public void move_to (string to) throws Error {
        for (int i = 0; i < books.length; i++) {
            var at = Path.get_dirname (books[i].file);
            if (at == folder && at != to && at != own_folder () && !(books[i].file in elsewhere)) elsewhere += books[i].file;
        }
        folder = to;
        save ();
    }

    public Book? named (string name) {
        for (int i = 0; i < books.length; i++) if (books[i].name == name) return books[i];
        return null;
    }

    // ── saved articles ──

    public int saved_at (Book b, string address) {
        for (int i = 0; i < saved.length; i++) if (saved[i].book == b.name && saved[i].address == address) return i;
        return -1;
    }

    public void keep_article (Book b, string address, string title) throws Error {
        if (saved_at (b, address) >= 0) return;
        saved.insert (0, new Saved () { book = b.name, address = address, title = title });
        save ();
    }

    public void drop_article (int i) throws Error {
        saved.remove_index (i);
        save ();
    }
}

}
