// SPDX-License-Identifier: GPL-3.0-or-later

void tiles_tests () {
    var S = Session.TileSize.SMALL, M = Session.TileSize.MEDIUM, W = Session.TileSize.WIDE, L = Session.TileSize.LARGE;
    var at = Session.Tiles.pack ({ W, M, W, M, M, M, M });
    yes (at[0] == 0 && at[1] == 0 && at[2] == 4 && at[3] == 0 && at[4] == 0 && at[5] == 2 && at[6] == 4 && at[7] == 2
         && at[8] == 0 && at[9] == 4 && at[10] == 2 && at[11] == 4 && at[12] == 4 && at[13] == 4,
         "tiles packed in order, six cells wide");
    at = Session.Tiles.pack ({ M, M, S, S, S, S, W });
    yes (at[4] == 4 && at[5] == 0 && at[6] == 5 && at[7] == 0 && at[8] == 4 && at[9] == 1 && at[10] == 5 && at[11] == 1
         && at[12] == 0 && at[13] == 2, "four small tiles fill one medium place; a wide one starts the next row");
    at = Session.Tiles.pack ({ W, S, M });
    yes (at[2] == 4 && at[3] == 0 && at[4] == 0 && at[5] == 2, "a medium tile starts on an even row");
    yes (Session.Tiles.height_of ({ L, M, M }, Session.Tiles.pack ({ L, M, M })) == 4, "a large tile is four cells tall");
    var cols = Session.Tiles.columns ({ 6, 2, 2, 4 }, 2);
    yes (cols[0] == 0 && cols[1] == 1 && cols[2] == 1 && cols[3] == 1, "groups to the shortest column");
    yes (Session.Tiles.fit_columns (592, 284, 24) == 2 && Session.Tiles.fit_columns (100, 284, 24) == 1, "how many columns fit");

    var first = Session.Tiles.load ({}, null);
    yes (first.groups.length == 2 && first.tile ("rs:calendar").size == W && first.groups[1].name == "Tools and media",
         "the first start: two groups of tiles");
    var from_pins = Session.Tiles.load ({}, { "rs:files", "linux:/x.desktop", "rs:terminal" });
    yes (from_pins.groups.length == 1 && from_pins.tile ("rs:files").size == W && from_pins.tile ("linux:/x.desktop").size == M
         && from_pins.tile ("rs:terminal").size == S, "pins become tiles, the known ones in their default sizes");
    var t = Session.Tiles.load ({ "g\tWork", "t\ta\twide\t1", "t\tb\tsmall\t0", "g\tPlay", "t\tc\tlarge\t1" }, null);
    yes (t.groups.length == 2 && t.tile ("b").size == S && !t.tile ("b").live && t.group_of ("c") == 1, "read from StartTiles");
    yes (string.joinv ("|", t.to_lines ()) == "g\tWork|t\ta\twide\t1|t\tb\tsmall\t0|g\tPlay|t\tc\tlarge\t1"
         && string.joinv (",", t.keys ()) == "a,b,c", "written back the same; StartPins beside it");
    t.sync ({ "a", "c", "d" });
    yes (!t.has ("b") && t.group_of ("d") == 1 && t.tile ("d").size == M, "pins changed elsewhere: taken in");
    t.move ("d", 0, 0);
    yes (string.joinv (",", t.keys ()) == "d,a,c", "a tile moved to another group, to the front");
    t.move ("d", 0, 2);
    yes (string.joinv (",", t.keys ()) == "a,d,c", "and along its own group");
    t.resize ("a", L);
    t.move_to_new_group ("c", "Later");
    yes (t.tile ("a").size == L && t.groups.length == 3 && t.groups[2].name == "Later" && t.groups[1].tiles.length == 0,
         "resized; moved to a new group");
    t.groups[1].name = "";
    t.tidy ();
    yes (t.groups.length == 2, "an empty group without a name goes");
    t.unpin ("a");
    t.pin ("e");
    yes (t.group_of ("e") == 1 && !t.has ("a"), "pinned at the end, unpinned");
}

