// SPDX-License-Identifier: GPL-3.0-or-later
// What Start's live tiles say, from what's already on this computer: the calendar's events (events.json, which the
// sidebar and Calendar keep), the newest note (Notes keeps each as a .txt file). Without GTK, so the tests can check it.
namespace Session {

namespace Live {
    /// The calendar tile: { a heading (Today, Tomorrow, a weekday or a date), the next event, the one after }. With
    /// nothing coming, the day and the date, and "Nothing planned". Times on a 12-hour clock unless clock_24h.
    /// With <holidays>, the coming two months' holidays (holidays.vala) count as events.
    public string[] agenda (string events_json, DateTime now, bool clock_24h = false, bool holidays = false) {
        var upcoming = new GenericArray<Event> ();
        var today = now.format ("%Y-%m-%d");
        var clock = now.format ("%H:%M");
        try {
            var p = new Json.Parser ();
            p.load_from_data (events_json);
            var root = p.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.ARRAY)
                root.get_array ().foreach_element ((a, i, n) => {
                    if (n.get_node_type () != Json.NodeType.OBJECT) return;
                    var o = n.get_object ();
                    var date = o.get_string_member_with_default ("Date", "");
                    var time = o.get_string_member_with_default ("Time", "");
                    var title = o.get_string_member_with_default ("Title", "");
                    if (date.length != 10 || title.strip () == "") return;
                    if (date < today || (date == today && time != "" && time < clock)) return;
                    upcoming.add (new Event (date, time, title.strip ()));
                });
        } catch (Error e) { }
        for (int d = 0; holidays && d < 61; d++) {
            var date = now.add_days (d).format ("%Y-%m-%d");
            var name = Holidays.on (date);
            if (name != null) upcoming.add (new Event (date, "", name));
        }
        upcoming.sort ((a, b) => a.date != b.date ? strcmp (a.date, b.date) : strcmp (a.time, b.time));
        if (upcoming.length == 0) return { now.format ("%A"), Session.Live.long_date (now).split (", ", 2)[1], "Nothing planned" };
        var first = upcoming[0];
        string next = "";
        if (upcoming.length > 1) {
            var second = upcoming[1];
            next = second.line (clock_24h);
            if (second.date != first.date) next = day_word (second.date, now) + " " + next;
        }
        return { day_word (first.date, now), first.line (clock_24h), next };
    }

    private class Event {
        public string date;
        public string time;
        public string title;

        public Event (string date, string time, string title) { this.date = date; this.time = time; this.title = title; }

        public string line (bool clock_24h) {
            if (time == "") return title;
            return (clock_24h ? time : twelve_hour (time)) + " " + title;
        }
    }

    /// Calendar's reminders that are due (the C# shell's CalendarStore.TakeDueReminders): events with a time, not yet
    /// told, that came within the last ten minutes. They are marked told in the file; what to say for each.
    public string[] take_due (string path, DateTime now, bool clock_24h) {
        string[] due = {};
        Json.Parser p = new Json.Parser ();
        try { p.load_from_file (path); } catch (Error e) { return due; }
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.ARRAY) return due;
        foreach (var n in root.get_array ().get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var e = n.get_object ();
            var date = e.get_string_member_with_default ("Date", "");
            var time = e.get_string_member_with_default ("Time", "");
            if (time == "" || e.get_boolean_member_with_default ("Notified", false) || date.length != 10 || time.length != 5) continue;
            var when = new DateTime.local (int.parse (date[0:4]), int.parse (date[5:7]), int.parse (date[8:10]),
                                           int.parse (time[0:2]), int.parse (time[3:5]), 0);
            if (when == null) continue;
            var since = now.difference (when);
            if (since < 0 || since >= 10 * TimeSpan.MINUTE) continue;
            e.set_boolean_member ("Notified", true);
            due += (clock_24h ? time : twelve_hour (time)) + "  " + e.get_string_member_with_default ("Title", "");
        }
        if (due.length > 0) {
            var g = new Json.Generator ();
            g.set_root (root);
            try { g.to_file (path); } catch (Error e) { }
        }
        return due;
    }

    /// "18:00" → "6:00 PM" (as the sidebar's calendar shows it); anything else as it is.
    public string twelve_hour (string hhmm) {
        if (hhmm.length != 5 || hhmm[2] != ':') return hhmm;
        int h = int.parse (hhmm.substring (0, 2)), m = int.parse (hhmm.substring (3, 2));
        return "%d:%02d %s".printf (h % 12 == 0 ? 12 : h % 12, m, h < 12 ? "AM" : "PM");
    }

    /// A day written out: "Thursday, the 10th of December" (with the year: "… December 2026").
    public string long_date (DateTime d, bool year = false) {
        int n = d.get_day_of_month ();
        string th = n % 100 >= 11 && n % 100 <= 13 ? "th" : n % 10 == 1 ? "st" : n % 10 == 2 ? "nd" : n % 10 == 3 ? "rd" : "th";
        return "%s, the %d%s of %s%s".printf (d.format ("%A"), n, th, d.format ("%B"), year ? d.format (" %Y") : "");
    }

    /// "Today", "Tomorrow", a weekday within the week, else the date.
    public string day_word (string date, DateTime now) {
        var parts = date.split ("-");
        if (parts.length != 3) return date;
        var then = new DateTime.local (int.parse (parts[0]), int.parse (parts[1]), int.parse (parts[2]), 0, 0, 0);
        var midnight = new DateTime.local (now.get_year (), now.get_month (), now.get_day_of_month (), 0, 0, 0);
        int days = (int) ((then.to_unix () - midnight.to_unix () + 43200) / 86400);
        if (days == 0) return "Today";
        if (days == 1) return "Tomorrow";
        if (days > 1 && days < 7) return then.format ("%A");
        return then.format ("%-d %b");
    }

    /// The newest note in <dir> (Notes' .txt files): its first lines, joined, at most <max> characters; or null.
    public string? latest_note (string dir, int max = 120) {
        string? newest = null;
        int64 best = 0;
        try {
            var d = Dir.open (dir);
            string? name;
            while ((name = d.read_name ()) != null) {
                if (!name.has_suffix (".txt")) continue;
                var path = Path.build_filename (dir, name);
                Posix.Stat st;
                if (Posix.stat (path, out st) != 0) continue;
                int64 m = (int64) st.st_mtime;
                if (newest == null || m > best) { newest = path; best = m; }
            }
        } catch (FileError e) { return null; }
        if (newest == null) return null;
        string text;
        try { FileUtils.get_contents (newest, out text); } catch (FileError e) { return null; }
        var words = new StringBuilder ();
        foreach (var l in text.split ("\n")) {
            var t = l.strip ();
            if (t == "") continue;
            if (words.len > 0) words.append (" ");
            words.append (t);
            if (words.len >= max) break;
        }
        var s = words.str;
        if (s == "") return null;
        if (s.char_count () > max) s = s.substring (0, s.index_of_nth_char (max - 1)).strip () + "…";
        return s;
    }
}

}
