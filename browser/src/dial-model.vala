// SPDX-License-Identifier: GPL-3.0-or-later
// Which tabs were open when: a week of it, in a file on this computer that only the person can read. No window and no WebKit here.
namespace Online {

public class DialPage : Object {
    public string url;
    public string title;
    public DialPage (string url, string title) { this.url = url; this.title = title; }
}

/// The tabs as they were from this time to the next one's.
public class Moment : Object {
    public int64 at;
    public GenericArray<DialPage> pages = new GenericArray<DialPage> ();
    public Moment (int64 at) { this.at = at; }
    public bool same (Moment other) {
        if (pages.length != other.pages.length) return false;
        for (int i = 0; i < pages.length; i++) if (pages[i].url != other.pages[i].url) return false;
        return true;
    }
}

/// The file has each page once, and the moments as a time and the pages' places in that list:
/// {"Format": 1, "Pages": [[address, title]…], "Moments": [[time, 0, 1]…]}
public class DialRecord : Object {
    public const int64 WEEK = 7 * 86400;
    private const int MOST = 2000;
    private const int LONGEST = 4096;       // an address longer than this is a page written into itself
    /// Moments were taken out, or read again: a place in the list isn't what it was.
    public signal void shifted ();
    public string file { get; construct; }
    public GenericArray<Moment> moments = new GenericArray<Moment> ();      // the oldest first
    private HashTable<string, DialPage> known = new HashTable<string, DialPage> (str_hash, str_equal);
    private string stamp = "";
    private bool unsaved;

    public DialRecord (string file) { Object (file: file); }

    /// The file as it is, when something else (Settings, clearing history) has changed it since; and nothing older than a week.
    public void refresh (int64 now) {
        if (stamp_now () != stamp) { load (); shifted (); }
        int old = moments.length;
        while (moments.length > 0 && moments[moments.length - 1].at > now + 60) moments.remove_index (moments.length - 1);      // the clock was wrong
        int first = 0;
        while (first < moments.length && (moments[first].at < now - WEEK || moments.length - first > MOST)) first++;
        if (first > 0) moments.remove_range (0, first);
        if (moments.length != old) { unsaved = true; save (); shifted (); }
    }

    /// The tabs open now, first to last. The same as last time: only their names are brought up to date.
    public void note (int64 now, string[] urls, string[] titles) {
        refresh (now);
        var m = new Moment (now);
        for (int i = 0; i < urls.length; i++) {
            if (urls[i] == "" || urls[i].length > LONGEST) continue;
            name (urls[i], titles[i]);
            m.pages.add (page (urls[i], titles[i]));
        }
        if (m.pages.length == 0 || (moments.length > 0 && moments[moments.length - 1].same (m))) return;
        moments.add (m);
        unsaved = true;
        save ();
    }

    /// A page said what it's called. Written down with the next change.
    public void name (string url, string title) {
        var p = known[url];
        if (p == null || title == "" || p.title == title) return;
        p.title = title;
        unsaved = true;
    }

    private DialPage page (string url, string title) {
        var p = known[url];
        if (p == null) known[url] = p = new DialPage (url, title);
        return p;
    }

    public void clear () {
        moments = new GenericArray<Moment> ();
        known.remove_all ();
        FileUtils.unlink (file);
        stamp = stamp_now ();
        unsaved = false;
        shifted ();
    }

    /// Takes one page out of every moment.
    public void forget (string url) {
        if (known[url] == null) return;
        known.remove (url);
        for (int i = moments.length - 1; i >= 0; i--) {
            var pages = moments[i].pages;
            for (int k = pages.length - 1; k >= 0; k--) if (pages[k].url == url) { pages.remove_index (k); unsaved = true; }
            if (pages.length == 0) moments.remove_index (i);
        }
        save ();
        shifted ();
    }

    // ── the days ──

    /// The first and last moments of the day that moment `i` is in.
    public void day_of (int i, out int first, out int last) {
        first = last = i;
        var day = day_start (moments[i].at);
        while (first > 0 && day_start (moments[first - 1].at) == day) first--;
        while (last < moments.length - 1 && day_start (moments[last + 1].at) == day) last++;
    }

    /// Where that day's scale starts and ends: on the hour before the first, and now, or the hour after the last.
    public void span (int i, int64 now, out int64 from, out int64 to) {
        int first, last;
        day_of (i, out first, out last);
        from = hour_start (moments[first].at);
        bool today = day_start (moments[i].at) == day_start (now);
        to = today ? int64.max (now, moments[last].at) : hour_start (moments[last].at) + 3600;
        to = int64.max (to, from + 3600);
    }

    /// The moment in force at `when`, in the day of moment `i`; the day's first, before it.
    public int moment_at (int64 when, int i) {
        int first, last;
        day_of (i, out first, out last);
        while (last > first && moments[last].at > when) last--;
        return last;
    }

    public static int64 day_start (int64 t) {
        var d = new DateTime.from_unix_local (t);
        return new DateTime.local (d.get_year (), d.get_month (), d.get_day_of_month (), 0, 0, 0).to_unix ();
    }