void live_tests () {
    var tile = new Session.Tile ("rs:camera", Session.TileSize.SMALL);
    yes (!Session.Live.needs_data (tile, "crimson-news"), "small News keeps headlines private");
    yes (!Session.Live.needs_data (tile, "camera") && !Session.Live.needs_data (tile, "files")
         && !Session.Live.needs_data (tile, "calendar"), "small tiles skip photos, files and appointments");
    yes (Session.Live.needs_data (tile, "taskmgr") && Session.Live.needs_data (tile, "disks"),
         "small dials still have real readings");
    tile.size = Session.TileSize.WIDE;
    yes (!Session.Live.needs_data (tile, "settings") && !Session.Live.needs_data (tile, "terminal")
         && !Session.Live.needs_data (tile, "calculator") && !Session.Live.needs_data (tile, "other-app"),
         "stationary pins do not start live refreshes");
    yes (Session.Live.needs_data (tile, "crimson-weather") && Session.Live.needs_data (tile, "notes")
         && Session.Live.needs_data (tile, "cdplayer"), "forecast, notes and playback still refresh");
    yes (Session.Live.needs_data (tile, "crimson-news"), "wide News reads articles");
    yes (Session.Live.needs_data (tile, "crimson-quotes"), "wide Daily Quotes reads the day's quotation");
    yes (Session.Live.needs_data (tile, "camera"), "growing a tile enables its preview");
    tile.live = false;
    yes (!Session.Live.needs_data (tile, "crimson-news"), "stationary News skips articles");
    yes (!Session.Live.needs_data (tile, "camera") && !Session.Live.needs_data (tile, "disks"),
         "switching off a tile stops both previews and instruments");
    var now = new DateTime.local (2026, 12, 10, 12, 0, 0);
    var json = """[{"Date":"2026-12-10","Time":"09:00","Title":"Gone"},{"Date":"2026-12-10","Time":"18:00","Title":"Branch meeting"},
                   {"Date":"2026-12-11","Time":"10:00","Title":"Leaflet drop"},{"Date":"2026-12-20","Time":"","Title":"Party"}]""";
    var a = Session.Live.agenda (json, now);
    yes (a[0] == "Today" && a[1] == "6:00 PM Branch meeting" && a[2] == "Tomorrow 10:00 AM Leaflet drop", "the calendar tile: what's next");
    a = Session.Live.agenda (json, now, true);
    yes (a[1] == "18:00 Branch meeting" && a[2] == "Tomorrow 10:00 Leaflet drop", "on a 24-hour clock");
    // holidays count as all-day events, when they're shown (Calendar's choice)
    a = Session.Live.agenda ("[]", now, false, true);
    yes (a[1] == "Christmas Eve" && a[2] == "25 Dec Christmas Day", "the calendar tile: the next holidays, " + a[1] + ", " + a[2]);
    DateTime? page;
    a = Session.Live.agenda ("[]", new DateTime.local (2026, 4, 30, 12, 0, 0), false, true, out page);
    yes (page != null && page.format ("%F") == "2026-05-01", "the calendar page follows the event across months");
    yes (a[0] == "Tomorrow" && a[1] == "International Workers' Day", "May Day: " + a[0] + " " + a[1]);
    yes (Session.Live.agenda ("[]", now)[2] == "Nothing planned", "no holidays unless asked");
    yes (Holidays.on ("2026-10-12") == "Indigenous Peoples' Day", "the second Monday of October");
    var dates = new string[] {};
    foreach (int day in new int[] { 1, 2, 3, 4, 11, 12, 13, 21, 22, 23, 31 })
        dates += Session.Live.long_date (new DateTime.local (2026, 12, day, 9, 0, 0)).split (" ")[2];
    yes (string.joinv (",", dates) == "1st,2nd,3rd,4th,11th,12th,13th,21st,22nd,23rd,31st", "ordinals");
    yes (Session.Live.long_date (new DateTime.local (2026, 12, 10, 9, 0, 0), true) == "Thursday, the 10th of December 2026",
         "a day written out");
    yes (Session.Live.twelve_hour ("00:05") == "12:05 AM" && Session.Live.twelve_hour ("12:30") == "12:30 PM", "midnight, noon");
    a = Session.Live.agenda ("[]", now, false, false, out page);
    yes (page != null && page.format ("%F") == "2026-12-10", "an empty calendar shows today's page");
    yes (a[2] == "Nothing planned" && a[0] == now.format ("%A"), "and with nothing planned, the day");
    yes (Session.Live.day_word ("2026-12-13", now) == new DateTime.local (2026, 12, 13, 0, 0, 0).format ("%A")
         && Session.Live.day_word ("2026-12-30", now) == "30 Dec", "a weekday this week, else the date");
    try {
        var dir = test_dir ("live");
        var file = Path.build_filename (dir, "news.json");
        foreach (string bad in new string[] { "{", "[]", """{"version":2,"feeds":[{}]}""", """{"version":1,"feeds":[]}""" }) {
            FileUtils.set_contents (file, bad);
            yes (Session.Live.news (file) == null, "no headlines from broken, newer or empty stores");
        }
        FileUtils.set_contents (file, """{"version":1,"feeds":[{"articles":[{"title":"Read","read":true}]}]}""");
        var news = Session.Live.news (file);
        yes (news != null && news.unread == 0 && news.big == "All caught up", "no unread stories");
        FileUtils.set_contents (file, """{"version":1,"feeds":[
            {"title":"First","articles":[{"title":"Old","published":10,"found":90},{"read":true,"published":50}]},
            {"title":"Second","articles":[{"title":"Vote","found":20,"summary":"Today","content":"<img>"}]}]}""");
        news = Session.Live.news (file);
        yes (news != null && news.unread == 2 && news.kicker == "Second" && news.big == "Vote" && news.small == "Today",
             "newest unread across feeds, falling back to discovery time, plain summary only");
        FileUtils.remove (file);
        FileUtils.set_contents (Path.build_filename (dir, "old.txt"), "Old note");
        File.new_for_path (Path.build_filename (dir, "old.txt")).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, 100, FileQueryInfoFlags.NONE);
        FileUtils.set_contents (Path.build_filename (dir, "new.txt"), "Print shop\n\nask about 500 more leaflets\n");
        yes (Session.Live.latest_note (dir) == "Print shop\nask about 500 more leaflets", "the notes tile keeps the heading above the body");
        yes (Session.Live.latest_note (dir, 8) == "Print s…" && Session.Live.latest_note ("/nonexistent") == null,
             "cut short; none without notes");
        FileUtils.set_contents (Path.build_filename (dir, "new.txt"), "Café\n朝食\nMore");
        yes (Session.Live.latest_note (dir, 8) == "Café\n朝食…", "keep Unicode lines intact when shortening the notepad");
        FileUtils.set_contents (Path.build_filename (dir, "new.txt"), "  \n");
        yes (Session.Live.latest_note (dir) == null, "a blank page shows no older note");
        // Calendar's reminders: due within the last ten minutes, told once, and marked in the file
        var ev = Path.build_filename (dir, "events.json");
        FileUtils.set_contents (ev, """[
          {"Id":"a","Date":"2026-12-11","Time":"15:58","Title":"Branch meeting","Notified":false},
          {"Id":"b","Date":"2026-12-11","Time":"15:40","Title":"Too long ago","Notified":false},
          {"Id":"c","Date":"2026-12-11","Time":"16:30","Title":"Later","Notified":false},
          {"Id":"d","Date":"2026-12-11","Time":"","Title":"All day","Notified":false},
          {"Id":"e","Date":"2026-12-11","Time":"15:55","Title":"Told","Notified":true}]""");
        var at = new DateTime.local (2026, 12, 11, 16, 0, 0);
        var due = Session.Live.take_due (ev, at, false);
        yes (due.length == 1 && due[0] == "3:58 PM  Branch meeting", "a reminder that is due, in 12-hour time");
        yes (Session.Live.take_due (ev, at, true).length == 0, "told only once");
        string saved;
        FileUtils.get_contents (ev, out saved);
        yes (saved.contains ("Too long ago") && saved.contains ("\"Later\""), "the other events kept");
        FileUtils.set_contents (ev, """[{"Date":"2026-12-11","Time":"15:58","Title":"Twice","Notified":false}]""");
        due = Session.Live.take_due (ev, at, true);
        yes (due.length == 1 && due[0] == "15:58  Twice" && Session.Live.take_due ("/nonexistent", at, true).length == 0,
             "24-hour time; nothing without the file");
    } catch (Error e) { yes (false, "notes: " + e.message); }
}

