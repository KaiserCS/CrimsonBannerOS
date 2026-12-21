// SPDX-License-Identifier: GPL-3.0-or-later
// The Assistant page and taskbar handle these requests before contacting a model.
// Only the user's words arrive here. App data and generated answers are never commands.
namespace Models.Assistant {
    public string command_text (string words) {
        var text = normalise (words);
        foreach (var prefix in new string[] { "can you ", "could you ", "would you " })
            if (text.has_prefix (prefix)) { text = text.substring (prefix.length); break; }
        if (text.has_prefix ("please ")) text = text.substring (7);
        if (text.has_suffix (" please")) text = text.substring (0, text.length - 7).strip ();
        if (text.has_suffix (",")) text = text.substring (0, text.length - 1);

        return text;
    }

    // “Read me the latest”, “are there any”, “what’s in the”: ways to ask for headlines or alerts, or none at all.
    private const string ASKING = "^((read|tell|give|show|get|check)( out)?( me| us)?( out)?( about| for)? |"
        + "(what's|what is|what are|is there|are there)( in| on)? )?"
        + "((the|any|my|some|today's|latest|top|new|newest|recent|current|active|local) )*";

    public string? desktop_reply (string words, DateTime now) {
        var text = command_text (words);
        foreach (var verb in new string[] { "open up ", "open ", "launch ", "start " }) {
            if (!text.has_prefix (verb)) continue;
            var name = text.substring (verb.length).strip ();
            var app = find_app (name);
            if (app == null && !app_like (name)) break;
            if (app == null) return "I couldn’t match one installed app. Try the full name shown in Start.";
            try {
                if (app.launch (null, null)) return "Opened %s.".printf (app.get_name ());
            } catch (Error e) {}
            return "Couldn’t open %s. Check that it’s installed.".printf (app.get_name ());
        }

        var config = Environment.get_user_config_dir ();
        switch (text) {
        case "what's my next event": case "what is my next event": case "what's next on my calendar":
        case "what is next on my calendar": case "what's my next appointment": case "what's next on my schedule":
        case "what is my next appointment": case "what's next in calendar": case "what's my next calendar event":
        case "when is my next appointment": case "when is my next event": case "next event":
            return next_event (Path.build_filename (config, "redstaros", "events.json"), now);
        case "what's on my calendar today": case "what is on my calendar today": case "what's on my schedule today":
        case "what do i have on my calendar today":
            return next_event (Path.build_filename (config, "redstaros", "events.json"), now, true);
        case "how much disk space is free": case "how much free space do i have":
        case "how much disk space do i have": case "how much storage do i have left": case "free disk space":
            try {
                var home = File.new_for_path (Environment.get_home_dir ());
                var info = home.query_filesystem_info (FileAttribute.FILESYSTEM_FREE);
                if (info.has_attribute (FileAttribute.FILESYSTEM_FREE))
                    return "%s free on the drive holding your home folder.".printf (
                        format_size (info.get_attribute_uint64 (FileAttribute.FILESYSTEM_FREE)));
            } catch (Error e) {}
            return "I couldn’t check free space. Open Disks for details.";
        }

        foreach (var source in new string[] { " from the weather app", " in the weather app", " from weather" })
            if (text.has_suffix (source)) { text = text.substring (0, text.length - source.length); break; }
        bool tomorrow = text.has_suffix (" tomorrow");
        foreach (var suffix in new string[] { " today", " tomorrow", " right now", " now" })
            if (text.has_suffix (suffix)) { text = text.substring (0, text.length - suffix.length); break; }
        if (Regex.match_simple (ASKING + "(news|headlines|news headlines|(news|top) stories)( (from|in) (the )?news( app)?)?$", text))
            return headlines_reply (Path.build_filename (Environment.get_user_data_dir (), "crimson-news", "news.json"), now);
        if (Regex.match_simple (ASKING + "((weather|storm) (alerts?|warnings?|advisor(y|ies))|severe weather)( here| near me| nearby| in my area| coming| forecast)?$", text))
            return alerts_reply (Path.build_filename (config, "crimson-weather", "settings.json"),
                Path.build_filename (Environment.get_user_cache_dir (), "crimson-weather"), now.to_unix ());
        switch (text) {
        case "weather": case "forecast": case "weather forecast": case "today's weather":
        case "what's the weather": case "what is the weather": case "what's the weather like":
        case "what is the weather like": case "how's the weather": case "how is the weather":
        case "what's the forecast": case "what's the weather forecast": case "what is the forecast":
        case "what's the temperature": case "what is the temperature": case "what's the temperature outside":
        case "tell me the weather": case "check the weather": case "will it rain": case "is it going to rain":
        case "what is the weather forecast": case "give me the weather": case "give me the forecast":
        case "how hot is it outside": case "how cold is it outside": case "what's the weather outside":
        case "what will the weather be like": case "what's today's weather": case "what will the weather be":
        case "what does the weather app say": case "what's it like outside": case "how's the weather looking":
        case "get the weather": case "what's the local weather": case "tell me about the weather":
            return forecast_reply (Path.build_filename (config, "crimson-weather", "settings.json"),
                Path.build_filename (Environment.get_user_cache_dir (), "crimson-weather"), now.to_unix (), tomorrow);
        }
        return local_reply (words, now);
    }

