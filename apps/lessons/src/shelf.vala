// SPDX-License-Identifier: GPL-3.0-or-later
// The books on People's Archive's shelf (Documents/People's Archive/library.json), to name as readings. Read only.
namespace Lessons {

public class Book : Object {
    public string title;
    public string author;
}

namespace Shelf {
    public string index () {
        var docs = Environment.get_user_special_dir (UserDirectory.DOCUMENTS) ?? Path.build_filename (Environment.get_home_dir (), "Documents");
        return Path.build_filename (docs, "People's Archive", "library.json");
    }

    /// In order of title; none when there's no shelf or it can't be read.
    public GenericArray<Book> books (string path) {
        var list = new GenericArray<Book> ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.ARRAY) return list;
            foreach (var n in root.get_array ().get_elements ()) {
                if (n.get_node_type () != Json.NodeType.OBJECT) continue;
                var b = new Book ();
                b.title = text (n.get_object (), "title", "a book");
                b.author = text (n.get_object (), "author", "a book");
                if (b.title != "") list.add (b);
            }
        } catch (Error e) { }
        list.sort ((a, b) => a.title.collate (b.title));
        return list;
    }
}

}
