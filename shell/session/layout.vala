// SPDX-License-Identifier: GPL-3.0-or-later
// Where the desktop's icons sit (RedStarOS/Services/DesktopLayout.cs, ~/.config/redstaros/desktop.json): on a grid
// filled down the left-hand columns first, each icon kept where it was dragged (by name), new ones in the first free
// place. Auto arrange lays them out in order with no gaps.
namespace Session {

public class Layout : Object {
    /// 0 small, 1 medium, 2 large (the C# shell's enum, written as a number).
    public int size { get; set; default = 1; }
    /// 0 name, 1 size, 2 type, 3 date.
    public int sort { get; set; default = 0; }
    public bool auto_arrange { get; set; }
    public bool show_icons { get; set; default = true; }
    /// name → column, row
    private HashTable<string, string> cells = new HashTable<string, string> (str_hash, str_equal);
    private Json.Object root = new Json.Object ();
    public string path { get; private set; }

    public Layout (string? path = null) {
        this.path = path ?? Paths.config_file ("desktop.json");
        try {
            var p = new Json.Parser ();
            p.load_from_file (this.path);
            var n = p.get_root ();
            if (n == null || n.get_node_type () != Json.NodeType.OBJECT) return;
            root = n.get_object ();
            size = int_of ("Size", 1).clamp (0, 2);
            sort = int_of ("Sort", 0).clamp (0, 3);
            auto_arrange = root.has_member ("AutoArrange") && root.get_boolean_member_with_default ("AutoArrange", false);
            show_icons = root.get_boolean_member_with_default ("ShowIcons", true);
            var c = root.has_member ("Cells") ? root.get_object_member ("Cells") : null;
            if (c != null)
                c.foreach_member ((o, name, node) => {
                    if (node.get_node_type () != Json.NodeType.ARRAY) return;
                    var a = node.get_array ();
                    if (a.get_length () == 2) cells.insert (name, "%d,%d".printf ((int) a.get_int_element (0), (int) a.get_int_element (1)));
                });
        } catch (Error e) { }
    }

    private int int_of (string key, int fallback) {
        if (!root.has_member (key)) return fallback;
        var n = root.get_member (key);
        if (n.get_value_type () == typeof (int64)) return (int) n.get_int ();
        // a string enum ("Large"), should a newer shell write it so
        var s = n.get_value_type () == typeof (string) ? n.get_string () : "";
        string[] names = key == "Size" ? new string[] { "Small", "Medium", "Large" } : new string[] { "Name", "Size", "Type", "Date" };
        for (int i = 0; i < names.length; i++) if (names[i] == s) return i;
        return fallback;
    }

    /// A cell's width and height and its icon's, in points.
    public void cell_size (out int w, out int h, out int icon) {
        if (size == 0) { w = 78; h = 74; icon = 32; }
        else if (size == 2) { w = 116; h = 138; icon = 80; }
        else { w = 92; h = 102; icon = 48; }
    }

    /// Where each name (already in order) goes on a grid of rows × cols: where it was kept, if that's free and on
    /// the grid, else the first free place down each column from the left. Each value is col * rows + row.
    public HashTable<string, int> place (string[] names, int rows, int cols) {
        rows = int.max (1, rows);
        cols = int.max (1, cols);
        var at = new HashTable<string, int> (str_hash, str_equal);
        var taken = new HashTable<int, bool> (direct_hash, direct_equal);
        if (!auto_arrange)
            foreach (var n in names) {
                var c = cells.lookup (n);
                if (c == null) continue;
                var p = c.split (",");
                int col = int.parse (p[0]), row = int.parse (p[1]);
                if (col < 0 || row < 0 || col >= cols || row >= rows || taken.contains (col * rows + row)) continue;
                taken.insert (col * rows + row, true);
                at.insert (n, col * rows + row);
            }
        int next = 0;
        foreach (var n in names) {
            if (at.contains (n)) continue;
            while (taken.contains (next)) next++;
            taken.insert (next, true);
            at.insert (n, next);
        }
        return at;
    }

    /// Keeps an icon where it was dropped.
    public void keep (string name, int col, int row) {
        cells.insert (name, "%d,%d".printf (col, row));
    }

    /// Renamed: it keeps its place under its new name.
    public void rename (string from, string to) {
        var c = cells.lookup (from);
        if (c == null) return;
        cells.remove (from);
        cells.insert (to, c);
    }

    /// Auto arrange on: the kept places go, as in the C# shell (SetAutoArrange).
    public void arrange (bool on) {
        auto_arrange = on;
        if (on) cells.remove_all ();
    }

    /// Sorting lays them out afresh in the new order (the C# shell's SetSort).
    public void sort_by (int s) {
        sort = s.clamp (0, 3);
        cells.remove_all ();
    }

    /// Writes the file, keeping what this desktop doesn't know about.
    public void save () throws Error {
        root.set_int_member ("Size", size);
        root.set_int_member ("Sort", sort);
        root.set_boolean_member ("AutoArrange", auto_arrange);
        root.set_boolean_member ("ShowIcons", show_icons);
        var c = new Json.Object ();
        cells.foreach ((name, v) => {
            var p = v.split (",");
            var a = new Json.Array ();
            a.add_int_element (int.parse (p[0]));
            a.add_int_element (int.parse (p[1]));
            c.set_array_member (name, a);
        });
        root.set_object_member ("Cells", c);
        DirUtils.create_with_parents (Path.get_dirname (path), 0700);
        var g = new Json.Generator ();
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (root);
        g.set_root (n);
        g.to_file (path + ".tmp");
        FileUtils.rename (path + ".tmp", path);
    }
}

}
