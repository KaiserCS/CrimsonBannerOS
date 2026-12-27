// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

// ── the calendar ──

/// One event, as the shell's CalendarStore keeps it: date yyyy-MM-dd, time HH:mm or "" (all day).
public class CalEvent : Object {
    public string id = "";
    public string date = "";
    public string time = "";
    public string title = "";
    public bool notified;
    public bool holiday;   // one of Holidays.on: shown, never saved, reminded of or deleted

    /// "09:30  Committee" or "All day  Committee".
    public string text () { return (time.length > 0 ? time : "All day") + "  " + title; }
}

/// A time as it's typed ("9:30", "14:05") as the calendar keeps it ("09:30"); "" stays "" (all day); null when it
/// isn't a time.
public string? parse_time (string text) {
    var t = text.strip ();
    if (t.length == 0) return "";
    var parts = t.split (":");
    if (parts.length != 2 || parts[0].length < 1 || parts[0].length > 2 || parts[1].length != 2) return null;
    foreach (var p in parts) for (int i = 0; i < p.length; i++) if (!p[i].isdigit ()) return null;
    int h = int.parse (parts[0]), m = int.parse (parts[1]);
    if (h > 23 || m > 59) return null;
    return "%02d:%02d".printf (h, m);
}

public string date_key (DateTime d) { return d.format ("%Y-%m-%d"); }

/// The events file. Read again before each change, since the shell writes to it too (it marks reminders shown).
public class EventStore : Object {
    public string file;
    public GenericArray<CalEvent> all = new GenericArray<CalEvent> ();
    /// Holidays (holidays.vala) shown with the events: on unless turned off in Calendar (calendar.conf, beside events.json).
    public bool holidays = true;

    public EventStore (string? file = null) {
        this.file = file ?? Path.build_filename (config_dir (), "events.json");
        load ();
    }

    string choices_file () { return Path.build_filename (Path.get_dirname (file), "calendar.conf"); }

    public void set_holidays (bool on) {
        holidays = on;
        var k = new KeyFile ();
        try { k.load_from_file (choices_file (), KeyFileFlags.KEEP_COMMENTS); } catch (Error e) { }
        k.set_boolean ("calendar", "holidays", on);
        try {
            DirUtils.create_with_parents (Path.get_dirname (file), 0700);
            k.save_to_file (choices_file ());
        } catch (Error e) { warning ("couldn't save the calendar's choices: %s", e.message); }
    }

    public void load () {
        all = new GenericArray<CalEvent> ();
        holidays = Holidays.shown (Path.get_dirname (file));
        try {
            var p = new Json.Parser ();
            p.load_from_file (file);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.ARRAY) return;
            root.get_array ().foreach_element ((a, i, n) => {
                if (n.get_node_type () != Json.NodeType.OBJECT) return;
                var o = n.get_object ();
                var e = new CalEvent ();
                e.id = o.has_member ("Id") ? o.get_string_member_with_default ("Id", "") : "";
                e.date = o.get_string_member_with_default ("Date", "");
                e.time = o.get_string_member_with_default ("Time", "");
                e.title = o.get_string_member_with_default ("Title", "");
                e.notified = o.get_boolean_member_with_default ("Notified", false);
                if (e.id.length == 0) e.id = Uuid.string_random ().replace ("-", "");
                all.add (e);
            });
        } catch (Error e) { }
    }

    public bool save () {
        var b = new Json.Builder ();
        b.begin_array ();
        foreach (var e in all) {
            b.begin_object ();
            b.set_member_name ("Id"); b.add_string_value (e.id);
            b.set_member_name ("Date"); b.add_string_value (e.date);
            b.set_member_name ("Time"); b.add_string_value (e.time);
            b.set_member_name ("Title"); b.add_string_value (e.title);
            b.set_member_name ("Notified"); b.add_boolean_value (e.notified);
            b.end_object ();
        }
        b.end_array ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        try {
            DirUtils.create_with_parents (Path.get_dirname (file), 0700);
            return FileUtils.set_contents (file, g.to_data (null));
        } catch (Error e) { warning ("couldn't save events: %s", e.message); return false; }
    }

    /// A day's events, all-day ones first, then by time.
    public CalEvent[] on (string date) {
        var day = new GenericArray<CalEvent> ();
        foreach (var e in all) if (e.date == date) day.add (e);
        day.sort ((a, b) => strcmp (a.time, b.time));
        var name = holidays ? Holidays.on (date) : null;
        if (name != null) {
            var h = new CalEvent ();
            h.date = date; h.title = name; h.holiday = true; h.notified = true;
            day.insert (0, h);
        }
        return day.data;
    }

    /// Whether a day has an event or a holiday on it.
    public bool busy (string date) {
        foreach (var e in all) if (e.date == date) return true;
        return holidays && Holidays.on (date) != null;
    }

    /// The days of a month (1–31) that have something on.
    public int[] busy_days (int year, int month) {
        var prefix = "%04d-%02d-".printf (year, month);
        int[] days = {};
        foreach (var e in all) if (e.date.has_prefix (prefix)) {
            int d = int.parse (e.date.substring (prefix.length));
            bool seen = false;
            foreach (var x in days) if (x == d) seen = true;
            if (!seen && d >= 1 && d <= 31) days += d;
        }
        if (!holidays) return days;
        int last = Date.get_days_in_month ((DateMonth) month, (DateYear) year);
        for (int d = 1; d <= last; d++) {
            if (Holidays.on (prefix + "%02d".printf (d)) == null) continue;
            bool seen = false;
            foreach (var x in days) if (x == d) seen = true;
            if (!seen) days += d;
        }
        return days;
    }

    public CalEvent add (string date, string time, string title) {
        load ();
        var e = new CalEvent ();
        e.id = Uuid.string_random ().replace ("-", "");
        e.date = date; e.time = time; e.title = title;
        all.add (e);
        save ();
        return e;
    }

    public void remove (string id) {
        if (id == "") return;      // a holiday
        load ();
        for (int i = 0; i < all.length; i++) if (all[i].id == id) { all.remove_index (i); break; }
        save ();
    }
}

}