    // “Open Pait” is a mistyped app. “Start with the basics of surplus value” is a question for the model.
    private bool app_like (string name) {
        return name.split (" ").length <= 3 && !/[:,?]|^(a|an|by|from|with|over) /.match (name);
    }

    // Use the installed desktop entry and its own launch rules, never a command line from speech.
    private AppInfo? find_app (string requested) {
        var name = requested;
        if (name == "" || "\n" in name || "\r" in name || "/" in name) return null;
        // A literal app name takes precedence over shorthand such as “the Weather app”.
        if (name.has_prefix ("the ")) name = name.substring (4);
        if (name.has_suffix (" app")) name = name.substring (0, name.length - 4).strip ();
        if (name == "settings") name = "system settings";
        if (name == "file manager") name = "files";
        if (name == "browser" || name == "web browser") name = "crimson online";
        var apps = AppInfo.get_all ();
        foreach (var candidate in new string[] { requested, name }) {
            AppInfo? match = null;
            foreach (var app in apps) {
                if (!app.should_show ()) continue;
                if (normalise (app.get_name ()) != candidate && normalise (app.get_display_name ()) != candidate) continue;
                if (match != null) return null;
                match = app;
            }
            if (match != null || requested == name) return match;
        }
        return null;
    }

    private class Event {
        public string date;
        public string time;
        public string title;
        public string key { owned get { return date + " " + time; } }
        public string words () { return title + (time == "" ? " (all day)" : " at " + time); }
    }

