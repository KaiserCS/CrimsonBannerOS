// SPDX-License-Identifier: GPL-3.0-or-later
// What Start's Home shows under Recent: the programs used lately that aren't already pinned, and the files and
// folders opened lately (GTK's recently-used list, which the programs themselves keep), newest first, with how long
// ago in words. Without GTK, so the tests can check it.
namespace Session {

/// A file or folder opened lately.
public class RecentFile : Object {
    public string path;
    public string name;
    public int64 when;                  // seconds since 1970
    public bool folder;

    public RecentFile (string path, string name, int64 when, bool folder = false) {
        this.path = path;
        this.name = name != "" ? name : Path.get_basename (path);
        this.when = when;
        this.folder = folder;
    }
}

namespace Recent {
    /// <list> without what's in <drop>, in its order, once each, at most <max>.
    public string[] without (string[] list, string[] drop, int max) {
        string[] r = {};
        foreach (var k in list) {
            if (r.length >= max) break;
            if (k in drop || k in r) continue;
            r += k;
        }
        return r;
    }

    /// How many of Start's tiles fit a row <width> wide: three to six, each at least 112 pixels.
    public int tile_columns (int width) {
        return int.max (3, int.min (6, width / 112));
    }

    /// The letter an app is listed under in All apps: its name's first, in capitals; "#" for a number or a sign.
    public string letter_of (string name) {
        var t = name.strip ();
        if (t == "") return "#";
        unichar c = t.get_char (0);
        if (!c.isalpha ()) return "#";
        return c.toupper ().to_string ();
    }

    /// Newest first, each path once (its newest).
    public RecentFile[] newest (RecentFile[] all) {
        var sorted = new GenericArray<RecentFile> ();
        foreach (var f in all) sorted.add (f);
        sorted.sort_with_data ((a, b) => a.when < b.when ? 1 : a.when > b.when ? -1 : strcmp (a.name, b.name));
        RecentFile[] r = {};
        var seen = new GenericSet<string> (str_hash, str_equal);
        var data = sorted.data;
        foreach (var f in data) {
            if (seen.contains (f.path)) continue;
            seen.add (f.path);
            r += f;
        }
        return r;
    }

    /// How long ago, in words: "just now", "5 min ago", "3 h ago" (today), "yesterday", the weekday within the
    /// week, else the date.
    public string ago (int64 when, int64 now) {
        int64 d = now - when;
        if (d < 60) return "just now";
        if (d < 3600) return "%d min ago".printf ((int) (d / 60));
        var then = new DateTime.from_unix_local (when);
        var today = new DateTime.from_unix_local (now);
        int days = day_number (today) - day_number (then);
        if (days <= 0) return "%d h ago".printf ((int) (d / 3600));
        if (days == 1) return "yesterday";
        if (days < 7) return then.format ("%A");
        if (then.get_year () == today.get_year ()) return then.format ("%-d %b");
        return then.format ("%-d %b %Y");
    }

    private int day_number (DateTime t) {
        var d = Date ();
        d.set_dmy ((DateDay) t.get_day_of_month (), (DateMonth) t.get_month (), (DateYear) t.get_year ());
        return (int) d.get_julian ();
    }
}

}
