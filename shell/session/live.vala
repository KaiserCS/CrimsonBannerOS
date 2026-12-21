// SPDX-License-Identifier: GPL-3.0-or-later
// What Start's live tiles say, from what's already on this computer: the calendar's events (events.json, which the
// sidebar and Calendar keep), the newest note (Notes keeps each as a .txt file), Weather's last forecast (it keeps one
// per place, so nothing is fetched here), the memory in use, the home folder's free space, the newest screenshot,
// photo, recording and voice memo, and the documents opened lately. Without GTK, so the tests can check it.
namespace Session {

namespace Live {
    /// The calendar tile: { a heading (Today, Tomorrow, a weekday or a date), the next event, the one after }. With
    /// nothing coming, the day and the date, and "Nothing planned". Times on a 12-hour clock unless clock_24h.
    /// With <holidays>, the coming two months' holidays (holidays.vala) count as events.
    public string[] agenda (string events_json, DateTime now, bool clock_24h = false, bool holidays = false,
                            out DateTime? page = null) {
        page = now;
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
        // The pad shows the date of the event, even when its heading just says "Tomorrow".
        page = new DateTime.from_iso8601 (first.date + "T12:00:00Z", null);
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

    /// The newest note in <dir> (Notes' .txt files): its first non-empty lines, at most <max> characters; or null.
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
            if (words.len > 0) words.append ("\n");
            words.append (t);
            if (words.str.char_count () > max) break;
        }
        var s = words.str;
        if (s == "") return null;
        if (s.char_count () > max) s = s.substring (0, s.index_of_nth_char (max - 1)).strip () + "…";
        return s;
    }

    // The pin's live flag defaults to true even for stationary applications.
    private const string[] OBJECTS = { "crimson-news", "studio", "calendar", "files", "writer", "sheets", "slides", "taskmgr", "disks",
                                       "cdplayer", "voicememos", "recorder", "imageviewer", "camera", "screenshot" };

    public bool has_object (string id) { return id in OBJECTS; }

    /// Small tiles keep private previews off the board. Only the two system
    /// instruments need a reading at this size. Calendar draws today's date.
    public bool needs_data (Tile tile, string id) {
        if (!tile.live || id == "studio") return false;
        if (tile.size == TileSize.SMALL) return id == "taskmgr" || id == "disks";
        return has_object (id) || id == "notes" || id == "crimson-weather";
    }

    /// What a live tile shows: a line above (the kicker), a heading, a line or a paragraph under it, a bar (0–1, or
    /// -1 for none), and a picture filling the tile (a file's path, or null).
    public class Face : Object {
        public string kicker = "";
        public string big = "";
        public string small = "";
        public int unread;                 // News
        public double progress = -1;
        public string? picture = null;
        public DateTime? page = null;      // Calendar's page
        public bool paused = false;        // Music's transport indicator
        /// Weather's: the sky it shows (a CSS class, "sky-rain-night"), drawn behind the words; "" for none.
        public string sky = "";
        public int code = -1;               // the WMO weather code
        public bool night = false;
        /// Weather's: the coming hours, for a large tile ("3 PM", "4°", their codes, whether it's night then).
        public string[] hours = {};
        public string[] hour_temps = {};
        public int[] hour_codes = {};
        public bool[] hour_nights = {};

        public Face (string kicker, string big = "", string small = "") { this.kicker = kicker; this.big = big; this.small = small; }
    }

    // News keeps plain summaries alongside the original HTML. Only the former
    // belong on Start. Follow the reader's date order, including undated posts.
    public Face? news (string path) {
        var parser = new Json.Parser ();
        try { parser.load_from_file (path); } catch (Error e) { return null; }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return null;
        var store = root.get_object ();
        if (store.get_int_member_with_default ("version", 0) != 1) return null;
        var feeds = news_array (store, "feeds");
        if (feeds == null || feeds.get_length () == 0) return null;
        var face = new Face ("", "All caught up");
        int64 newest = 0;
        foreach (var node in feeds.get_elements ()) {
            if (node.get_node_type () != Json.NodeType.OBJECT) continue;
            var feed = node.get_object ();
            var articles = news_array (feed, "articles");
            if (articles == null) continue;
            foreach (var item in articles.get_elements ()) {
                if (item.get_node_type () != Json.NodeType.OBJECT) continue;
                var article = item.get_object ();
                if (article.get_boolean_member_with_default ("read", false)) continue;
                int64 date = article.get_int_member_with_default ("published", 0);
                if (date <= 0) date = article.get_int_member_with_default ("found", 0);
                if (++face.unread > 1 && date <= newest) continue;
                newest = date;
                face.kicker = feed.get_string_member_with_default ("title", "").strip ();
                face.big = article.get_string_member_with_default ("title", "").strip ();
                if (face.big == "") face.big = "Untitled article";
                face.small = article.get_string_member_with_default ("summary", "").strip ();
            }
        }
        return face;
    }