    public static int64 hour_start (int64 t) {
        var d = new DateTime.from_unix_local (t);
        return t - d.get_minute () * 60 - d.get_second ();
    }

    public static string clock (int64 t, bool clock24) { return new DateTime.from_unix_local (t).format (clock24 ? "%H:%M" : "%-l:%M %p"); }

    /// "This morning", "Yesterday evening", "Monday afternoon".
    public static string part_of_day (int64 t, int64 now) {
        var d = new DateTime.from_unix_local (t);
        int h = d.get_hour ();
        string part = h < 5 ? "night" : h < 12 ? "morning" : h < 18 ? "afternoon" : "evening";
        var today = new DateTime.from_unix_local (now);
        if (day_start (t) == day_start (now)) return h < 5 ? "Early today" : "This " + part;
        if (day_start (t) == day_start (today.add_days (-1).to_unix ())) return h < 5 ? "Early yesterday" : "Yesterday " + part;
        return h < 5 ? "Early " + d.format ("%A") : d.format ("%A ") + part;
    }

    // ── the file ──

    private string stamp_now () {
        Posix.Stat s = {};
        if (Posix.stat (file, out s) != 0) return "";
        return "%llu %lld %ld %lld".printf ((uint64) s.st_ino, (int64) s.st_mtim.tv_sec, s.st_mtim.tv_nsec, (int64) s.st_size);
    }

    private void load () {
        moments = new GenericArray<Moment> ();
        known.remove_all ();
        unsaved = false;
        stamp = stamp_now ();
        var p = new Json.Parser ();
        try { p.load_from_file (file); } catch (Error e) { return; }
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
        var pages = new GenericArray<DialPage> ();
        foreach (var n in list (root.get_object (), "Pages")) {
            var two = n.get_node_type () == Json.NodeType.ARRAY ? n.get_array () : null;
            var url = two != null ? text (two, 0) : "";
            pages.add (page (url, two != null ? text (two, 1) : ""));       // one that isn't right keeps its place, and is left out below
        }
        foreach (var n in list (root.get_object (), "Moments")) {
            var a = n.get_node_type () == Json.NodeType.ARRAY ? n.get_array () : null;
            if (a == null || a.get_length () < 2) continue;
            var m = new Moment (number (a, 0));
            for (uint i = 1; i < a.get_length (); i++) {
                int64 at = number (a, i);
                if (at >= 0 && at < pages.length && pages[(int) at].url != "") m.pages.add (pages[(int) at]);
            }
            if (m.at > 0 && m.pages.length > 0) moments.add (m);
        }
        moments.sort ((a, b) => a.at < b.at ? -1 : a.at > b.at ? 1 : 0);
    }

    public void save () {
        if (!unsaved) return;
        unsaved = false;
        if (stamp_now () != stamp) return;      // cleared from outside meanwhile: what's here isn't to be brought back
        if (moments.length == 0) { clear (); return; }
        // only the pages still in a moment
        var place = new HashTable<string, int> (str_hash, str_equal);
        var used = new HashTable<string, DialPage> (str_hash, str_equal);
        var pages = new Json.Builder ();
        var times = new Json.Builder ();
        pages.begin_array ();
        times.begin_array ();
        foreach (var m in moments) {
            times.begin_array ();
            times.add_int_value (m.at);
            foreach (var p in m.pages) {
                if (!(p.url in place)) {
                    place[p.url] = (int) place.size ();
                    used[p.url] = p;
                    pages.begin_array ();
                    pages.add_string_value (p.url);
                    pages.add_string_value (p.title);
                    pages.end_array ();
                }
                times.add_int_value (place[p.url]);
            }
            times.end_array ();
        }
        pages.end_array ();
        times.end_array ();
        known = used;
        var all = new Json.Object ();
        all.set_int_member ("Format", 1);
        all.set_member ("Pages", pages.get_root ());
        all.set_member ("Moments", times.get_root ());
        var root = new Json.Node (Json.NodeType.OBJECT);
        root.set_object (all);
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        try { FileUtils.set_contents_full (file, Json.to_string (root, false), -1, FileSetContentsFlags.CONSISTENT, 0600); }
        catch (Error e) { printerr ("online: couldn't remember the open tabs: %s\n", e.message); }
        stamp = stamp_now ();
    }

    private static List<unowned Json.Node> list (Json.Object o, string k) {
        var n = o.get_member (k);
        return n != null && n.get_node_type () == Json.NodeType.ARRAY ? n.get_array ().get_elements () : new List<unowned Json.Node> ();
    }
    private static string text (Json.Array a, uint i) {
        var n = i < a.get_length () ? a.get_element (i) : null;
        return n != null && n.get_value_type () == typeof (string) ? n.get_string () : "";
    }
    private static int64 number (Json.Array a, uint i) {
        var n = a.get_element (i);
        return n.get_value_type () == typeof (int64) ? n.get_int () : -1;
    }
}

}