    public string next_event (string file, DateTime now, bool today_only = false) {
        var today = now.format ("%Y-%m-%d");
        var clock = now.format ("%H:%M");
        var events = new GenericArray<Event> ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (file);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.ARRAY) return "I couldn’t read Calendar.";
            root.get_array ().foreach_element ((a, i, n) => {
                if (n.get_node_type () != Json.NodeType.OBJECT) return;
                var o = n.get_object ();
                var e = new Event ();
                e.date = o.get_string_member_with_default ("Date", "");
                e.time = o.get_string_member_with_default ("Time", "");
                e.title = o.get_string_member_with_default ("Title", "").strip ();
                if (today_only && e.date != today) return;
                if (e.date.length != 10 || e.date < today || (e.date == today && e.time != "" && e.time < clock) || e.title == "") return;
                events.add (e);
            });
        } catch (Error e) {
            return "I couldn’t read Calendar. Open Calendar to check your events.";
        }
        if (events.length == 0) return today_only ? "No more events in Calendar today." : "There are no upcoming events in Calendar.";
        events.sort ((a, b) => strcmp (a.key, b.key));
        if (today_only) {
            const int MOST = 6;
            string[] parts = {};
            for (int i = 0; i < events.length && i < MOST; i++) parts += events[i].words ();
            if (events.length > MOST) parts += "%d more".printf (events.length - MOST);
            return "Still on your calendar today: %s.".printf (string.joinv (", ", parts));
        }
        // an all-day event doesn't hide the first timed one on the same day
        var next = events[0];
        for (int i = 0; i < events.length && events[i].date == events[0].date; i++)
            if (events[i].time != "") { next = events[i]; break; }
        var day = next.date;
        if (day == today) day = "today";
        else if (day == now.add_days (1).format ("%Y-%m-%d")) day = "tomorrow";
        return "Next in Calendar, %s %s, %s.".printf (day, next.time == "" ? "all day" : "at " + next.time, next.title);
    }

    // Read the last selected place. With no selection, use the newest cached forecast as Start does.
    private string? forecast_path (string folder, string shown) throws Error {
        if (shown != "") {
            if ("/" in shown) return null;
            return Path.build_filename (folder, "forecast-" + shown + ".json");
        }
        var dir = File.new_for_path (folder);
        var entries = dir.enumerate_children ("standard::name,standard::type,time::modified", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
        FileInfo? entry;
        string? newest = null;
        uint64 last = 0;
        while ((entry = entries.next_file ()) != null) {
            var name = entry.get_name ();
            if (entry.get_file_type () != FileType.REGULAR || !name.has_prefix ("forecast-") || !name.has_suffix (".json")) continue;
            var modified = entry.get_attribute_uint64 (FileAttribute.TIME_MODIFIED);
            if (newest == null || modified > last) {
                newest = Path.build_filename (folder, name);
                last = modified;
            }
        }
        return newest;
    }

    private const string NO_FORECAST = "Open Weather and refresh your location so I can read its saved forecast.";

    private class Saved {
        public string place;
        public int64 fetched;
        public Weather.Forecast forecast;
        public Weather.Units units = Weather.Units.for_locale (Weather.Units.measurement_locale ());
    }

    // The forecast Weather last kept, in the person's units. Null when there is none from the past 24 hours.
    private Saved? saved_forecast (string settings, string folder, int64 now) {
        var saved = new Saved ();
        var shown = "";
        try {
            var p = new Json.Parser ();
            if (FileUtils.test (settings, FileTest.IS_REGULAR)) {
                p.load_from_file (settings);
                if (p.get_root () == null || p.get_root ().get_node_type () != Json.NodeType.OBJECT) return null;
                var options = p.get_root ().get_object ();
                shown = options.get_string_member_with_default ("Shown", "");
                switch (options.get_string_member_with_default ("Temperature", "")) {
                case "fahrenheit": saved.units.temp = Weather.TempUnit.FAHRENHEIT; break;
                case "celsius": saved.units.temp = Weather.TempUnit.CELSIUS; break;
                }
                switch (options.get_string_member_with_default ("Wind", "")) {
                case "kmh": saved.units.wind = Weather.WindUnit.KMH; break;
                case "ms": saved.units.wind = Weather.WindUnit.MS; break;
                case "mph": saved.units.wind = Weather.WindUnit.MPH; break;
                }
            }
            var path = forecast_path (folder, shown);
            if (path == null || !FileUtils.test (path, FileTest.IS_REGULAR)) return null;
            p.load_from_file (path);
            if (p.get_root () == null || p.get_root ().get_node_type () != Json.NodeType.OBJECT) return null;
            var data = p.get_root ().get_object ();
            foreach (var key in new string[] { "Place", "Forecast" })
                if (!data.has_member (key) || data.get_member (key).get_node_type () != Json.NodeType.OBJECT) return null;
            saved.place = data.get_object_member ("Place").get_string_member_with_default ("Name", "").strip ();
            saved.fetched = data.get_int_member_with_default ("Fetched", 0);
            if (saved.place == "" || saved.fetched <= 0 || saved.fetched > now || now - saved.fetched >= 86400) return null;
            saved.forecast = Weather.Forecast.from_object (data.get_object_member ("Forecast"));
            return saved;
        } catch (Error e) { return null; }
    }

    private Weather.Day? day_of (Weather.Forecast forecast, int64 now, int ahead) {
        var target = forecast.local (now).add_days (ahead).format ("%F");
        for (int i = 0; i < forecast.days.length; i++)
            if (forecast.local (forecast.days[i].date).format ("%F") == target) return forecast.days[i];
        return null;
    }

    public string forecast_reply (string settings, string folder, int64 now, bool tomorrow) {
        var saved = saved_forecast (settings, folder, now);
        if (saved == null) return NO_FORECAST;
        var forecast = saved.forecast;
        var units = saved.units;
        var day = day_of (forecast, now, tomorrow ? 1 : 0);
        double temp = double.NAN;
        int code = -1;
        if (!tomorrow) {
            if (forecast.now != null && now - saved.fetched < 3600 && forecast.now.time <= now && now - forecast.now.time < 3600) {
                code = forecast.now.code;
                temp = forecast.now.temperature;
            } else {
                var hours = forecast.next_hours (now, 1);
                if (hours.length > 0 && hours[0].time <= now) {
                    code = hours[0].code;
                    temp = hours[0].temperature;
                }
            }
        }
        if (code < 0 && day != null) code = day.code;
        string[] parts = {};
        if (code >= 0 && Weather.Conditions.sky (code) != Weather.Sky.UNKNOWN)
            parts += Weather.Conditions.words (code).down ();
        if (!temp.is_nan ()) parts += units.temperature (temp) + (units.temp == Weather.TempUnit.FAHRENHEIT ? "F" : "C");
        if (day != null) {
            if (!day.high.is_nan ()) parts += "high " + units.temperature (day.high);
            if (!day.low.is_nan ()) parts += "low " + units.temperature (day.low);
            if (!day.rain_chance.is_nan ()) parts += Weather.Units.percent (day.rain_chance) + " chance of precipitation";
        }
        if (parts.length == 0) return NO_FORECAST;
        return "Weather’s saved forecast for %s %s is %s.".printf (saved.place, tomorrow ? "tomorrow" : "today", string.joinv (", ", parts));
    }

    // What in a day's forecast is worth a warning. These limits are ours, not an official warning's.
    private string[] severe (Weather.Day day, Weather.Units units) {
        const int[] CODES = { 48, 56, 57, 65, 66, 67, 75, 82, 86, 95, 96, 99 };
        string[] found = {};
        if (day.code in CODES) found += Weather.Conditions.words (day.code).down ();
        if (day.rain_sum >= 50) found += units.amount (day.rain_sum) + " of rain or snow";
        if (day.wind_max >= 62) found += "wind up to " + units.wind_speed (day.wind_max);
        if (day.high >= 35) found += "heat up to " + units.temperature (day.high);
        if (day.low <= -15) found += "cold down to " + units.temperature (day.low);
        return found;
    }

    // The official alerts Weather last kept for the place it shows. Null when there are none from the past 24 hours.
    private Weather.Alerts? saved_alerts (string settings, string folder, int64 now) {
        var shown = "";
        var p = new Json.Parser ();
        try {
            p.load_from_file (settings);
            if (p.get_root () != null && p.get_root ().get_node_type () == Json.NodeType.OBJECT)
                shown = p.get_root ().get_object ().get_string_member_with_default ("Shown", "");
        } catch (Error e) {}
        try {
            var forecast = forecast_path (folder, shown);
            if (forecast == null) return null;
            var path = Path.build_filename (folder, "alerts-" + Path.get_basename (forecast).substring ("forecast-".length));
            var alerts = Weather.Alerts.load (path);
            return alerts == null || alerts.fetched <= 0 || alerts.fetched > now || now - alerts.fetched >= 86400 ? null : alerts;
        } catch (Error e) { return null; }
    }

    // What the official alerts say. Names only: Weather shows each one's own words, which are too long to be heard.
    private string official_reply (Weather.Alerts alerts, int64 now) {
        const int MOST = 4;
        const string SERVICE = "the National Weather Service";
        var active = alerts.active (now);
        var checked = Weather.Clock.updated (alerts.fetched, now, true).replace ("Updated ", "");
        bool old = now - alerts.fetched >= 3600;
        string[] lines = {};
        for (int i = 0; i < active.length; i++) {
            var when = active[i].when (now, true);
            var line = one_line (active[i].event, 80) + (when == "" ? "" : " " + when);
            if (!(line in lines)) lines += line;
        }
        if (lines.length == 0)
            return old ? "Weather last checked for official alerts %s. Open Weather to check for any since.".printf (checked)
                : "No official alerts in force from %s, checked %s.".printf (SERVICE, checked);
        var more = lines.length > MOST ? " And %d more.".printf (lines.length - MOST) : "";
        return "Take care. Official alerts from %s, checked %s: %s.%s Open Weather for what to do%s.".printf (SERVICE, checked,
            string.joinv ("; ", lines.length > MOST ? lines[0:MOST] : lines), more, old ? " and to check for any since" : "");
    }

    // Official alerts first, for places that have them, then what the saved forecast itself shows.
    public string alerts_reply (string settings, string folder, int64 now) {
        var alerts = saved_alerts (settings, folder, now);
        bool official = alerts != null && alerts.covered;
        var first = official ? official_reply (alerts, now) + " " : "";
        var saved = saved_forecast (settings, folder, now);
        string[] found = {}, checked = {}, names = { "today", "tomorrow" };
        if (saved != null)
            for (int i = 0; i < names.length; i++) {
                var day = day_of (saved.forecast, now, i);
                if (day == null) continue;
                checked += names[i];
                var notices = severe (day, saved.units);
                if (notices.length > 0) found += names[i] + ", " + string.joinv (" and ", notices);
            }
        if (checked.length == 0) return official ? first.strip () : NO_FORECAST;
        var source = "Weather’s saved forecast for %s (%s)".printf (saved.place, Weather.Clock.updated (saved.fetched, now, true).down ());
        var last = official ? "" : alerts != null
            ? " Weather has no official alerts for this place, so check your weather service for warnings."
            : " Weather has no recent official alerts saved, so open it to check, or ask your weather service.";
        if (found.length == 0) return first + "Nothing severe for %s in %s.".printf (string.joinv (" or ", checked), source) + last;
        return first + "%s%s shows: %s.".printf (first == "" ? "Take care. " : "", source, string.joinv ("; ", found)) + last;
    }

    private class Headline {
        public string title;
        public string source;
        public int64 when;
        public bool read;
    }

    private string text_member (Json.Object o, string name) {
        if (!o.has_member (name) || o.get_member (name).get_value_type () != typeof (string)) return "";
        return o.get_string_member (name);
    }

    private int64 time_member (Json.Object o, string name) {
        if (!o.has_member (name) || o.get_member (name).get_value_type () != typeof (int64)) return 0;
        return o.get_int_member (name);
    }

    private delegate void Each (Json.Object o);

    private void each_object (Json.Object o, string name, Each then) {
        if (!o.has_member (name) || o.get_member (name).get_node_type () != Json.NodeType.ARRAY) return;
        foreach (var n in o.get_array_member (name).get_elements ())
            if (n.get_node_type () == Json.NodeType.OBJECT) then (n.get_object ());
    }

    // Titles come from other people's sites: one line each, kept short, only ever shown and read aloud.
    private string one_line (string words, int most) {
        var line = string.joinv (" ", words.make_valid ().split_set (" \t\r\n\f\v")).strip ();
        while ("  " in line) line = line.replace ("  ", " ");
        while (line.has_suffix (".")) line = line.substring (0, line.length - 1);
        return line.char_count () > most ? line.substring (0, line.index_of_nth_char (most)).strip () + "…" : line;
    }

    // The newest unread headlines News keeps (its README, "What's kept, and where"). Nothing is fetched or marked read.
    public string headlines_reply (string file, DateTime now) {
        const string NONE = "News has no saved headlines. Open News, add a feed you trust and check it.";
        const string BROKEN = "I couldn’t read News’s saved headlines. Open News to check your feeds.";
        const int MOST = 5;
        if (!FileUtils.test (file, FileTest.IS_REGULAR)) return NONE;
        Json.Object root;
        var p = new Json.Parser ();
        try { p.load_from_file (file); }
        catch (Error e) { return BROKEN; }
        if (p.get_root () == null || p.get_root ().get_node_type () != Json.NodeType.OBJECT) return BROKEN;
        root = p.get_root ().get_object ();
        if (time_member (root, "version") != 1) return BROKEN;

        var all = new GenericArray<Headline> ();
        each_object (root, "feeds", feed => {
            var source = one_line (text_member (feed, "title"), 60);
            each_object (feed, "articles", article => {
                var h = new Headline ();
                h.title = one_line (text_member (article, "title"), 160);
                if (h.title == "") return;
                h.source = source;
                h.when = time_member (article, "published");
                if (h.when <= 0) h.when = time_member (article, "found");
                h.read = article.get_boolean_member_with_default ("read", false);
                all.add (h);
            });
        });
        if (all.length == 0) return NONE;
        all.sort ((a, b) => a.read != b.read ? (a.read ? 1 : -1) : a.when > b.when ? -1 : a.when < b.when ? 1 : 0);
        bool unread = !all[0].read;
        string[] lines = {};
        for (int i = 0; i < all.length && i < MOST && all[i].read != unread; i++)
            lines += all[i].title + (all[i].source == "" ? "" : ", from " + all[i].source);
        var reply = "%s in News: %s.".printf (unread ? "Newest unread" : "You’ve read everything. The newest", string.joinv (". ", lines));
        var checked = time_member (root, "checked");
        if (checked > 0) reply += " %s.".printf (Weather.Clock.updated (checked, now.to_unix (), true));
        if (now.to_unix () - checked >= 86400) reply += " Open News to check for newer stories.";
        return reply;
    }
}