/// A forecast as Weather keeps it (apps/weather/README.md, "Files"): two days from <day0>, hourly, and "current".
string cached_forecast (string name, int64 day0, int64 fetched) {
    var hours = new StringBuilder ();
    var temps = new StringBuilder ();
    var codes = new StringBuilder ();
    for (int h = 0; h < 48; h++) {
        if (h > 0) { hours.append (","); temps.append (","); codes.append (","); }
        hours.append ((day0 + h * 3600).to_string ());
        temps.append ((h - 20).to_string ());              // −20° at midnight … 27° the next evening
        codes.append (h < 24 ? "3" : "71");
    }
    return """{"Fetched":%lld,"Place":{"Name":"%s","Latitude":53.8,"Longitude":-1.55},"Forecast":{
      "current":{"time":%lld,"temperature_2m":4.2,"weather_code":61},
      "hourly":{"time":[%s],"temperature_2m":[%s],"weather_code":[%s]},
      "daily":{"time":[%lld,%lld],"temperature_2m_max":[7.4,9],"temperature_2m_min":[-2.6,1],"weather_code":[61,3]}}}"""
      .printf (fetched, name, fetched, hours.str, temps.str, codes.str, day0, day0 + 86400);
}

void more_live_tests () {
    try {
        var dir = test_dir ("live-more");
        // Weather's last forecast: "current" while it's fresh, else the hour we're in; today's high and low
        var cache = Path.build_filename (dir, "weather");
        DirUtils.create (cache, 0700);
        int64 day0 = 1797000000;
        int64 now = day0 + 10 * 3600 + 120;                     // 10:02 on the first day
        FileUtils.set_contents (Path.build_filename (cache, "forecast-53.80_-1.55.json"), cached_forecast ("Leeds", day0, now - 600));
        var w = Session.Live.weather (cache, null, now, "en_GB.UTF-8");
        yes (w != null && w.kicker == "Leeds" && w.big == "4°" && w.small == "Light rain, 7° / −3°",
             "the weather tile: now and today, " + (w != null ? w.big + " / " + w.small : "none"));
        w = Session.Live.weather (cache, null, now + 5 * 3600, "en_GB.UTF-8");
        yes (w != null && w.big == "−5°" && w.small.has_prefix ("Overcast"), "an older forecast: the hour we're in, " + (w != null ? w.big + " " + w.small : "none"));
        w = Session.Live.weather (cache, null, now, "en_US.UTF-8");
        yes (w != null && w.big == "40°" && w.small == "Light rain, 45° / 27°", "Fahrenheit where Weather uses it");
        w = Session.Live.weather (cache, """{"Temperature":"celsius"}""", now, "en_US.UTF-8");
        yes (w != null && w.big.has_prefix ("4°"), "Weather's own choice of degrees first");
        File.new_for_path (Path.build_filename (cache, "forecast-53.80_-1.55.json")).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, 100, FileQueryInfoFlags.NONE);
        FileUtils.set_contents (Path.build_filename (cache, "forecast-51.51_-0.13.json"), cached_forecast ("London", day0, now - 600));
        yes (Session.Live.weather (cache, null, now, "en_GB").kicker == "London", "the newest forecast, without a place shown");
        yes (Session.Live.weather (cache, """{"Shown":"53.80_-1.55"}""", now, "en_GB").kicker == "Leeds", "the place Weather showed last");
        yes (Session.Live.weather (cache, """{"Shown":"../x"}""", now, "en_GB").kicker == "London", "a strange Shown is ignored");
        yes (Session.Live.weather (cache, null, day0 + 3 * 86400, "en_GB") == null, "nothing from a forecast that's over");
        yes (Session.Live.weather (Path.build_filename (dir, "none"), null, now, "en_GB") == null, "nothing without Weather");
        // the coming hours, for a large tile: after the one we're in, on the place's clock
        w = Session.Live.weather (cache, """{"Shown":"53.80_-1.55"}""", now, "en_GB");
        yes (w.hours.length == 4 && w.hours[0] == new DateTime.from_unix_utc (day0 + 11 * 3600).format ("%-l %p").up ()
             && w.hour_temps[0] == "−9°" && w.hour_codes[0] == 3 && !w.hour_nights[0],
             "the coming hours: " + string.joinv (", ", w.hours) + " / " + string.joinv (", ", w.hour_temps));
        yes (Session.Live.weather (cache, """{"Shown":"53.80_-1.55"}""", now, "en_GB", true).hours[3] ==
             new DateTime.from_unix_utc (day0 + 14 * 3600).format ("%H:00"), "on a 24-hour clock");
        yes (Session.Live.weather (cache, """{"Shown":"53.80_-1.55"}""", day0 + 47 * 3600 + 60, "en_GB").hours.length == 0,
             "none past the forecast's end");
        // its sky: from the conditions, by day or night ("is_day", now or in the hour we're in)
        w = Session.Live.weather (cache, """{"Shown":"53.80_-1.55"}""", now, "en_GB");
        yes (w.sky == "sky-rain-day" && w.code == 61, "the weather tile's sky: " + w.sky);
        FileUtils.set_contents (Path.build_filename (cache, "forecast-53.80_-1.55.json"),
                                cached_forecast ("Leeds", day0, now - 600).replace ("\"weather_code\":61}", "\"weather_code\":61,\"is_day\":0}"));
        yes (Session.Live.weather (cache, """{"Shown":"53.80_-1.55"}""", now, "en_GB").sky == "sky-rain-night", "at night");
        yes (Weather.Conditions.sky_class (0, false) == "sky-clear-day" && Weather.Conditions.sky_class (2, true) == "sky-cloudy-night"
             && Weather.Conditions.sky_class (45, false) == "sky-fog-day" && Weather.Conditions.sky_class (67, false) == "sky-snow-day"
             && Weather.Conditions.sky_class (99, true) == "sky-storm-night" && Weather.Conditions.sky_class (3, false) == "sky-overcast-day"
             && Weather.Conditions.sky_class (42, false) == "", "a look for each kind of weather, none for a code Weather doesn't know");

        // Daily Quotes: the day's quotation, from the file its package installs
        var share = Path.build_filename (dir, "share");
        DirUtils.create_with_parents (Path.build_filename (share, "crimson-quotes"), 0755);
        var file = Path.build_filename (share, "crimson-quotes", "quotes.json");
        var words = """{"people":{"a":{"name":"Rosa Luxemburg"}},"works":[
            {"by":"a","title":"A Speech","year":1918,"quotes":["One.","Two."]}]}""";
        FileUtils.set_contents (file, words);
        var today = new DateTime.local (2026, 12, 31, 23, 59, 0);
        var first = Session.Live.quote ({ "/nonexistent", share }, today);
        var next = Session.Live.quote ({ share }, today.add_minutes (2));
        yes (first != null && first.kicker == "Rosa Luxemburg" && first.small == "A Speech, 1918" && first.page == today
             && first.big == Quotes.Collection.parse (words).for_day (today).text, "the Daily Quotes tile: who, what and where from");
        yes (next != null && next.big != first.big, "another quotation after midnight");
        foreach (string bad in new string[] { "", "{", "[]", "{}", """{"people":{},"works":[]}""" }) {
            FileUtils.set_contents (file, bad);
            yes (Session.Live.quote ({ share }, today) == null, "no quotation from a broken or empty file");
        }
        yes (Session.Live.quote ({ "/nonexistent" }, today) == null, "nor without Daily Quotes");

        // memory in use (GLib writes sizes with a no-break space)
        var m = Session.Live.memory ("MemTotal:       16000000 kB\nMemFree:  1000000 kB\nMemAvailable:   12000000 kB\n");
        yes (m != null && m.big == "25% in use" && m.small == "4.1\u00a0GB of 16.4\u00a0GB" && (m.progress - 0.25).abs () < 0.001,
             "the task manager tile: " + (m != null ? m.big + " / " + m.small : "none"));
        yes (Session.Live.memory ("nonsense") == null && Session.Live.memory ("MemTotal: 10 kB\nMemAvailable: 20 kB") == null,
             "nothing from what can't be read");
        var d = Session.Live.free_space ("Home folder", 120000000000, 500000000000);
        yes (d != null && d.big == "120.0\u00a0GB" && d.small == "free of 500.0\u00a0GB" && (d.progress - 0.76).abs () < 0.001,
             "the disks tile: " + (d != null ? d.big : "none"));
        yes (Session.Live.free_space ("Home folder", 1, 0) == null, "nothing from a drive with no size");

        // the newest capture, by its time, not its name
        var shots = Path.build_filename (dir, "Screenshots");
        DirUtils.create (shots, 0755);
        FileUtils.set_contents (Path.build_filename (shots, "Screenshot 2026-12-01 09-00-00.png"), "");
        FileUtils.set_contents (Path.build_filename (shots, "Zebra.png"), "");
        FileUtils.set_contents (Path.build_filename (shots, "notes.txt"), "");
        FileUtils.set_contents (Path.build_filename (shots, ".hidden.png"), "");
        File.new_for_path (Path.build_filename (shots, "Zebra.png")).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, 100, FileQueryInfoFlags.NONE);
        var c = Session.Live.newest_capture ("Screenshot", shots, { ".png" }, new DateTime.now_utc ().to_unix (), true);
        yes (c != null && c.big == "Screenshot 2026-12-01 09-00-00" && c.picture.has_suffix ("09-00-00.png") && c.small == "just now",
             "the screenshot tile: the newest picture, " + (c != null ? c.big + " / " + c.small : "none"));
        yes (Session.Live.newest_capture ("Memo", shots, { ".ogg" }, 0) == null
             && Session.Live.newest_capture ("Memo", "/nonexistent", { ".ogg" }, 0) == null, "none without one");
        yes (Session.Live.newest_capture ("Memo", shots, { ".PNG" }, 0) == null && Session.Live.ends_with ("A.PNG", { ".png" }),
             "suffixes given in lower case match any case");

        // the document opened last, of an app's kinds
        var nine = new DateTime.local (2026, 12, 10, 9, 0, 0).to_unix ();
        Session.RecentFile[] recent = { new Session.RecentFile ("/d/Minutes.odt", "Minutes.odt", nine + 60),
                                        new Session.RecentFile ("/d/Budget.xlsx", "Budget.xlsx", nine),
                                        new Session.RecentFile ("/d/old.ods.xlsx", "Older.xlsx", nine - 60) };
        var doc = Session.Live.latest_document (recent, { ".xlsx", ".csv" }, nine + 3 * 3600);
        yes (doc != null && doc.big == "Budget" && doc.kicker == "Last opened" && doc.small == "3 h ago" && doc.picture == null, "the sheets tile: the last workbook");
        doc = Session.Live.latest_document (recent, { ".xlsx" }, nine, "Last opened", false, 1);
        yes (doc.big == "Older" && doc.kicker == "Recently opened", "cycle through matching documents only");
        yes (Session.Live.latest_document (recent, { ".xlsx" }, nine, "Last opened", false, 2).big == "Budget",
             "wrap to the newest matching document");
        recent += new Session.RecentFile ("/d/Extra", "Extra", nine - 120, true);
        yes (Session.Live.latest_document (recent, {}, nine, "Files", false, 3).big == "Minutes.odt",
             "Files keeps extensions and cycles through at most three items");
        yes (Session.Live.latest_document (recent, { ".odp" }, 0) == null, "none of its kind, none");
    } catch (Error e) { yes (false, "more live tiles: " + e.message); }
}