    private unowned Json.Array? news_array (Json.Object obj, string key) {
        unowned var node = obj.get_member (key);
        return node != null && node.get_node_type () == Json.NodeType.ARRAY ? node.get_array () : null;
    }

    public delegate bool NameFilter (string name);

    /// The newest file in <dir> (not in its folders) whose name <wanted> accepts, or null; its time in <when>.
    public string? newest_in (string dir, NameFilter wanted, out int64 when) {
        string? newest = null;
        when = 0;
        try {
            var d = Dir.open (dir);
            string? name;
            while ((name = d.read_name ()) != null) {
                if (name.has_prefix (".") || !wanted (name)) continue;
                var path = Path.build_filename (dir, name);
                Posix.Stat st;
                if (Posix.stat (path, out st) != 0 || !Posix.S_ISREG (st.st_mode)) continue;
                int64 m = (int64) st.st_mtime;
                if (newest == null || m > when || (m == when && strcmp (path, newest) > 0)) { newest = path; when = m; }
            }
        } catch (FileError e) { return null; }
        return newest;
    }

    /// Whether <name> ends with one of <suffixes>, in any case.
    public bool ends_with (string name, string[] suffixes) {
        var n = name.down ();
        foreach (var s in suffixes) if (n.has_suffix (s)) return true;
        return false;
    }

    /// A file's name without its last extension: "Memo 2026-12-02 19-04-05.ogg" → "Memo 2026-12-02 19-04-05".
    public string bare_name (string path) {
        var b = Path.get_basename (path);
        var dot = b.last_index_of_char ('.');
        return dot > 0 ? b.substring (0, dot) : b;
    }

    /// The newest file a capture app made, as a tile: what it is, its name, how long ago; or null when there's none.
    /// With <picture>, the file is the tile's picture.
    public Face? newest_capture (string kicker, string dir, string[] suffixes, int64 now, bool picture = false) {
        int64 when;
        var path = newest_in (dir, (n) => ends_with (n, suffixes), out when);
        if (path == null) return null;
        var f = new Face (kicker, bare_name (path), Recent.ago (when, now));
        if (picture) f.picture = path;
        return f;
    }

    /// The document opened most lately (of <recent>, newest first) whose name ends with one of <suffixes>, or null:
    /// its name without the extension, and when. With <picture>, the file is the tile's picture.
    public Face? latest_document (RecentFile[] recent, string[] suffixes, int64 now, string kicker = "Last opened",
                                  bool picture = false, uint turn = 0) {
        // Keep the rotation short and always start with the most recent item.
        RecentFile[] matches = {};
        foreach (var r in recent) {
            if (suffixes.length > 0 && (r.folder || !ends_with (r.path, suffixes))) continue;
            matches += r;
            if (matches.length == 3) break;
        }
        if (matches.length == 0) return null;
        var index = turn % matches.length;
        var item = matches[index];
        if (index != 0 && kicker == "Last opened") kicker = "Recently opened";
        if (index != 0 && kicker == "Last viewed") kicker = "Recently viewed";
        var f = new Face (kicker, suffixes.length == 0 ? item.name : bare_name (item.name), Recent.ago (item.when, now));
        if (picture) f.picture = item.path;
        return f;
    }

    /// The memory in use, from /proc/meminfo's lines (what MemAvailable doesn't leave): "26% in use", "4.2 GB of
    /// 15.5 GB", and the share in use as the bar.
    public Face? memory (string meminfo) {
        int64 total = -1, available = -1;
        foreach (var line in meminfo.split ("\n")) {
            var parts = line.split (":", 2);
            if (parts.length != 2) continue;
            var kb = int64.parse (parts[1].strip ().split (" ")[0]);
            if (parts[0] == "MemTotal") total = kb;
            else if (parts[0] == "MemAvailable") available = kb;
        }
        if (total <= 0 || available < 0 || available > total) return null;
        var used = total - available;
        var f = new Face ("Memory", "%d%% in use".printf ((int) Math.round (100.0 * used / total)),
                          "%s of %s".printf (format_size (used * 1024), format_size (total * 1024)));
        f.progress = (double) used / total;
        return f;
    }

