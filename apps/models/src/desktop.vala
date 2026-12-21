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

    public string forecast_reply (string settings, string folder, int64 now, bool tomorrow) {
        const string MISSING = "Open Weather and refresh your location so I can read its saved forecast.";
        var units = Weather.Units.for_locale (Weather.Units.measurement_locale ());
        var shown = "";
        try {
            var p = new Json.Parser ();
            if (FileUtils.test (settings, FileTest.IS_REGULAR)) {
                p.load_from_file (settings);
                if (p.get_root () == null || p.get_root ().get_node_type () != Json.NodeType.OBJECT) return MISSING;
                var options = p.get_root ().get_object ();
                shown = options.get_string_member_with_default ("Shown", "");
                switch (options.get_string_member_with_default ("Temperature", "")) {
                case "fahrenheit": units.temp = Weather.TempUnit.FAHRENHEIT; break;
                case "celsius": units.temp = Weather.TempUnit.CELSIUS; break;
                }
            }
            var path = forecast_path (folder, shown);
            if (path == null || !FileUtils.test (path, FileTest.IS_REGULAR)) return MISSING;
            p.load_from_file (path);
            if (p.get_root () == null || p.get_root ().get_node_type () != Json.NodeType.OBJECT) return MISSING;
            var data = p.get_root ().get_object ();
            foreach (var key in new string[] { "Place", "Forecast" })
                if (!data.has_member (key) || data.get_member (key).get_node_type () != Json.NodeType.OBJECT) return MISSING;
            var place = data.get_object_member ("Place").get_string_member_with_default ("Name", "").strip ();
            var fetched = data.get_int_member_with_default ("Fetched", 0);
            if (place == "" || fetched <= 0 || fetched > now || now - fetched >= 86400) return MISSING;
            var forecast = Weather.Forecast.from_object (data.get_object_member ("Forecast"));
            var target = forecast.local (now).add_days (tomorrow ? 1 : 0).format ("%F");
            Weather.Day? day = null;
            for (int i = 0; i < forecast.days.length; i++) {
                if (forecast.local (forecast.days[i].date).format ("%F") == target) {
                    day = forecast.days[i];
                    break;
                }
            }
            double temp = double.NAN;
            int code = -1;
            if (!tomorrow) {
                if (forecast.now != null && now - fetched < 3600 && forecast.now.time <= now && now - forecast.now.time < 3600) {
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
            if (parts.length == 0) return MISSING;
            return "Weather’s saved forecast for %s %s is %s.".printf (place, tomorrow ? "tomorrow" : "today", string.joinv (", ", parts));
        } catch (Error e) { return MISSING; }
    }
}