void recent_tests () {
    var pins = Session.Recent.toggle_pin ({ "/h/Notes" }, "/h/Print shop.odt");
    yes (pins.length == 2 && pins[0] == "/h/Print shop.odt" && pins[1] == "/h/Notes",
         "the newest file pinned to Recent comes first");
    pins = Session.Recent.toggle_pin (pins, "/h/Notes");
    yes (pins.length == 1 && pins[0] == "/h/Print shop.odt", "unpinning a folder keeps other pins");
    var keys = Session.Recent.without ({ "rs:files", "rs:notes", "linux:/a", "rs:notes", "linux:/b", "linux:/c", "linux:/d" },
                                       { "rs:files" }, 4);
    yes (keys.length == 4 && keys[0] == "rs:notes" && keys[1] == "linux:/a" && keys[3] == "linux:/c",
         "recent programs: the pinned ones left out, each once, four at most");
    var files = Session.Recent.newest ({ new Session.RecentFile ("/h/a.odt", "", 100),
                                         new Session.RecentFile ("/h/b.txt", "b.txt", 300),
                                         new Session.RecentFile ("/h/a.odt", "a.odt", 200),
                                         new Session.RecentFile ("/h/Projects", "Projects", 50, true) });
    yes (files.length == 3 && files[0].name == "b.txt" && files[1].path == "/h/a.odt" && files[1].when == 200
         && files[2].folder, "recent files: newest first, each once");
    yes (files[1].name == "a.odt" && new Session.RecentFile ("/h/x/report.ods", "", 1).name == "report.ods",
         "a file without a name is called by its file's");
    yes (Session.Recent.tile_columns (710) == 6 && Session.Recent.tile_columns (500) == 4
         && Session.Recent.tile_columns (320) == 3, "Start's tiles: six to a row, fewer on a narrow screen");
    yes (Session.Recent.letter_of ("vim") == "V" && Session.Recent.letter_of ("Émile") == "É"
         && Session.Recent.letter_of ("7-Zip") == "#" && Session.Recent.letter_of ("") == "#", "All apps' letters");
    var now = new DateTime.local (2026, 12, 10, 18, 0, 0).to_unix ();
    yes (Session.Recent.ago (now - 20, now) == "just now" && Session.Recent.ago (now - 300, now) == "5 min ago"
         && Session.Recent.ago (now - 3 * 3600, now) == "3 h ago", "how long ago, today");
    yes (Session.Recent.ago (new DateTime.local (2026, 12, 9, 23, 0, 0).to_unix (), now) == "yesterday"
         && Session.Recent.ago (new DateTime.local (2026, 12, 7, 9, 0, 0).to_unix (), now)
            == new DateTime.local (2026, 12, 7, 9, 0, 0).format ("%A")
         && Session.Recent.ago (new DateTime.local (2026, 11, 3, 9, 0, 0).to_unix (), now)
            == new DateTime.local (2026, 11, 3, 9, 0, 0).format ("%-d %b")
         && Session.Recent.ago (new DateTime.local (2025, 11, 3, 9, 0, 0).to_unix (), now).has_suffix ("2025"),
         "yesterday, a weekday, a date");
}