    /// A drive's free space: "120.5 GB", "free of 500.1 GB", and the share in use as the bar.
    public Face? free_space (string kicker, uint64 free, uint64 size) {
        if (size == 0 || free > size) return null;
        var f = new Face (kicker, format_size (free), "free of " + format_size (size));
        f.progress = (double) (size - free) / size;
        return f;
    }

    /// Weather's last forecast (crimson-weather keeps one per place in <cache_dir>, apps/weather/README.md "Files"):
    /// the place shown last (<settings_json>'s "Shown"), else the one fetched most lately. The place, the temperature
    /// at <now>, the conditions and today's high and low ("Light rain, 7° / −1°"). Degrees as Weather shows them: its "Temperature" setting,
    /// else <locale>'s (Weather.Units.for_locale). Null with no forecast, or
    /// one too old to say anything about today. Nothing is fetched.
    public Face? weather (string cache_dir, string? settings_json, int64 now, string? locale, bool clock_24h = false) {
        string? shown = null, unit = null;
        if (settings_json != null) {
            try {
                var p = new Json.Parser ();
                p.load_from_data (settings_json);
                var root = p.get_root ();
                if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
                    var o = root.get_object ();
                    shown = o.get_string_member_with_default ("Shown", "");
                    unit = o.get_string_member_with_default ("Temperature", "");
                }
            } catch (Error e) { }
        }
        string? path = null;
        if (shown != null && shown != "" && !("/" in shown)) {
            path = Path.build_filename (cache_dir, "forecast-" + shown + ".json");
            if (!FileUtils.test (path, FileTest.IS_REGULAR)) path = null;
        }
        if (path == null) {
            int64 when = 0;
            path = newest_in (cache_dir, (n) => n.has_prefix ("forecast-") && n.has_suffix (".json"), out when);
        }
        if (path == null) return null;
        var units = Weather.Units.for_locale (locale);
        if (unit == "fahrenheit") units.temp = Weather.TempUnit.FAHRENHEIT;
        else if (unit == "celsius") units.temp = Weather.TempUnit.CELSIUS;
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return null;
            var o = root.get_object ();
            var fetched = o.get_int_member_with_default ("Fetched", 0);
            if (!o.has_member ("Forecast") || o.get_member ("Forecast").get_node_type () != Json.NodeType.OBJECT) return null;
            var fc = o.get_object_member ("Forecast");
            string place = "Weather";
            if (o.has_member ("Place") && o.get_member ("Place").get_node_type () == Json.NodeType.OBJECT)
                place = o.get_object_member ("Place").get_string_member_with_default ("Name", "Weather");
            // today: the last day that began by now, and not over
            var daily = section (fc, "daily");
            int day = daily != null ? at_or_before (daily, now, 86400) : -1;
            if (day < 0) return null;
            double high = number (daily, "temperature_2m_max", day), low = number (daily, "temperature_2m_min", day);
            // now: the server's "current" while it's fresh, else the hour we're in
            double temp = double.NAN;
            int code = -1;
            bool night = false;
            var current = section (fc, "current");
            if (current != null && now - fetched < 3600 && now >= fetched) {
                temp = current.has_member ("temperature_2m") ? current.get_double_member ("temperature_2m") : double.NAN;
                code = current.has_member ("weather_code") ? (int) current.get_int_member ("weather_code") : -1;
                night = current.has_member ("is_day") && current.get_int_member ("is_day") == 0;
            } else {
                var hourly = section (fc, "hourly");
                int h = hourly != null ? at_or_before (hourly, now, 3600) : -1;
                if (h >= 0) {
                    temp = number (hourly, "temperature_2m", h);
                    code = (int) number (hourly, "weather_code", h, -1);
                    night = number (hourly, "is_day", h, 1) == 0;
                }
            }
            if (code < 0) code = (int) number (daily, "weather_code", day, -1);
            var words = code >= 0 ? Weather.Conditions.words (code) : "";
            if (words == "No description") words = "";
            var f = new Face (place, !temp.is_nan () ? units.temperature (temp) : "", words);
            if (!high.is_nan () && !low.is_nan ()) {
                var range = "%s / %s".printf (units.temperature (high), units.temperature (low));
                f.small = f.small != "" ? f.small + ", " + range : range;
            }
            if (f.big == "" && f.small == "") return null;
            f.code = code;
            f.night = night;
            f.sky = sky_class (code, night);
            coming_hours (f, fc, now, units, clock_24h);
            return f;
        } catch (Error e) { return null; }
    }

    /// The four hours after the one we're in, from the forecast's "hourly", named on the place's own clock (its
    /// "utc_offset_seconds"); fewer when the forecast ends sooner.
    private void coming_hours (Face f, Json.Object fc, int64 now, Weather.Units units, bool clock_24h) {
        var hourly = section (fc, "hourly");
        if (hourly == null || !hourly.has_member ("time") || hourly.get_member ("time").get_node_type () != Json.NodeType.ARRAY) return;
        var offset = fc.has_member ("utc_offset_seconds") ? fc.get_int_member ("utc_offset_seconds") : 0;
        var times = hourly.get_array_member ("time");
        string[] hours = {}, temps = {};
        int[] codes = {};
        bool[] nights = {};
        for (uint i = 0; i < times.get_length () && hours.length < 4; i++) {
            var t = (int64) number (hourly, "time", (int) i);
            var temp = number (hourly, "temperature_2m", (int) i);
            if (t <= now || temp.is_nan ()) continue;
            var hour = new DateTime.from_unix_utc (t + offset).get_hour ();
            hours += clock_24h ? "%02d:00".printf (hour) : "%d %s".printf (hour % 12 == 0 ? 12 : hour % 12, hour < 12 ? "AM" : "PM");
            temps += units.temperature (temp);
            codes += (int) number (hourly, "weather_code", (int) i, -1);
            nights += number (hourly, "is_day", (int) i, 1) == 0;
        }
        f.hours = hours;
        f.hour_temps = temps;
        f.hour_codes = codes;
        f.hour_nights = nights;
    }

    /// The Weather tile's sky for a WMO code, by day or night: "sky-clear-day", "sky-rain-night"; "" when unknown.
    /// Clouds, rain, snow and the rest share a few looks (look.vala has one for each).
    public string sky_class (int code, bool night) {
        string kind;
        switch (Weather.Conditions.sky (code)) {
            case Weather.Sky.CLEAR: kind = "clear"; break;
            case Weather.Sky.FEW_CLOUDS: case Weather.Sky.PARTLY_CLOUDY: kind = "cloudy"; break;
            case Weather.Sky.OVERCAST: kind = "overcast"; break;
            case Weather.Sky.FOG: kind = "fog"; break;
            case Weather.Sky.DRIZZLE: case Weather.Sky.RAIN: case Weather.Sky.SHOWERS: kind = "rain"; break;
            case Weather.Sky.FREEZING: case Weather.Sky.SNOW: case Weather.Sky.SNOW_SHOWERS: kind = "snow"; break;
            case Weather.Sky.STORM: kind = "storm"; break;
            default: return "";
        }
        return "sky-%s-%s".printf (kind, night ? "night" : "day");
    }

    private Json.Object? section (Json.Object fc, string name) {
        if (!fc.has_member (name) || fc.get_member (name).get_node_type () != Json.NodeType.OBJECT) return null;
        return fc.get_object_member (name);
    }

    /// The index of the last of <o>'s "time"s (Unix seconds) at or before <now>, when <now> is within <length> of it.
    private int at_or_before (Json.Object o, int64 now, int64 length) {
        if (!o.has_member ("time") || o.get_member ("time").get_node_type () != Json.NodeType.ARRAY) return -1;
        var times = o.get_array_member ("time");
        int found = -1;
        for (uint i = 0; i < times.get_length (); i++) {
            var n = times.get_element (i);
            if (n.get_value_type () != typeof (int64) && n.get_value_type () != typeof (double)) continue;
            int64 t = n.get_value_type () == typeof (int64) ? n.get_int () : (int64) n.get_double ();
            if (t <= now) found = (int) i;
        }
        if (found < 0) return -1;
        var n = times.get_element (found);
        int64 t = n.get_value_type () == typeof (int64) ? n.get_int () : (int64) n.get_double ();
        return now - t < length ? found : -1;
    }

    private double number (Json.Object o, string member, int i, double otherwise = double.NAN) {
        if (!o.has_member (member) || o.get_member (member).get_node_type () != Json.NodeType.ARRAY) return otherwise;
        var a = o.get_array_member (member);
        if (i < 0 || i >= a.get_length ()) return otherwise;
        var n = a.get_element (i);
        if (n.get_node_type () != Json.NodeType.VALUE) return otherwise;
        if (n.get_value_type () == typeof (int64)) return (double) n.get_int ();
        if (n.get_value_type () == typeof (double)) return n.get_double ();
        return otherwise;
    }
}

}
