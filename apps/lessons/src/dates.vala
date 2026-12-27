// SPDX-License-Identifier: GPL-3.0-or-later
// The days sessions fall on, and putting them in Calendar. Calendar's events are the shell's, in
// ~/.config/redstaros/events.json (utilities/src/calendarmodel.vala, EventStore): a list of { Id, Date, Time, Title, Notified }.
// Only a course's own events are touched; the rest are written back as they were.
namespace Lessons {

namespace Dates {
    /// A real day written YYYY-MM-DD, or null.
    public DateTime? parse (string text) {
        var t = text.strip ();
        if (t.length != 10 || t[4] != '-' || t[7] != '-') return null;
        for (int i = 0; i < 10; i++) if (i != 4 && i != 7 && !t[i].isdigit ()) return null;
        int y = int.parse (t.substring (0, 4)), m = int.parse (t.substring (5, 2)), d = int.parse (t.substring (8, 2));
        if (y < 1 || !Date.valid_dmy ((DateDay) d, (DateMonth) m, (DateYear) y)) return null;
        return new DateTime.utc (y, m, d, 0, 0, 0);
    }

    /// "9:30" as Calendar keeps it, "09:30"; "" stays ""; null when it isn't a time.
    public string? time (string text) {
        var t = text.strip ();
        if (t == "") return "";
        var p = t.split (":");
        if (p.length != 2 || p[0].length < 1 || p[0].length > 2 || p[1].length != 2) return null;
        foreach (var x in p) for (int i = 0; i < x.length; i++) if (!x[i].isdigit ()) return null;
        int h = int.parse (p[0]), m = int.parse (p[1]);
        return h > 23 || m > 59 ? null : "%02d:%02d".printf (h, m);
    }

    /// Gives every session a day, `days` apart from the first's, in order; each takes the first's time and place if it
    /// has none of its own. False when the first has no day.
    public bool space_out (Course c, int days) {
        if (c.sessions.length == 0) return false;
        var first = c.sessions[0];
        var start = parse (first.date);
        if (start == null) return false;
        for (int i = 1; i < c.sessions.length; i++) {
            var s = c.sessions[i];
            s.date = start.add_days (days * i).format ("%Y-%m-%d");
            if (s.time == "") s.time = first.time;
            if (s.place.strip () == "") s.place = first.place;
        }
        return true;
    }

    public string calendar_file () {
        return Path.build_filename (Environment.get_user_config_dir (), "redstaros", "events.json");
    }

    /// Puts the dated sessions in Calendar in place of the ones put there before; returns how many.
    public int to_calendar (Course c, string path) throws Error {
        Json.Node root;
        if (FileUtils.test (path, FileTest.EXISTS)) {
            var parser = new Json.Parser ();
            parser.load_from_file (path);
            var r = parser.get_root ();
            // never write over what can't be read
            if (r == null || r.get_node_type () != Json.NodeType.ARRAY) throw new CourseError.FORMAT ("Calendar's events can't be read, so they were left as they are");
            root = r.copy ();
        } else {
            root = new Json.Node (Json.NodeType.ARRAY);
            root.set_array (new Json.Array ());
        }
        var ours = "lesson-" + c.id + "-";
        var kept = new Json.Array ();
        var before = new HashTable<string, Json.Object> (str_hash, str_equal);
        foreach (var n in root.get_array ().get_elements ()) {
            if (n.get_node_type () == Json.NodeType.OBJECT) {
                var o = n.get_object ();
                var id = o.has_member ("Id") && o.get_member ("Id").get_value_type () == typeof (string) ? o.get_string_member ("Id") : "";
                if (id.has_prefix (ours)) { before.insert (id, o); continue; }
            }
            kept.add_element (n.copy ());
        }
        int count = 0;
        for (int i = 0; i < c.sessions.length; i++) {
            var s = c.sessions[i];
            if (parse (s.date) == null) continue;
            var o = new Json.Object ();
            o.set_string_member ("Id", ours + s.id);
            o.set_string_member ("Date", s.date);
            o.set_string_member ("Time", s.time);
            o.set_string_member ("Title", "%s: %s".printf (c.name, Course.session_name (s, i)));
            // one that hasn't moved isn't reminded of twice
            var old = before.lookup (ours + s.id);
            bool same = old != null && old.get_string_member_with_default ("Date", "") == s.date && old.get_string_member_with_default ("Time", "") == s.time;
            o.set_boolean_member ("Notified", same && old.get_boolean_member_with_default ("Notified", false));
            kept.add_object_element (o);
            count++;
        }
        var all = new Json.Node (Json.NodeType.ARRAY);
        all.set_array (kept);
        var g = new Json.Generator ();
        g.root = all;
        DirUtils.create_with_parents (Path.get_dirname (path), 0700);
        FileUtils.set_contents (path, g.to_data (null));
        return count;
    }
}

}
