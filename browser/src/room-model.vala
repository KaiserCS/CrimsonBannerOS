// SPDX-License-Identifier: GPL-3.0-or-later
// The rooms: each is a window with sign-ins of its own (rooms.vala). This keeps their names, their colours and the tabs that were open
// in them. No window and no WebKit here.
namespace Online {

public class Room : Object {
    public string id = "";
    public string name = "";
    public string colour = "";          // one of RoomList.COLOURS
    public string[] tabs = {};          // to open it with next time
}

public class RoomList : Object {
    /// The names the colours are chosen by. Violet is the private windows'.
    public const string[] COLOURS = { "Blue", "Green", "Amber", "Teal", "Rose", "Olive" };
    private const int[] TINTS = { 24, 74, 150,  18, 98, 52,  140, 78, 8,  8, 98, 108,  150, 28, 78,  88, 92, 20 };
    public const int MOST = 12;
    public const int NAME = 24;         // letters: it's on the window's bar

    public string file { get; construct; }
    public GenericArray<Room> all = new GenericArray<Room> ();
    /// Rooms that were removed, whose folders may still be there.
    public GenericArray<string> gone = new GenericArray<string> ();

    public RoomList (string file) { Object (file: file); }

    public static void tint (string colour, out int r, out int g, out int b) {
        int at = 0;
        for (int i = 0; i < COLOURS.length; i++) if (COLOURS[i] == colour) at = i * 3;
        r = TINTS[at]; g = TINTS[at + 1]; b = TINTS[at + 2];
    }

    /// Its name becomes a folder's.
    public static bool is_id (string s) {
        if (s.length != 16) return false;
        for (int i = 0; i < 16; i++) if (!(s[i] >= '0' && s[i] <= '9' || s[i] >= 'a' && s[i] <= 'f')) return false;
        return true;
    }

    /// As it can be used: "" when nothing's left.
    public static string name_from (string s) {
        var words = new StringBuilder ();
        unichar c;
        for (int i = 0; s.get_next_char (ref i, out c);) words.append_unichar (c.iscntrl () ? ' ' : c);
        var one = words.str.strip ();
        return one.char_count () > NAME ? one.substring (0, one.index_of_nth_char (NAME)).strip () : one;
    }

    public Room? find (string id) {
        foreach (var r in all) if (r.id == id) return r;
        return null;
    }

    /// Nobody could tell two of the same name apart.
    public bool has_name (string name, Room? but) {
        foreach (var r in all) if (r != but && r.name.casefold () == name.casefold ()) return true;
        return false;
    }

    /// The first colour no room has.
    public string free_colour () {
        foreach (unowned string c in COLOURS) {
            bool taken = false;
            foreach (var r in all) if (r.colour == c) taken = true;
            if (!taken) return c;
        }
        return COLOURS[all.length % COLOURS.length];
    }

    public Room add (string name, string colour) throws Error {
        var r = new Room ();
        r.id = "%08x%08x".printf (Random.next_int (), Random.next_int ());
        r.name = name;
        r.colour = colour;
        all.add (r);
        try { save (); } catch (Error e) { all.remove (r); throw e; }
        return r;
    }

    public void remove (Room r) throws Error {
        if (!all.remove (r)) return;
        gone.add (r.id);
        save ();
    }

    public void load () {
        all = new GenericArray<Room> ();
        gone = new GenericArray<string> ();
        if (!FileUtils.test (file, FileTest.EXISTS)) return;
        var p = new Json.Parser ();
        try {
            p.load_from_file (file);
            if (p.get_root () == null || p.get_root ().get_node_type () != Json.NodeType.OBJECT) throw new IOError.INVALID_DATA ("not a list of rooms");
        } catch (Error e) {
            // the next save would write over it, and with it which folder is which room's
            printerr ("online: the rooms: %s\n", e.message);
            FileUtils.rename (file, file + ".unreadable");
            return;
        }
        var o = p.get_root ().get_object ();
        foreach (var n in items (o, "Rooms")) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var r = new Room ();
            r.id = text (n.get_object ().get_member ("Id"));
            r.name = name_from (text (n.get_object ().get_member ("Name")));
            r.colour = text (n.get_object ().get_member ("Colour"));
            if (!is_id (r.id) || find (r.id) != null) continue;
            if (r.name == "") r.name = "Room";
            if (!(r.colour in COLOURS)) r.colour = COLOURS[0];
            string[] tabs = {};
            foreach (var t in items (n.get_object (), "Tabs")) if (text (t) != "") tabs += text (t);
            r.tabs = tabs;
            all.add (r);
        }
        foreach (var n in items (o, "Removed")) if (is_id (text (n)) && find (text (n)) == null) gone.add (text (n));
    }

    private static List<weak Json.Node> items (Json.Object o, string k) {
        var n = o.get_member (k);
        return n != null && n.get_node_type () == Json.NodeType.ARRAY ? n.get_array ().get_elements () : new List<weak Json.Node> ();
    }
    private static string text (Json.Node? n) { return n != null && n.get_value_type () == typeof (string) ? n.get_string () : ""; }

    public void save () throws Error {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("Format"); b.add_int_value (1);
        b.set_member_name ("Rooms");
        b.begin_array ();
        foreach (var r in all) {
            b.begin_object ();
            b.set_member_name ("Id"); b.add_string_value (r.id);
            b.set_member_name ("Name"); b.add_string_value (r.name);
            b.set_member_name ("Colour"); b.add_string_value (r.colour);
            b.set_member_name ("Tabs");
            b.begin_array ();
            foreach (unowned string t in r.tabs) b.add_string_value (t);
            b.end_array ();
            b.end_object ();
        }
        b.end_array ();
        b.set_member_name ("Removed");
        b.begin_array ();
        foreach (unowned string id in gone) b.add_string_value (id);
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        g.pretty = true;
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        FileUtils.set_contents_full (file, g.to_data (null), -1, FileSetContentsFlags.CONSISTENT, 0600);
    }
}

}
