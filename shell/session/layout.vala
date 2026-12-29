// SPDX-License-Identifier: GPL-3.0-or-later
// Where the desktop's icons sit (the C# shell's DesktopLayout.cs, ~/.config/redstaros/desktop.json): on a grid
// filled down the left-hand columns first, each icon kept where it was dragged (by name), new ones in the first free
// place. Auto arrange lays them out in order with no gaps. Beside the Desktop folder's files, the desktop can show the
// home folder and the Trash, kept by names no file can have ("/home", "/trash"). Moving between icons with the arrow keys
// and by typing a name's first letters is worked out here too, so it is tested without GTK.
namespace Session {

/// Width to decode for a shared, cover-cropped wallpaper. The two bounds
/// are the largest physical width and height across all connected displays.
/// Return -1 to keep the original when the layout is not yet known.
public int wallpaper_width (int source_width, int source_height, int width, int height) {
    if (width <= 0 || height <= 0 || source_width <= 0 || source_height <= 0) return -1;
    if (width >= source_width || height >= source_height) return source_width;
    int cover = (int) (((int64) height * source_width + source_height - 1) / source_height);
    return int.max (width, cover);
}

public class Layout : Object {
    /// 0 small, 1 medium, 2 large (the C# shell's enum, written as a number).
    public int size { get; set; default = 1; }
    /// 0 name, 1 size, 2 type, 3 date.
    public int sort { get; set; default = 0; }
    public bool auto_arrange { get; set; }
    public bool show_icons { get; set; default = true; }
    /// The home folder's icon and the Trash's: their names on the grid (no file's name has a slash in it).
    public const string HOME = "/home";
    public const string TRASH = "/trash";
    /// Which of them are shown (as Windows, the Trash unless it's turned off).
    public bool show_home { get; set; default = false; }
    public bool show_trash { get; set; default = true; }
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
            if (root.has_member ("SystemIcons") && root.get_member ("SystemIcons").get_node_type () == Json.NodeType.ARRAY) {
                var shown = root.get_array_member ("SystemIcons");
                show_home = show_trash = false;
                for (uint i = 0; i < shown.get_length (); i++) {
                    var e = shown.get_element (i);
                    if (e.get_value_type () != typeof (string)) continue;
                    if (e.get_string () == "Home") show_home = true;
                    else if (e.get_string () == "Trash") show_trash = true;
                }
            }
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

    /// The home folder's and the Trash's names, those shown, to go before the files (as Windows puts them first).
    public string[] system_names () {
        string[] r = {};
        if (show_home) r += HOME;
        if (show_trash) r += TRASH;
        return r;
    }

    /// Keeps an icon where it was dropped.
    public void keep (string name, int col, int row) {
        cells.insert (name, "%d,%d".printf (col, row));
    }

    /// Several icons dragged together: each keeps its place relative to the one held (`anchor`), which is dropped
    /// at col, row. `at` is where they are now (from place). Any that would leave the grid stay at its edge. Auto
    /// arrange keeps no places, so it turns off, as on Windows.
    public void keep_group (HashTable<string, int> at, string[] names, string anchor, int col, int row, int rows, int cols) {
        rows = int.max (1, rows);
        if (!at.contains (anchor)) { keep (anchor, col, row); return; }
        int a = at.lookup (anchor), acol = a / rows, arow = a % rows;
        if (auto_arrange) {
            // the others keep where auto arrange had put them
            auto_arrange = false;
            at.foreach ((n, c) => keep (n, c / rows, c % rows));
        }
        foreach (var n in names) {
            if (!at.contains (n)) continue;
            int c = at.lookup (n);
            keep (n, (c / rows - acol + col).clamp (0, cols - 1), (c % rows - arow + row).clamp (0, rows - 1));
        }
    }

    /// The arrow keys: the nearest icon from `from` in the direction dx, dy (one of them 0), on a grid of `rows`
    /// filled down each column. Nothing chosen yet: the first. None that way: null.
    public static string? next_to (HashTable<string, int> at, string? from, int dx, int dy, int rows) {
        rows = int.max (1, rows);
        string? best = null;
        int best_main = int.MAX, best_side = int.MAX;
        if (from == null || !at.contains (from)) {
            at.foreach ((n, c) => { if (c < best_main || (c == best_main && strcmp (n, best ?? "") < 0)) { best = n; best_main = c; } });
            return best;
        }
        int f = at.lookup (from), fc = f / rows, fr = f % rows;
        at.foreach ((n, c) => {
            int dc = c / rows - fc, dr = c % rows - fr;
            // how far along the way the key points, and how far to the side
            int main = dx != 0 ? dc * dx : dr * dy, side = dx != 0 ? dr.abs () : dc.abs ();
            if (main <= 0) return;
            if (side < best_side || (side == best_side && main < best_main)) { best = n; best_main = main; best_side = side; }
        });
        return best;
    }

    /// Typing on the desktop: the first label (in grid order) starting with what was typed, after the chosen one when
    /// the same letter is typed again, as Windows cycles through the icons starting with it. Its place, or -1.
    public static int find_typed (string[] labels_in_order, string typed, int after = -1) {
        var t = typed.casefold ();
        if (t == "" || labels_in_order.length == 0) return -1;
        unichar first = t.get_char (0);
        bool same = t.char_count () > 1 && t.replace (first.to_string (), "") == "";
        int n = labels_in_order.length;
        if (same || t.char_count () == 1) {
            // one letter (or the same letter again and again): the next one starting with it
            for (int k = 1; k <= n; k++) {
                int i = (after + k) % n;
                if (i < 0) i += n;
                if (labels_in_order[i].casefold ().has_prefix (first.to_string ())) return i;
            }
            return -1;
        }
        for (int i = 0; i < n; i++) if (labels_in_order[i].casefold ().has_prefix (t)) return i;
        return -1;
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
        var shown = new Json.Array ();
        if (show_home) shown.add_string_element ("Home");
        if (show_trash) shown.add_string_element ("Trash");
        root.set_array_member ("SystemIcons", shown);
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