void jump_list_tests () {
    // kinds of file: the same, a subtype, a family
    yes (Session.JumpList.handles ("text/plain;", "text/x-csrc"), "jump list: a C file is text");
    yes (Session.JumpList.handles ("image/*;", "image/png"), "jump list: image/* takes PNG");
    yes (!Session.JumpList.handles ("image/png;", "text/plain"), "jump list: a picture program doesn't take text");
    yes (!Session.JumpList.handles ("application/octet-stream;", "application/octet-stream"), "jump list: unknown kinds belong to no one");
    // the name the list records
    yes (Session.JumpList.named ("Text Editor", "Text Editor", "gnome-text-editor %U", "org.gnome.TextEditor"), "jump list: by name");
    yes (Session.JumpList.named ("gnome-text-editor", "Text Editor", "gnome-text-editor %U", "org.gnome.TextEditor"), "jump list: by command");
    yes (Session.JumpList.named ("texteditor", "Text Editor", "x", "org.gnome.TextEditor"), "jump list: by the id's last part");
    yes (!Session.JumpList.named ("Files", "Text Editor", "gnome-text-editor", "org.gnome.TextEditor"), "jump list: another program");
    Session.RecentUse[] uses = {
        new Session.RecentUse ("/a/old.txt", "text/plain", 100),
        new Session.RecentUse ("/a/new.txt", "text/plain", 300),
        new Session.RecentUse ("/a/pic.png", "image/png", 400),
        new Session.RecentUse ("/a/gone.txt", "text/plain", 500),
        new Session.RecentUse ("/a/notes.md", "application/x-unknown", 200, { "Text Editor" }),
        new Session.RecentUse ("/a/new.txt", "text/plain", 250),
    };
    var got = Session.JumpList.recent (uses, "Text Editor", "gnome-text-editor %U", "org.gnome.TextEditor", "text/plain;", 7,
                                       (p) => p != "/a/gone.txt");
    yes (string.joinv (",", got) == "/a/new.txt,/a/notes.md,/a/old.txt", "jump list: newest first, once, its own, still there: " + string.joinv (",", got));
    got = Session.JumpList.recent (uses, "Text Editor", "", "", "text/plain;", 1, (p) => true);
    yes (got.length == 1 && got[0] == "/a/gone.txt", "jump list: at most max");
}

int main (string[] args) {
    init_tests (ref args);
    Test.add_func ("/tiles/tiles", tiles_tests);
    Test.add_func ("/tiles/live", live_tests);
    Test.add_func ("/tiles/more-live", more_live_tests);
    Test.add_func ("/tiles/recent", recent_tests);
    Test.add_func ("/tiles/jump-list", jump_list_tests);
    return Test.run ();
}
