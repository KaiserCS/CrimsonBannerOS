// SPDX-License-Identifier: GPL-3.0-or-later
// The desktop's own services (shell/session/), without a display: each reads the files the C# shell wrote the way
// it wrote them (test/fixtures/, which the C# tests read too), and redstar-comp's lines the way it sends them.
int failures = 0;

void yes (bool ok, string what) {
    if (!ok) { failures++; printerr ("FAIL %s\n", what); }
    else print ("ok   %s\n", what);
}

string fixture (string name) {
    return Path.build_filename (Environment.get_variable ("SHELL_FIXTURES") ?? "test/fixtures", name);
}

string copy_to_tmp (string name) {
    string dir;
    try { dir = DirUtils.make_tmp ("shell-unit-XXXXXX"); } catch (Error e) { error ("tmp: %s", e.message); }
    var to = Path.build_filename (dir, name);
    try {
        string text;
        FileUtils.get_contents (fixture (name), out text);
        FileUtils.set_contents (to, text);
    } catch (Error e) { error ("fixture %s: %s", name, e.message); }
    return to;
}

void settings_tests () {
    var s = new Session.Settings (fixture ("settings.json"));
    yes (string.joinv (",", s.pinned_apps) == "files,online,music,linux:/usr/share/applications/steam.desktop", "the taskbar's pins");
    yes (s.start_pins.length == 3 && s.start_pins[2].has_prefix ("linux:"), "Start's pins, a Linux program's among them");
    yes (!s.clock_24h && !s.taskbar_labels, "false read as false (not the defaults)");
    yes (s.theme == "Light" && s.accent == "#2E7D32", "the look");
    yes (s.wallpaper == "/home/comrade/Pictures/Wallpapers/harbour.jpg" && s.slideshow && s.slideshow_minutes == 15, "the wallpaper");
    yes (s.desktop_count == 3 && s.desktop_name (0) == "Work" && s.desktop_name (1) == "Desktop 2" && s.desktop_name (2) == "Meetings",
         "virtual desktops, an unnamed one called by its number");
    yes (s.ui_scale == 1.25 && s.reduce_motion && !s.high_contrast, "accessibility");
    yes (s.get_optional ("SkippedVersion") == null, "null reads as unset");
    var w = s.get_object ("Windows");
    yes (w != null && w.get_object_member ("notes").get_double_member ("W") == 640.5, "a saved window place");
    yes (s.get_int ("NightLightKelvin", 6500) == 3000 && s.get_string ("NightLightSchedule") == "hours", "night light");

    var missing = new Session.Settings ("/nonexistent/settings.json");
    yes (string.joinv (",", missing.pinned_apps) == "files,online,video" && !missing.clock_24h && missing.taskbar_labels
         && missing.theme == "Dark" && missing.accent == "#C8102E" && missing.desktop_count == 1,
         "no file: the defaults");
    // the wallpaper until one is chosen: the Cone Nebula, from the installed collection (assets/wallpapers)
    yes (missing.wallpaper == Session.Paths.default_wallpaper () && FileUtils.test (missing.wallpaper, FileTest.EXISTS),
         "the default wallpaper");
    var chosen = new Session.Settings (copy_to_tmp ("settings.json"));
    chosen.set_string ("WallpaperPath", Path.build_filename (Session.Paths.wallpapers_dir (), "left-out-4k.jpg"));
    yes (chosen.wallpaper == Session.Paths.default_wallpaper (), "one the collection no longer has: the default");
    chosen.set_string ("WallpaperPath", "/media/usb/mine.jpg");
    yes (chosen.wallpaper == "/media/usb/mine.jpg", "a picture of one's own, kept while its drive is away");
    var keep = Environment.get_variable ("CRIMSON_WALLPAPERS");
    Environment.set_variable ("CRIMSON_WALLPAPERS", "/nonexistent", true);
    yes (missing.wallpaper == null, "no collection installed: the plain red");
    Environment.set_variable ("CRIMSON_WALLPAPERS", keep, true);
    yes (missing.start_banner && missing.start_section == "redstar" && missing.recent_apps.length == 0 && missing.account_type == "Admin",
         "Start's defaults");

    // a round trip keeps what this desktop doesn't know about
    var path = copy_to_tmp ("settings.json");
    var t = new Session.Settings (path);
    string heard = "";
    t.changed.connect ((k) => heard = k);
    t.set_strv ("PinnedApps", { "files", "terminal" });
    yes (heard == "PinnedApps", "a change is announced");
    t.set_bool ("Clock24h", true);
    try { t.save (); } catch (Error e) { yes (false, "save: " + e.message); }
    var again = new Session.Settings (path);
    yes (string.joinv (",", again.pinned_apps) == "files,terminal" && again.clock_24h, "saved and read back");
    var other = again.get_object ("SomethingANewerShellAdded");
    yes (other != null && other.get_boolean_member ("kept"), "a key it doesn't know is kept");
    yes (again.get_string ("LastUpdateCheck") == "2026-12-01T09:30:00+01:00", "a date is kept as the C# shell wrote it");
    yes (!FileUtils.test (path + ".tmp", FileTest.EXISTS), "no half-written file left");

    // a broken file reads as defaults, and isn't the end of the desktop
    try { FileUtils.set_contents (path, "{ \"PinnedApps\": [ "); } catch (Error e) { }
    yes (string.joinv (",", new Session.Settings (path).pinned_apps) == "files,online,video", "a broken file: the defaults");
}

void apps_tests () {
    // the user's own folder first: its Steam wins over the system's, by file name
    var apps = new Session.Apps ({ fixture ("user-applications"), fixture ("applications") });
    var all = apps.all ();
    string[] names = {};
    foreach (var a in all) names += a.name;
    yes (string.joinv (",", names) == "Crimson Online,Files,Htop,Inkscape,Steam (mine)",
         "the programs by name; hidden ones, links and the system's copy of an overridden one left out");
    var files = apps.find ("files");
    yes (files != null && files.builtin == "files" && files.ours && files.id == "files", "a built-in app by its pin");
    yes (apps.find ("rs:files") == files, "and by Start's pin");
    yes (apps.find ("online") != null && apps.find ("online").name == "Crimson Online", "the browser, by its file name");
    var ink = apps.find ("linux:" + fixture ("applications/org.inkscape.Inkscape.desktop"));
    yes (ink != null && ink.name == "Inkscape" && !ink.ours && ink.id.has_prefix ("linux:"), "another program by its file");
    yes (apps.find ("nothing") == null && apps.find ("linux:/nonexistent.desktop") == null, "a pin for something gone");
    yes (apps.for_window ("org.redstaros.Files") == files, "a window by StartupWMClass");
    yes (apps.for_window ("org.inkscape.Inkscape") == ink, "by the file's name");
    yes (apps.for_window ("", "Inkscape") == ink, "by its last part");
    yes (apps.for_window ("htop") != null && apps.for_window ("htop").name == "Htop", "by the program");
    yes (apps.for_window ("unknown.App") == null, "and none for a stranger");
    yes (Session.Apps.group_of ("Graphics;VectorGraphics;") == "Media" && Session.Apps.group_of ("Network;Game;") == "Games"
         && Session.Apps.group_of ("System;FileTools;") == "System" && Session.Apps.group_of ("") == "Utilities", "Start's groups");
    yes (Session.Apps.group_of ("Network;WebBrowser;") == "Online", "the browser is Online");
    yes (Session.Apps.group_of ("Office;Science;Economy;") == "Economics" && Session.Apps.group_of ("Office;Economy;") == "Economics"
         && Session.Apps.group_of ("Office;Finance;") == "Economics", "Planner, Resources and Council are Economics, though Office too");
    yes (Session.Apps.group_of ("Education;") == "Education" && Session.Apps.group_of ("Education;Geography;Maps;") == "Online"
         && Session.Apps.group_of ("Office;Viewer;Education;Literature;") == "Education", "Lessons and the Archive are Education; Atlas is Online");
    yes (Session.Apps.group_of ("Office;WordProcessor;") == "Office" && Session.Apps.group_of ("Graphics;Viewer;") == "Media",
         "Writer stays in Office; Image Viewer is Media");
    yes (Session.Apps.linux_group ("Office;Finance;") == "Economics" && Session.Apps.linux_group ("Education;Economy;") == "Economics"
         && Session.Apps.linux_group ("Education;Math;") == "Education" && Session.Apps.linux_group ("Office;Spreadsheet;") == "Office",
         "a Linux program's kind, by the same names");
    yes (Session.Apps.linux_group ("Graphics;VectorGraphics;") == "Graphics" && Session.Apps.linux_group ("Network;Game;") == "Internet"
         && Session.Apps.linux_group ("System;Monitor;") == "System Tools" && Session.Apps.linux_group ("Foo;") == "Other",
         "a Linux program's kind");
    yes (Session.Apps.is_ours (files) && !Session.Apps.is_ours (ink), "ours, and not");
    yes (Session.Apps.start_key (files) == "rs:files" && Session.Apps.start_key (ink) == "linux:" + ink.path, "Start's keys");
    yes (apps.find ("linux:Inkscape") == ink, "a Linux program the C# shell kept by name");
    yes (apps.find ("rs:app:crimson-files") == files, "one of ours by its file name");
    var r = Session.Apps.push_front ({ "rs:a", "rs:b", "rs:c" }, "rs:c", 3);
    yes (string.joinv (",", r) == "rs:c,rs:a,rs:b", "recent: again to the front");
    r = Session.Apps.push_front ({ "rs:a", "rs:b", "rs:c" }, "rs:d", 3);
    yes (string.joinv (",", r) == "rs:d,rs:a,rs:b", "recent: the oldest drops off");

    var t = Session.Apps.tokenize ("\"/opt/My App/run\" --name \"a \\\"b\\\"\" %U");
    yes (t.length == 4 && t[0] == "/opt/My App/run" && t[2] == "a \"b\"" && t[3] == "%U", "an Exec line, quoted");
    var c = Session.Apps.command (ink, { "/tmp/a.svg", "/tmp/b.svg" });
    yes (string.joinv (" ", c) == "inkscape /tmp/a.svg /tmp/b.svg", "%F takes every file");
    c = Session.Apps.command (files);
    yes (string.joinv (" ", c) == "crimson-files", "no files: the field code goes");
    var htop = apps.for_window ("htop");
    c = Session.Apps.command (htop);
    yes (c.length == 6 && c[0] == "crimson-terminal" && c[3] == "--" && c[4] == "/usr/bin/htop" && c[5] == "--tree",
         "a terminal program runs in Terminal");
    var steam = apps.find ("linux:" + fixture ("user-applications/steam.desktop"));
    yes (steam != null && string.joinv (" ", Session.Apps.command (steam, { "steam://run/1" })) == "/usr/bin/steam -silent steam://run/1",
         "%U with one address");
}

void search_tests () {
    var apps = new Session.Apps ({ fixture ("applications") }).all ();
    var h = Session.Search.apps (apps, "ink");
    yes (h.length == 1 && h[0].title == "Inkscape" && h[0].kind == "app", "a name's start");
    h = Session.Search.apps (apps, "browser");
    yes (h.length == 1 && h[0].title == "Crimson Online", "what it is (GenericName)");
    h = Session.Search.apps (apps, "folder");
    yes (h.length == 1 && h[0].title == "Files", "a keyword");
    h = Session.Search.apps (apps, "online");
    yes (h.length >= 1 && h[0].title == "Crimson Online", "a word in the name");
    yes (Session.Search.apps (apps, "zzz").length == 0 && Session.Search.apps (apps, "  ").length == 0, "nothing for nothing");
    yes (Session.Search.score (apps[0], "crimson online") == 100, "the whole name counts most");
    // "s": Steam's name starts with it (80), ours only hold it (40), yet ours come first
    h = Session.Search.apps (apps, "s");
    yes (h.length == 4 && h[0].title == "Crimson Online" && h[1].title == "Files" && h[2].title == "Steam" && h[3].title == "Inkscape",
         "ours before any Linux program, however well it matches");

    string a;
    yes (Session.Search.calculate ("12*7", out a) && a == "84", "a sum");
    var st = Session.Search.settings ("wifi");
    yes (st.length > 1 && st[0].title == "Wi-Fi & Network" && st[0].kind == "setting", "a Settings page by a word, first");
    st = Session.Search.settings ("size  TEXT");
    bool found = false;
    foreach (var s in st) if (s.title == "Text size" && s.subtitle == "Settings · Appearance" && s.target == "Appearance/Text size") found = true;
    yes (found, "one setting, by its words in any order");
    st = Session.Search.settings ("swipe");
    yes (st.length > 1 && st[0].title == "Tablet mode" && st.length <= 7, "every page is there");
    yes (Session.Search.settings ("pointer wallpaper").length == 0, "every word has to match");
    yes (Session.Search.settings ("volume").length >= 1 && Session.Search.settings ("x").length == 0, "pages, not for one letter");
    yes (Session.Search.web ("gnu.org").title == "Open gnu.org", "a site");
    yes (Session.Search.web ("red flags").title.has_prefix ("Search the web") && Session.Search.web ("3.5").title.has_prefix ("Search"),
         "anything else is a search");
    yes (Session.Search.calculate ("(3+4)/2", out a) && a == "3.5", "brackets and a half");
    yes (Session.Search.calculate ("1,5 + 1", out a) && a == "2.5", "a decimal comma");
    yes (Session.Search.calculate ("10 % 4", out a) && a == "2", "a remainder");
    yes (Session.Search.calculate ("-2*3", out a) && a == "-6", "a minus sign");
    yes (Session.Search.calculate ("6÷4", out a) && a == "1.5", "a division sign");
    yes (!Session.Search.calculate ("42", out a) && !Session.Search.calculate ("1/0", out a)
         && !Session.Search.calculate ("firefox", out a) && !Session.Search.calculate ("2+", out a), "not sums");
    yes (Session.Search.format (1.0 / 3) == "0.3333333333", "ten decimals at most");

    // files: a little home folder
    string home;
    try { home = DirUtils.make_tmp ("shell-home-XXXXXX"); } catch (Error e) { error ("tmp: %s", e.message); }
    foreach (var d in new string[] { "Documents/Reports", "node_modules/report-lib", ".hidden" })
        DirUtils.create_with_parents (Path.build_filename (home, d), 0700);
    try {
        FileUtils.set_contents (Path.build_filename (home, "Documents/Reports/annual report.odt"), "x");
        FileUtils.set_contents (Path.build_filename (home, "Documents/report.txt"), "x");
        FileUtils.set_contents (Path.build_filename (home, ".hidden/report-secret.txt"), "x");
    } catch (Error e) { }
    var idx = new Session.FileIndex (home);
    idx.build_now ();
    var f = idx.find ("report");
    string[] got = {};
    foreach (var x in f) got += x.kind + ":" + x.title;
    yes (string.joinv (",", got) == "folder:Reports,file:report.txt,file:annual report.odt",
         "names that start with it first, the shortest first (" + string.joinv (",", got) + ")");
    bool skipped = true;
    foreach (var x in f) if (x.title == "report-lib" || x.title == "report-secret.txt") skipped = false;
    yes (skipped, "and nothing from inside a build or hidden folder");
    yes (f.length > 0 && f[0].subtitle == "Folder · " + Path.build_filename (home, "Documents"), "it says where");
    yes (idx.find ("r").length == 0, "one letter is too little");
}

void windows_tests () {
    var comp = new Session.Comp (null);
    int changes = 0;
    comp.windows.changed.connect (() => changes++);
    comp.handle ("window\t4294967297\t-\t120\torg.redstaros.Files\tHome — Files");
    comp.handle ("window\t6291459\tM\t340\tfirefox\tNews\twith a tab");
    comp.handle ("window\t4294967298\tm\t121\torg.inkscape.Inkscape\tDrawing");
    var all = comp.windows.all ();
    yes (all.length == 3 && all[0].native && !all[1].native && all[1].title == "News\twith a tab", "windows, native and X11");
    yes (all[1].maximized && all[2].minimized && !all[0].minimized && all[0].pid == 120, "their states");
    comp.handle ("window\t4294967297\t-\t120\torg.redstaros.Files\tDocuments — Files");
    yes (comp.windows.all ().length == 3 && comp.windows.all ()[0].title == "Documents — Files", "a new title, same place");
    comp.handle ("active\t6291459");
    comp.handle ("stack\t6291459\t4294967298");
    yes (comp.windows.active == 6291459, "the active one");
    var used = comp.windows.by_use ();
    yes (used.length == 3 && used[0].id == 6291459 && used[1].id == 4294967298 && used[2].id == 4294967297, "most recently used first");
    comp.handle ("gone\t6291459");
    yes (comp.windows.all ().length == 2 && comp.windows.get_by_id (6291459) == null, "a window gone");
    yes (changes == 7, "each change announced");
    string heard = "";
    comp.key.connect ((n, d) => heard = n + "|" + d);
    comp.handle ("key\tscreenshot-window\t10,20 300x200");
    yes (heard == "screenshot-window|10,20 300x200", "a shortcut, with its detail");
    comp.handle ("token\ttaskbar\t4294967300");
    yes (comp.id_of_token ("taskbar") == 4294967300 && comp.id_of_token ("start") == 0, "the desktop's own windows by token");
    yes (Session.Comp.TOKEN_MARK.length == 6 && Session.Comp.TOKEN_MARK.has_suffix ("rs:"), "the token mark is redstar-comp's");
    yes (Session.Comp.role_line ("dock", 42, "Taskbar\tx", 0, 0, 0, 48) == "role\tdock\t42\tTaskbar x\t0\t0\t0\t48", "a role");
}

void switching_tests () {
    var comp = new Session.Comp (null);
    comp.handle ("desktops\t2\t0");
    comp.handle ("window\t4294967297\t-\t1\tfiles\tFiles");
    comp.handle ("window\t4294967298\t-\t2\tnotes\tNotes");
    comp.handle ("window\t4294967299\t-\t3\tclock\tClock");
    comp.handle ("window\t4294967300\t-\t4\tmusic\tMusic");
    comp.handle ("on-desktop\t4294967299\t1");
    comp.handle ("on-desktop\t4294967300\t-1");
    comp.handle ("stack\t4294967298\t4294967299\t4294967300\t4294967297");
    var at = Session.Switching.alt_tab (comp.windows, comp.desktops);
    yes (at.length == 3 && at[0].title == "Notes" && at[1].title == "Music" && at[2].title == "Files",
         "Alt+Tab: this desktop's windows (and those on every one), last used first");
    yes (Session.Switching.alt_tab (comp.windows, comp.desktops, true).length == 4, "or every desktop's");
    yes (Session.Switching.start (3, false) == 1 && Session.Switching.start (3, true) == 2 && Session.Switching.start (1, false) == 0,
         "it starts on the one used before, or (Shift) the oldest");
    yes (Session.Switching.step (2, 1, 3) == 0 && Session.Switching.step (0, -1, 3) == 2 && Session.Switching.step (0, 1, 0) == 0,
         "and steps round the end");
    var tv = Session.Switching.on_desktop (comp.windows, comp.desktops, 1);
    yes (tv.length == 2 && tv[0].title == "Clock" && tv[1].title == "Music", "Task View: a desktop's windows, in the taskbar's order");
    var own = Session.Switching.only_on (comp.windows, comp.desktops, 1);
    yes (own.length == 1 && own[0].title == "Clock", "its own, for its picture");

    int w;
    yes (Session.Switching.wall_columns (6, 1280, 520, 22, 7, 38, 460, out w) == 3 && w > 300 && w <= 460,
         "Task View's wall: six windows in three columns at 1440 x 900");
    yes (Session.Switching.wall_columns (2, 1280, 520, 22, 7, 38, 460, out w) == 2 && w == 460, "two side by side, no wider than the cap");
    yes (Session.Switching.wall_columns (1, 1280, 520, 22, 7, 38, 460, out w) == 1, "one alone");
    int c12 = Session.Switching.wall_columns (12, 1280, 520, 22, 7, 38, 460, out w);
    yes (c12 >= 4 && ((12 + c12 - 1) / c12) * ((w - 14) * 10 / 16 + 45) + 22 * ((12 + c12 - 1) / c12 - 1) <= 520,
         "twelve all fit without scrolling");
    yes (Session.Switching.wall_columns (0, 1280, 520, 22, 7, 38, 460, out w) == 1 && w == 460, "nothing open: one column");
    var so = Session.Switching.stack_order (4, 6, 4);
    yes (so.length == 4 && so[0] == 4 && so[1] == 5 && so[2] == 0 && so[3] == 1, "Stack: the chosen at the front, the next behind, round the end");
    int pw, ph;
    Session.Switching.stack_picture (1920, 1080, out pw, out ph);
    yes (pw > 1000 && ph > 560 && pw < 1920 && ph < 1080, "Stack: the front window takes up most of a 1920 x 1080 screen");
    Session.Switching.stack_picture (800, 600, out pw, out ph);
    yes (pw == 600 && ph == 400, "and is never smaller than 600 x 400");
    yes (Session.Switching.stack_order (0, 2, 7).length == 2 && Session.Switching.stack_order (0, 0, 7).length == 0, "no deeper than there are windows");
}

void desktops_tests () {
    var path = copy_to_tmp ("settings.json");
    var s = new Session.Settings (path);
    var d = new Session.Desktops (s);
    string[] sent = {};
    d.request.connect ((l) => sent += l);
    int switched = -1;
    d.switched.connect ((n) => switched = n);
    // the compositor starts with one: the desktop asks for the three there were last time
    d.handle ("desktops\t1\t0");
    yes (sent.length == 1 && sent[0] == "desktops\t3" && d.count == 3, "as many desktops as last time");
    yes (d.name (0) == "Work" && d.name (1) == "Desktop 2", "with their names");
    d.handle ("on-desktop\t11\t0");
    d.handle ("on-desktop\t12\t1");
    d.handle ("on-desktop\t13\t2");
    d.handle ("on-desktop\t14\t-1");
    yes (d.desk_of (12) == 1 && d.is_on (14, 2) && !d.is_on (12, 0) && d.desk_of (99) == 0, "where each window is");
    d.switch_to (2);
    yes (sent[sent.length - 1] == "desktop\t2" && d.current == 2 && switched == 2, "switching");
    d.switch_to (7);
    yes (d.current == 2, "not to one that isn't there");

    var plan = Session.Desktops.close_plan (d.table (), 1);
    yes (plan.size () == 2 && plan.lookup ("12") == 0 && plan.lookup ("13") == 1 && !plan.contains ("14") && !plan.contains ("11"),
         "closing the middle one: its windows go left, the next ones down one");
    plan = Session.Desktops.close_plan (d.table (), 0);
    yes (plan.size () == 2 && !plan.contains ("11") && plan.lookup ("12") == 0, "closing the first: its windows stay first");
    yes (Session.Desktops.current_after_close (2, 1) == 1 && Session.Desktops.current_after_close (0, 1) == 0
         && Session.Desktops.current_after_close (0, 0) == 0, "which is shown after");

    d.close (0);
    yes (d.count == 2 && d.current == 1 && d.desk_of (13) == 1 && d.desk_of (12) == 0, "closed");
    var again = new Session.Settings (path);
    yes (again.desktop_count == 2 && again.desktop_name (0) == "Desktop 1" && again.desktop_name (1) == "Meetings",
         "the count and the names that are left are kept");
    d.rename (0, "Games");
    yes (new Session.Settings (path).desktop_name (0) == "Games", "a new name kept");
    d.rename (0, "Desktop 1");
    yes (new Session.Settings (path).get_strv ("DesktopNames")[0] == "", "its own number is no name");
    yes (d.add () == 2 && d.count == 3, "one more");
}

void tasks_tests () {
    var apps = new Session.Apps ({ fixture ("applications") });
    var comp = new Session.Comp (null);
    comp.handle ("window\t4294967297\t-\t1\torg.inkscape.Inkscape\tPoster.svg");
    comp.handle ("window\t4294967298\tm\t2\torg.redstaros.Files\tDocuments");
    comp.handle ("window\t4294967299\t-\t3\torg.inkscape.Inkscape\tLeaflet.svg");
    comp.handle ("window\t6291459\t-\t4\tstrange-app\tSomething");
    comp.handle ("on-desktop\t4294967299\t1");
    var pins = new string[] { "files", "online", "gone-app", "files" };
    var t = Session.Tasks.build (pins, comp.windows.all (), apps, comp.desktops);
    string[] keys = {};
    foreach (var x in t) keys += "%s:%u".printf (x.key, x.windows.length);
    yes (string.joinv (",", keys) == "files:1,online:0,linux:%s:1,window:strange-app:1".printf (fixture ("applications/org.inkscape.Inkscape.desktop")),
         "pins first (once each, a gone one left out), then running programs; only this desktop's windows (" + string.joinv (",", keys) + ")");
    yes (t[0].pinned && !t[2].pinned && t[3].app == null && t[3].name == "Something", "an unknown program's button says its window's title");
    yes (Session.Tasks.click_action (t[1], 0) == "launch", "nothing open: a click opens it");
    yes (Session.Tasks.click_action (t[0], 0) == "activate", "a minimised window comes back");
    yes (Session.Tasks.click_action (t[2], 4294967297) == "minimize", "the active one goes down");
    comp.handle ("on-desktop\t4294967299\t0");
    t = Session.Tasks.build (pins, comp.windows.all (), apps, comp.desktops);
    yes (t[2].windows.length == 2 && Session.Tasks.click_action (t[2], 4294967297) == "choose", "several windows: a list to choose from");

    // dragging a pinned button: places count the buttons; a gone program's pin stays put, a repeat goes
    var inkscape = "linux:" + fixture ("applications/org.inkscape.Inkscape.desktop");
    pins = { "files", "online", "gone-app", "files", inkscape };
    var moved = Session.Tasks.move_pin (pins, apps, "files", 2);
    yes (string.joinv (",", moved) == "online,gone-app,%s,files".printf (inkscape),
         "dragged to the end: after the last button, the repeat gone (" + string.joinv (",", moved) + ")");
    moved = Session.Tasks.move_pin (pins, apps, inkscape, 0);
    yes (string.joinv (",", moved) == "%s,files,online,gone-app,files".printf (inkscape), "dragged to the front: before the first button");
    moved = Session.Tasks.move_pin (pins, apps, "online", 0);
    yes (string.joinv (",", moved) == "online,files,gone-app,files,%s".printf (inkscape), "one place left (another's repeat kept)");
    t = Session.Tasks.build (moved, {}, apps, null);
    yes (t.length == 3 && t[0].key == "online" && t[1].key == "files", "and built in that order");
    var was = string.joinv (",", pins);
    yes (string.joinv (",", Session.Tasks.move_pin (pins, apps, "files", 0)) == was
         && string.joinv (",", Session.Tasks.move_pin (pins, apps, "files", 3)) == was
         && string.joinv (",", Session.Tasks.move_pin (pins, apps, "gone-app", 0)) == was
         && string.joinv (",", Session.Tasks.move_pin (pins, apps, "htop", 1)) == was,
         "nowhere new, out of range, or not pinned: the pins as they were");
}

void status_tests () {
    string root;
    try { root = DirUtils.make_tmp ("shell-sys-XXXXXX"); } catch (Error e) { error ("tmp: %s", e.message); }
    var net = Path.build_filename (root, "net");
    var power = Path.build_filename (root, "power");
    try {
        foreach (var d in new string[] { "net/lo", "net/enp3s0", "net/wlan0/wireless", "net/virbr0/bridge", "power/AC", "power/BAT0", "power/hidpp_battery_0" })
            DirUtils.create_with_parents (Path.build_filename (root, d), 0700);
        FileUtils.set_contents (Path.build_filename (net, "lo/operstate"), "unknown\n");
        FileUtils.set_contents (Path.build_filename (net, "enp3s0/operstate"), "down\n");
        FileUtils.set_contents (Path.build_filename (net, "wlan0/operstate"), "down\n");
        FileUtils.set_contents (Path.build_filename (net, "virbr0/operstate"), "up\n");
        yes (Session.Status.network_kind (net) == "offline", "a virtual bridge alone isn't a connection");
        FileUtils.set_contents (Path.build_filename (net, "enp3s0/operstate"), "up\n");
        yes (Session.Status.network_kind (net) == "wired", "a cable");
        FileUtils.set_contents (Path.build_filename (net, "wlan0/operstate"), "up\n");
        yes (Session.Status.network_kind (net) == "wifi", "Wi-Fi wins");
        yes (Session.Status.network_kind ("/nonexistent") == "offline", "no folder: offline");

        FileUtils.set_contents (Path.build_filename (power, "AC/type"), "Mains\n");
        FileUtils.set_contents (Path.build_filename (power, "hidpp_battery_0/type"), "Battery\n");
        FileUtils.set_contents (Path.build_filename (power, "hidpp_battery_0/scope"), "Device\n");
        FileUtils.set_contents (Path.build_filename (power, "hidpp_battery_0/capacity"), "12\n");
        bool charging;
        yes (Session.Status.battery (out charging, power) == -1, "a mouse's battery isn't the computer's");
        FileUtils.set_contents (Path.build_filename (power, "BAT0/type"), "Battery\n");
        FileUtils.set_contents (Path.build_filename (power, "BAT0/capacity"), "87\n");
        FileUtils.set_contents (Path.build_filename (power, "BAT0/status"), "Charging\n");
        yes (Session.Status.battery (out charging, power) == 87 && charging, "the battery, charging");
    } catch (Error e) { yes (false, "status: " + e.message); }
    yes (Session.Status.parse_volume ("Volume: front-left: 32768 /  50% / -18.06 dB,   front-right: 32768 /  50% / -18.06 dB") == 50,
         "pactl's volume");
    yes (Session.Status.parse_volume ("Connection failure") == -1, "no sound server");
    yes (Session.Status.parse_mute ("Mute: yes\n") && !Session.Status.parse_mute ("Mute: no"), "muted or not");
    yes (Session.SoundVolume.concerns ("Event 'change' on sink #45") && Session.SoundVolume.concerns ("Event 'change' on server #4294967295")
         && !Session.SoundVolume.concerns ("Event 'new' on client #84") && !Session.SoundVolume.concerns ("Event 'change' on sink-input #90"),
         "an output's change, and not what reading the volume causes");
    yes (Session.Status.volume_icon (50, false) == "audio-volume-medium-symbolic" && Session.Status.volume_icon (80, true) == "audio-volume-muted-symbolic",
         "the volume's icon");
    yes (Session.Status.battery_icon (87, true) == "battery-level-90-charging-symbolic", "the battery's icon");
}

void layout_tests () {
    var l = new Session.Layout (copy_to_tmp ("desktop.json"));
    int w, h, icon;
    l.cell_size (out w, out h, out icon);
    yes (l.size == 2 && w == 116 && icon == 80 && !l.auto_arrange, "the icons' size, as the C# shell wrote it");
    var at = l.place ({ "Projects", "Notes.txt", "New.pdf", "Off the grid.png" }, 4, 6);
    yes (at.lookup ("Projects") == 0 && at.lookup ("Notes.txt") == 4, "each where it was kept (column 1 is 4 down)");
    yes (at.lookup ("New.pdf") == 1 && at.lookup ("Off the grid.png") == 2, "new ones, and one off the grid, in the first free places");
    l.keep ("New.pdf", 3, 2);
    try { l.save (); } catch (Error e) { yes (false, "save: " + e.message); }
    var again = new Session.Layout (l.path);
    yes (again.place ({ "New.pdf" }, 4, 6).lookup ("New.pdf") == 3 * 4 + 2, "a dropped icon stays");
    string text = "";
    try { FileUtils.get_contents (l.path, out text); } catch (Error e) { }
    yes (text.contains ("\"SomethingNewer\":42"), "what it doesn't know is kept");
    again.auto_arrange = true;
    yes (again.place ({ "B", "New.pdf" }, 4, 6).lookup ("New.pdf") == 1, "auto arrange: in order, no gaps");
}

void desktop_icon_tests () {
    // the home folder and the Trash: the Trash by default, both kept in desktop.json, older files unchanged
    var l = new Session.Layout (copy_to_tmp ("desktop.json"));
    yes (l.show_trash && !l.show_home && string.joinv (",", l.system_names ()) == "/trash", "a file without SystemIcons: the Trash only");
    l.show_home = true;
    l.show_trash = false;
    try { l.save (); } catch (Error e) { yes (false, "save: " + e.message); }
    var again = new Session.Layout (l.path);
    yes (again.show_home && !again.show_trash && again.system_names ()[0] == Session.Layout.HOME, "which are shown, kept");

    // a 3-row grid: a b c down the first column, d e down the second
    var at = new HashTable<string, int> (str_hash, str_equal);
    string[] names = { "a", "b", "c", "d", "e" };
    for (int i = 0; i < names.length; i++) at.insert (names[i], i);
    yes (Session.Layout.next_to (at, null, 0, 1, 3) == "a", "nothing chosen: an arrow chooses the first");
    yes (Session.Layout.next_to (at, "a", 0, 1, 3) == "b" && Session.Layout.next_to (at, "b", 0, -1, 3) == "a", "down and up");
    yes (Session.Layout.next_to (at, "b", 1, 0, 3) == "e" && Session.Layout.next_to (at, "c", 1, 0, 3) == "e", "right: the same row, else the nearest");
    yes (Session.Layout.next_to (at, "c", 0, 1, 3) == null && Session.Layout.next_to (at, "a", -1, 0, 3) == null, "nothing that way: stays");

    // dragging b and d together, holding b, to column 2 row 1: d keeps its place beside it
    l.keep_group (at, { "b", "d" }, "b", 2, 1, 3, 4);
    var now = l.place (names, 3, 4);
    yes (now.lookup ("b") == 2 * 3 + 1 && now.lookup ("d") == 3 * 3 + 0, "dragged together, kept together");
    l.keep_group (at, { "b", "d" }, "b", 3, 2, 3, 4);
    now = l.place (names, 3, 4);
    yes (now.lookup ("b") == 3 * 3 + 2 && now.lookup ("d") == 3 * 3 + 1, "one past the edge stays at it");
    var arranged = new Session.Layout (copy_to_tmp ("desktop.json"));
    arranged.arrange (true);
    arranged.keep_group (at, { "e" }, "e", 3, 0, 3, 4);
    now = arranged.place (names, 3, 4);
    yes (!arranged.auto_arrange && now.lookup ("e") == 9 && now.lookup ("a") == 0 && now.lookup ("d") == 3, "dragged with auto arrange on: it goes off, the rest stay");

    // typing a name's first letters
    string[] labels = { "Bank", "Budget.ods", "notes.txt", "Banner.png" };
    yes (Session.Layout.find_typed (labels, "bu") == 1 && Session.Layout.find_typed (labels, "NO") == 2, "the first starting with what's typed");
    yes (Session.Layout.find_typed (labels, "b", 0) == 1 && Session.Layout.find_typed (labels, "bb", 1) == 3
         && Session.Layout.find_typed (labels, "b", 3) == 0, "one letter again: the next starting with it, round again");
    yes (Session.Layout.find_typed (labels, "x") == -1, "nothing starts so");

    // the Trash: counted, emptied, its notes with it
    try {
        var trash = DirUtils.make_tmp ("shell-trash-XXXXXX");
        DirUtils.create_with_parents (Path.build_filename (trash, "files", "old folder", "inside"), 0700);
        DirUtils.create_with_parents (Path.build_filename (trash, "info"), 0700);
        FileUtils.set_contents (Path.build_filename (trash, "files", "a.txt"), "a");
        FileUtils.set_contents (Path.build_filename (trash, "files", "old folder", "inside", "b.txt"), "b");
        FileUtils.set_contents (Path.build_filename (trash, "info", "a.txt.trashinfo"), "[Trash Info]\nPath=/home/me/a.txt\n");
        FileUtils.set_contents (Path.build_filename (trash, "info", "gone.trashinfo"), "[Trash Info]\n");
        yes (Session.Trash.count (trash) == 2, "the Trash's count");
        yes (Session.Trash.empty (trash) == 0 && Session.Trash.count (trash) == 0, "emptied");
        yes (!FileUtils.test (Path.build_filename (trash, "info", "a.txt.trashinfo"), FileTest.EXISTS)
             && !FileUtils.test (Path.build_filename (trash, "info", "gone.trashinfo"), FileTest.EXISTS), "its notes too");
        yes (Session.Trash.count (Path.build_filename (trash, "nothing")) == 0 && Session.Trash.empty (Path.build_filename (trash, "nothing")) == 0,
             "no Trash yet: empty");
    } catch (Error e) { yes (false, "the Trash: " + e.message); }
}

void shell_settings_tests () {
    // what Settings reads and changes over the bus, on a copy of the C# shell's file
    var tmp = Path.build_filename (Environment.get_tmp_dir (), "shell-settings-%d.json".printf ((int) Posix.getpid ()));
    try {
        string text;
        FileUtils.get_contents (fixture ("settings.json"), out text);
        FileUtils.set_contents (tmp, text);
    } catch (Error e) { yes (false, "a copy of the settings: " + e.message); return; }
    var file = new Session.Settings (tmp);
    var apps = new Session.Apps ({ fixture ("applications") });
    var shared = new Session.ShellSettings (file, apps);
    shared.fonts = { "Inter", "Noto Sans" };
    shared.sound_themes = { "modern-minimal-ui\tModern Minimal UI", "crimson-banner\tCrimson Banner" };
    var all = shared.all ();
    yes (all.lookup ("Theme") == "Light" && all.lookup ("Accent") == "#2E7D32" && all.lookup ("Clock24h") == "false",
         "GetSettings: the file's values, as Settings reads them");
    yes (all.lookup ("UiScale") == "1.25" && all.lookup ("NightLightKelvin") == "3000" && all.lookup ("UiFontSize") == "14",
         "numbers as the C# shell wrote them, and a missing key as its default");
    yes (all.lookup ("VoiceAssistantButton") == "true" && shared.check ("VoiceAssistantButton", "yes") != null,
         "the microphone is shown by default and takes a boolean");
    yes (all.lookup ("TaskbarPin.files") == "true" && all.lookup ("TaskbarPinLabel.files") != null,
         "our apps' taskbar pins");
    yes (all.lookup ("SoundThemeLabel.crimson-banner") == "Crimson Banner", "the sound themes' names");
    yes (shared.check ("Theme", "Purple") != null && shared.check ("Nonsense", "1") != null && shared.check ("Clock24h", "yes") != null,
         "SetSetting: a value a key doesn't take, a key there isn't, refused");
    yes (shared.check ("Accent", "#107c10") == null && shared.check ("Accent", "#123456") != null,
         "accents from the list, not one too dark to show");
    yes (shared.check ("Accent", "#b0306a") == null && shared.check ("Accent", "#FFEB3B") != null
         && shared.check ("Accent", "crimson") != null, "a theme pack's accent, if white text on it reads");
    yes (Session.ShellSettings.TASKBAR_OPACITY_MIN == Crimson.ThemePack.GLASS_OPACITY_MIN, "packs' glass as faint as Settings' at most");
    yes (shared.check ("UiFont", "Inter") == null && shared.check ("UiFont", "Comic Sans") != null && shared.check ("UiFont", "") == null,
         "a font that's installed, or the theme's");
    yes (shared.check ("NightLightKelvin", "1000") != null && shared.check ("NightLightKelvin", "4000") == null, "night light's range");
    yes (all.lookup ("TaskbarPosition") == "bottom" && shared.check ("TaskbarPosition", "left") == null
         && shared.check ("TaskbarPosition", "middle") != null, "the taskbar's position: the bottom at first, the four edges only");
    yes (all.lookup ("TaskbarOpacity") == "60" && shared.check ("TaskbarOpacity", "30") == null && shared.check ("TaskbarOpacity", "100") == null
         && shared.check ("TaskbarOpacity", "29") != null && shared.check ("TaskbarOpacity", "101") != null
         && shared.check ("TaskbarOpacity", "half") != null, "the taskbar's opacity: 60% at first, 30 to 100 only");
    yes (all.lookup ("GlassBlur") == "50" && shared.check ("GlassBlur", "0") == null && shared.check ("GlassBlur", "100") == null
         && shared.check ("GlassBlur", "-5") != null && shared.check ("GlassBlur", "101") != null
         && shared.check ("GlassBlur", "soft") != null, "the glass's blur: 50% at first, 0 to 100 only");
    yes (all.lookup ("TaskbarTint") == "" && shared.check ("TaskbarTint", "") == null && shared.check ("TaskbarTint", "accent") == null
         && shared.check ("TaskbarTint", "#1a2b3c") == null && shared.check ("TaskbarTint", "#ABCDEF") == null
         && shared.check ("TaskbarTint", "#ABC") != null && shared.check ("TaskbarTint", "#ABCDEG") != null
         && shared.check ("TaskbarTint", "red") != null && shared.check ("TaskbarTint", "#ABCDEF80") != null,
         "the taskbar's tint: the smoked glass at first, the accent, or any colour as #RRGGBB");
    yes (all.lookup ("WindowChrome") == "metal" && shared.check ("WindowChrome", "glass") == null
         && shared.check ("WindowChrome", "Glass") != null && shared.check ("WindowChrome", "plastic") != null,
         "the title bars: brushed metal at first, or glass");
    yes (all.lookup ("AltTabStyle") == "standard" && shared.check ("AltTabStyle", "stack") == null
         && shared.check ("AltTabStyle", "flip") != null, "Alt+Tab's style: the row at first, or the stack");
    try {
        yes (shared.set ("VoiceAssistantButton", "false") && shared.set ("Clock24h", "true") && shared.set ("UiFontSize", "16") && shared.set ("UiScale", "1.5")
             && shared.set ("Accent", "#107c10") && shared.set ("UiFont", "") && shared.set ("TaskbarPin.files", "false")
             && shared.set ("TaskbarPosition", "top") && shared.set ("TaskbarTint", "#1a2b3c"),
             "changes made");
        yes (!shared.set ("Theme", "Purple"), "a refused one changes nothing");
        var again = new Session.Settings (tmp);
        yes (again.clock_24h && again.get_int ("UiFontSize") == 16 && again.ui_scale == 1.5 && again.accent == "#107C10",
             "and saved with the types the C# shell uses (true, 16, 1.5; the accent in capitals)");
        yes (!again.get_bool ("VoiceAssistantButton", true) && again.get_bool ("TaskViewButton", true),
             "hiding the microphone survives a reload independently of Task View");
        yes (again.taskbar_edge == Session.TaskbarEdge.TOP, "the taskbar's new edge, as the desktop reads it");
        yes (again.get_optional ("TaskbarTint") == "#1A2B3C" && shared.get ("TaskbarTint") == "#1A2B3C",
             "the taskbar's tint, in capitals");
        yes (shared.set ("TaskbarTint", "accent") && shared.get ("TaskbarTint") == "accent"
             && shared.set ("TaskbarTint", "") && shared.get ("TaskbarTint") == "" && !shared.set ("TaskbarTint", "#12345"),
             "the tint follows the accent, goes back to the smoked glass, and refuses a broken colour");
        yes (again.get_optional ("UiFont") == null && !("files" in again.pinned_apps) && "online" in again.pinned_apps,
             "an emptied choice as unset, and the pin taken off");
        yes (shared.get ("DoNotDisturb") == "false" && shared.set ("DoNotDisturb", "true")
             && new Session.Settings (tmp).get_bool ("DoNotDisturb"), "do not disturb is kept for the next sign-in");
        yes (shared.set ("AccountType", "Child") && shared.get ("AccountType") == "Child" && shared.check ("AccountType", "Developer") != null,
             "an administrator's or a child's account");
        file.set_string ("AccountType", "Developer");
        yes (shared.get ("AccountType") == "Admin", "an older desktop's developer account is an administrator's");
        yes (shared.set_night_hours ("22:30", "06:15") && !shared.set_night_hours ("25:00", "06:00")
             && new Session.Settings (tmp).get_string ("NightLightFrom") == "22:30", "night light's hours");
    } catch (Error e) { yes (false, "saving: " + e.message); }
    var view = shared.overview ("26.12.0");
    yes (view.lookup ("InstalledVersion") == "26.12.0" && view.lookup ("AccountName") == Environment.get_user_name (),
         "SettingsOverview: this desktop's version (not the system's name)");
    yes (shared.all ().lookup ("HasLockPassword") == "false" && shared.all ().lookup ("SystemAuthAvailable") == "false", "no lock password, no PAM");
    file.set_string ("PasswordHash", "x");
    shared.system_auth_available = true;
    yes (shared.all ().lookup ("HasLockPassword") == "true" && shared.all ().lookup ("SystemAuthAvailable") == "true", "a lock password and PAM");
    yes ("Startpage" in view.lookup ("BrowserSearchEngines").split ("\n"), "the browser's search engines");
    yes (view.lookup ("AvatarChoices") == Session.Paths.avatars_dir () && view.contains ("AvatarPath"),
         "SettingsOverview: the folder of account pictures to choose from");
    yes (Crimson.SettingsIndex.PAGES.length == 26 && Session.ShellSettings.ACCENTS.length == 7, "every page, every accent");
    yes (shared.get ("MouseSpeed") == "100" && shared.get ("NaturalScrolling") == "false"
         && shared.check ("MouseSpeed", "125") == null && shared.check ("MouseSpeed", "0") != null,
         "mouse defaults and speed choices");
    yes ("UiFont\tInter" in shared.appearance (false) && "SoundTheme\tcrimson-banner\tCrimson Banner" in shared.appearance (true)
         && !("SoundTheme\tcrimson-banner\tCrimson Banner" in shared.appearance (false)), "the appearance choices");
    FileUtils.remove (tmp);
}

void tablet_tests () {
    var s = new Session.Settings (Path.build_filename (Environment.get_tmp_dir (), "shell-tablet-%d.json".printf ((int) Posix.getpid ())));
    var t = new Session.TabletMode (s);
    int heard = 0;
    t.changed.connect (() => heard++);
    var comp = new Session.Comp (null);
    comp.tablet_hardware.connect ((touch, reports, folded) => t.hardware (touch, reports, folded));
    yes (!t.on && t.comp_line () == "tablet\toff" && t.action_for ("left") == "none" && !t.keyboard, "tablet mode: off to begin with");
    comp.handle ("tablet-hardware\t1\t1\t0");
    yes (!t.on && t.touchscreen && t.reports && heard == 1, "tablet mode: a touchscreen alone doesn't turn it on");
    comp.handle ("tablet-hardware\t1\t1\t0");
    comp.handle ("tablet-hardware\t1");
    yes (heard == 1, "tablet mode: the same again, or a short line, is no news");
    comp.handle ("tablet-hardware\t1\t1\t1");
    yes (t.on && t.fills && t.large_controls && t.keyboard && t.comp_line () == "tablet\ton\t1\tlrtb", "tablet mode: folded, it's on");
    yes (t.action_for ("left") == "task-view" && t.action_for ("right") == "sidebar" && t.action_for ("top") == "desktop"
         && t.action_for ("bottom") == "start" && t.action_for ("middle") == "none", "tablet mode: what each edge opens");
    yes (!t.toggle () && !t.on && s.get_string ("TabletMode", "auto") == "auto", "tablet mode: turned off by hand, still Automatic");
    comp.handle ("tablet-hardware\t1\t1\t0");
    comp.handle ("tablet-hardware\t1\t1\t1");
    yes (t.on, "tablet mode: folding it again turns it back on");
    s.set_string ("TabletEdgeTop", "none");
    s.set_string ("TabletEdgeLeft", "keyboard");
    s.set_bool ("TabletFill", false);
    s.set_bool ("TabletControls", false);
    s.set_bool ("TabletKeyboard", false);
    t.evaluate ();
    yes (t.comp_line () == "tablet\ton\t0\tlrb" && !t.large_controls && !t.keyboard && t.action_for ("left") == "keyboard",
         "tablet mode: each choice of its page");
    s.set_string ("TabletMode", "off");
    t.evaluate ();
    yes (!t.on, "tablet mode: Off, though folded");
    yes (t.toggle () && t.on && s.get_string ("TabletMode", "") == "on", "tablet mode: by hand from Off, it's the setting that changes");
    comp.handle ("tablet-hardware\t0\t0\t0");
    yes (t.on, "tablet mode: On, with nothing to fold");
    s.set_bool ("OnScreenKeyboardAuto", true);
    s.set_string ("TabletMode", "off");
    t.evaluate ();
    yes (t.keyboard, "the on-screen keyboard Accessibility turns on stays outside tablet mode");
    var shared = new Session.ShellSettings (s, new Session.Apps ());
    yes (shared.get ("TabletEdgeRight") == "sidebar" && shared.check ("TabletEdgeRight", "keyboard") == null
         && shared.check ("TabletEdgeRight", "format-disk") != null && shared.check ("TabletMode", "maybe") != null,
         "tablet mode: only choices there are");
}

void put_file (string path, string text) {
    try { FileUtils.set_contents (path, text); } catch (Error e) { yes (false, "writing " + path); }
}

void autostart_tests () {
    // the person's folder and a system folder, the person's file of a name winning
    var dir = Path.build_filename (Environment.get_tmp_dir (), "shell-autostart-%d".printf ((int) Posix.getpid ()));
    var user = Path.build_filename (dir, "user"), sys = Path.build_filename (dir, "system");
    DirUtils.create_with_parents (user, 0700);
    DirUtils.create_with_parents (sys, 0700);
    put_file (Path.build_filename (sys, "agent.desktop"), "[Desktop Entry]\nType=Application\nName=Agent\nExec=agent --start\n");
    put_file (Path.build_filename (sys, "gnomeonly.desktop"), "[Desktop Entry]\nName=Only GNOME\nExec=g\nOnlyShowIn=GNOME;\n");
    put_file (Path.build_filename (sys, "ours.desktop"), "[Desktop Entry]\nName=Old shell\nExec=redstar-shell\n");
    put_file (Path.build_filename (user, "mine.desktop"), "[Desktop Entry]\nName=Mine\nComment=My own\nExec=sh -c true\n");
    put_file (Path.build_filename (user, "off.desktop"), "[Desktop Entry]\nName=Off\nExec=off\nX-GNOME-Autostart-enabled=false\n");
    var a = new Session.Autostart (user, { sys });
    var all = a.all ();
    yes (all.length == 5 && all[0].name == "Agent" && all[2].name == "Off", "the sign-in programs, by name");
    Session.StartupEntry? agent = null, mine = null, gnome = null;
    foreach (var e in all) {
        if (e.file_name == "agent.desktop") agent = e;
        if (e.file_name == "mine.desktop") mine = e;
        if (e.file_name == "gnomeonly.desktop") gnome = e;
    }
    yes (mine.user_file && !mine.has_system_file && mine.comment == "My own", "the person's own entry");
    yes (!gnome.runs_here ({ "CrimsonBanner" }) && gnome.runs_here ({ "GNOME" }), "OnlyShowIn");
    var run = a.to_run ();
    string names = "";
    foreach (var e in run.data) names += e.file_name + " ";
    yes (names == "agent.desktop mine.desktop ", "what starts here: not switched off, not another desktop's, not the old shell");
    try {
        a.set_enabled (agent, false);
        yes (FileUtils.test (Path.build_filename (user, "agent.desktop"), FileTest.EXISTS), "switching a system entry off writes the person's copy");
        all = a.all ();
        foreach (var e in all) if (e.file_name == "agent.desktop") agent = e;
        yes (agent.hidden && agent.user_file && agent.has_system_file && agent.exec == "agent --start", "which hides it");
        a.set_enabled (agent, true);
        yes (!FileUtils.test (Path.build_filename (user, "agent.desktop"), FileTest.EXISTS), "and back on removes the copy");
        a.remove (mine);
        yes (!FileUtils.test (Path.build_filename (user, "mine.desktop"), FileTest.EXISTS), "removing the person's own entry");
    } catch (Error e) { yes (false, "autostart: " + e.message); }
    foreach (var d in new string[] { user, sys }) {
        try {
            var it = Dir.open (d);
            string? n;
            while ((n = it.read_name ()) != null) FileUtils.remove (Path.build_filename (d, n));
        } catch (Error e) { }
        DirUtils.remove (d);
    }
    DirUtils.remove (dir);
}

void default_apps_tests () {
    var tmp = Path.build_filename (Environment.get_tmp_dir (), "shell-defaults-%d.json".printf ((int) Posix.getpid ()));
    var d = new Session.DefaultApps (tmp);
    yes (d.choice ("documents") == "redstar" && d.choice ("pdf") == "system", "the C# shell's defaults");
    yes (Session.DefaultApps.kind_for ("/a/Report.DOCX") == "documents" && Session.DefaultApps.kind_for ("x.flac") == "music"
         && Session.DefaultApps.kind_for ("x.zip") == null && Session.DefaultApps.kind_for ("README") == null, "file kinds by extension");
    try { d.choose ("images", "/usr/share/applications/viewer.desktop", false); } catch (Error e) { yes (false, e.message); }
    var again = new Session.DefaultApps (tmp);
    yes (again.choice ("images") == "/usr/share/applications/viewer.desktop", "a choice kept in default-apps.json");
    FileUtils.remove (tmp);
}

void windows_program_tests () {
    yes (Session.WindowsProgram.matches ("/a/Setup.EXE") && Session.WindowsProgram.matches ("b.msi")
         && !Session.WindowsProgram.matches ("exe") && !Session.WindowsProgram.matches ("a.exe.txt"), "Windows programs by extension");
    yes (Session.WindowsProgram.is_installer ("B.MSI") && !Session.WindowsProgram.is_installer ("a.exe"), "installers apart from programs");
    yes (Session.WindowsProgram.opener (new Session.Apps ({ fixture ("applications") }), "a.exe") == null, "nothing here opens a Windows program");
    var with_bottles = new Session.Apps ({ fixture ("applications"), fixture ("windows-programs") });
    foreach (var file in new string[] { "a.exe", "b.msi" }) {
        var app = Session.WindowsProgram.opener (with_bottles, file);
        yes (app != null && app.file_id == "com.usebottles.bottles", "Bottles opens " + file);
    }
}

void night_light_tests () {
    double r, g, b;
    Session.NightLight.multipliers (6500, out r, out g, out b);
    yes (r == 1 && g == 1 && b == 1, "daylight changes nothing");
    Session.NightLight.multipliers (6499, out r, out g, out b);
    yes ((r - 1).abs () < 0.01 && (g - 1).abs () < 0.01 && (b - 1).abs () < 0.01 && r <= 1 && g <= 1 && b <= 1,
         "just under daylight: next to nothing");
    Session.NightLight.multipliers (3400, out r, out g, out b);
    yes (r > 0.999 && g > 0.7 && g < 0.85 && b > 0.4 && b < 0.6 && b < g, "warmer: less blue than green");
    yes (Session.NightLight.line (1, 0.5, 0.25) == "nightlight\t1\t0.5\t0.25", "the line for redstar-comp");
    var evening = new DateTime.local (2026, 12, 10, 22, 30, 0), morning = new DateTime.local (2026, 12, 10, 6, 0, 0),
        noon = new DateTime.local (2026, 12, 10, 12, 0, 0);
    yes (Session.NightLight.scheduled (evening, "hours", "21:00", "07:00") == 1 && Session.NightLight.scheduled (morning, "hours", "21:00", "07:00") == 1
         && Session.NightLight.scheduled (noon, "hours", "21:00", "07:00") == 0, "set hours across midnight");
    yes (Session.NightLight.scheduled (noon, "hours", "09:00", "17:00") == 1 && Session.NightLight.scheduled (noon, "off", "", "") == -1
         && Session.NightLight.scheduled (noon, "hours", "9", "17:00") == -1, "set hours in a day, and none");
    double lat, lon;
    yes (Session.NightLight.parse_coordinates ("+5130-00008", out lat, out lon) && (lat - 51.5).abs () < 0.01 && (lon + 0.1333).abs () < 0.01,
         "zone.tab's coordinates");
    yes (Session.NightLight.place_of ("Europe/London", out lat, out lon, "#x\nGB\t+513030-0000731\tEurope/London\n")
         && (lat - 51.508).abs () < 0.01, "a time zone's place");
    // London in midsummer: light at noon, dark at midnight (UTC)
    var june_noon = new DateTime.utc (2026, 6, 21, 12, 0, 0), june_night = new DateTime.utc (2026, 6, 21, 23, 30, 0);
    yes (Session.NightLight.scheduled (june_noon, "sunset", "", "", true, 51.5, -0.13) == 0
         && Session.NightLight.scheduled (june_night, "sunset", "", "", true, 51.5, -0.13) == 1, "sunset to sunrise");
    double rise, set;
    bool dark;
    yes (!Session.NightLight.sun_times (new DateTime.utc (2026, 12, 21, 0, 0, 0).to_unix () / 86400, 78.2, 15.6, out rise, out set, out dark) && dark,
         "polar night");
}

void notification_tests () {
    var notes = new Session.Notes ();
    int changes = 0;
    notes.changed.connect (() => changes++);
    var a = new Session.Note ();
    a.id = notes.take_id (0); a.when = 100; a.app = "Messenger"; a.title = "Comrade Ana"; a.text = "Hello";
    a.actions = { "default", "Open", "reply", "Reply" };
    notes.add (a);
    var b = new Session.Note ();
    b.id = notes.take_id (0); b.when = 200; b.app = "Updates"; b.title = "Updates"; b.text = "12 updates";
    notes.add (b);
    yes (notes.count == 2 && notes.all ()[0] == b && notes.unread == 2 && changes == 2, "newest first, counted unread");
    yes (a.has_default () && a.buttons ().length == 2 && a.buttons ()[0] == "Reply" && a.buttons ()[1] == "reply",
         "the default action is the notification itself; the rest are buttons");
    yes (Session.Notes.row_title_of (a) == "Messenger · Comrade Ana" && Session.Notes.row_title_of (b) == "Updates",
         "the sidebar's titles: the program, then the summary");
    yes (notes.find_shown (100, "Messenger · Comrade Ana") == a && notes.find_shown (100, "Updates") == null, "a row found again");
    var a2 = new Session.Note ();
    a2.id = notes.take_id (a.id); a2.when = 300; a2.app = "Messenger"; a2.title = "Comrade Ana"; a2.text = "Again";
    notes.add (a2);
    yes (notes.count == 2 && notes.all ()[0].text == "Again" && a2.id == a.id, "a replacement takes the old one's place");
    var t = new Session.Note ();
    t.id = notes.take_id (0); t.transient = true; t.title = "Volume";
    notes.add (t);
    yes (notes.count == 2 && notes.unread == 4, "a transient one pops up but isn't kept");
    notes.mark_read ();
    yes (notes.unread == 0 && notes.remove (b.id) && !notes.remove (b.id) && notes.count == 1, "read, and one dismissed");
    notes.clear ();
    yes (notes.count == 0, "cleared");
    yes (Session.Notes.plain ("The minutes are <b>ready</b> &amp; waiting.<br/>Bring &lt;leaflets&gt;")
         == "The minutes are ready & waiting.\nBring <leaflets>", "a body without markup");
    yes (Session.Notes.brief ("1\n2\n3\n4\n5\n6") == "1\n2\n3\n4\n5\n6"
         && Session.Notes.brief ("1\n2\n3\n4\n5\n6\n7\n8") == "1\n2\n3\n4\n5\n6\n…", "a long list in the pop-up");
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

void tray_tests () {
    string service, path;
    Session.Tray.split ("org.kde.StatusNotifierItem-12-1", null, out service, out path);
    yes (service == "org.kde.StatusNotifierItem-12-1" && path == "/StatusNotifierItem", "a bus name: the usual path");
    Session.Tray.split (":1.42/org/ayatana/NotificationItem/steam", null, out service, out path);
    yes (service == ":1.42" && path == "/org/ayatana/NotificationItem/steam", "a name with a path");
    Session.Tray.split ("/org/ayatana/NotificationItem/steam", ":1.7", out service, out path);
    yes (service == ":1.7" && path == "/org/ayatana/NotificationItem/steam", "only a path: the sender's");
    yes (Session.Tray.plain_text ("<b>Discord</b><br>2 &amp; 3 unread") == "Discord\n2 & 3 unread", "a tooltip's HTML as text");
    yes (Session.Tray.mnemonic ("_Quit Save__As") == "Quit Save_As", "mnemonics");

    // pixmaps: the smallest at least 22 wide, else the biggest
    var b = new VariantBuilder (new VariantType ("a(iiay)"));
    foreach (int w in new int[] { 16, 32, 24 }) {
        var data = new uint8[w * w * 4];
        b.add ("(ii@ay)", w, w, new Variant.from_bytes (new VariantType ("ay"), new Bytes (data), true));
    }
    var best = Session.Tray.best_pixmap (b.end ());
    yes (best != null && best.width == 24, "the pixmap nearest tray size");
    var small = new VariantBuilder (new VariantType ("a(iiay)"));
    small.add ("(ii@ay)", 16, 16, new Variant.from_bytes (new VariantType ("ay"), new Bytes (new uint8[16 * 16 * 4]), true));
    small.add ("(ii@ay)", 8, 8, new Variant.from_bytes (new VariantType ("ay"), new Bytes (new uint8[3]), true));
    var only = Session.Tray.best_pixmap (small.end ());
    yes (only != null && only.width == 16, "too small: the biggest, and short data is skipped");

    // properties
    var p = new VariantBuilder (new VariantType ("a{sv}"));
    p.add ("{sv}", "Id", new Variant.string ("discord"));
    p.add ("{sv}", "Status", new Variant.string ("NeedsAttention"));
    p.add ("{sv}", "IconName", new Variant.string ("discord-tray"));
    p.add ("{sv}", "Menu", new Variant.object_path ("/MenuBar"));
    p.add ("{sv}", "ItemIsMenu", new Variant.boolean (true));
    p.add ("{sv}", "ToolTip", new Variant ("(sa(iiay)ss)", "", new VariantBuilder (new VariantType ("a(iiay)")), "Discord", "<i>3</i> mentions"));
    var item = new Session.TrayItem ();
    Session.Tray.apply (item, p.end ());
    yes (item.id == "discord" && item.needs_attention && item.icon_name == "discord-tray", "id, status, icon");
    yes (item.menu_path == "/MenuBar" && item.item_is_menu, "the menu");
    yes (item.tooltip () == "Discord\n3 mentions", "the tooltip");
    var q = new VariantBuilder (new VariantType ("a{sv}"));
    q.add ("{sv}", "Title", new Variant.string ("Steam"));
    q.add ("{sv}", "Menu", new Variant.object_path ("/NO_DBUSMENU"));
    var plain = new Session.TrayItem ();
    Session.Tray.apply (plain, q.end ());
    yes (plain.status == "Active" && plain.menu_path == "" && plain.tooltip () == "Steam", "defaults; no menu");

    // a DBusMenu layout: hidden entries and empty ones go
    var json = """(0, {'children-display': <'submenu'>}, [
        <(1, {'label': <'_Open Discord'>}, @av [])>,
        <(2, {'type': <'separator'>}, @av [])>,
        <(3, {'label': <'Mute'>, 'toggle-type': <'checkmark'>, 'toggle-state': <1>}, @av [])>,
        <(4, {'label': <'Hidden'>, 'visible': <false>}, @av [])>,
        <(5, {'label': <'More'>}, [<(6, {'label': <'Quit'>, 'enabled': <false>}, @av [])>])>])""";
    try {
        var root = Variant.parse (new VariantType ("(ia{sv}av)"), json);
        var m = Session.Tray.parse_layout (root);
        yes (m.children.length == 4, "four entries (the hidden one goes)");
        yes (m.children[0].id == 1 && m.children[0].label == "_Open Discord", "a label keeps its mnemonic");
        yes (m.children[1].separator, "a separator");
        yes (m.children[2].toggle == "checkmark" && m.children[2].checked, "a check item");
        yes (m.children[3].children.length == 1 && !m.children[3].children[0].enabled, "a submenu, a disabled entry");
    } catch (VariantParseError e) { yes (false, "the layout parses: " + e.message); }
}

string hex (uint8[] b) {
    var s = new StringBuilder ();
    foreach (var x in b) s.append_printf ("%02x", x);
    return s.str;
}

void screen_tests () {
    var ws = new Session.Windows ();
    ws.handle ("screen\t4294967301\tHDMI-A-1");          // told before the window itself
    ws.handle ("window\t4294967301\t-\t10\tfiles\tDocuments");
    ws.handle ("window\t4294967302\t-\t11\tterm\tShell");
    ws.handle ("window\t4294967303\t-\t12\tedit\tNotes");
    ws.handle ("screen\t4294967302\teDP-1");
    ws.handle ("screen\t4294967303\tDP-9");              // a screen with no taskbar
    yes (ws.get_by_id (4294967301).screen == "HDMI-A-1" && ws.get_by_id (4294967302).screen == "eDP-1", "windows know their screen");
    string[] bars = { "eDP-1", "HDMI-A-1" };
    var first = Session.Tasks.on_screen (ws.all (), "eDP-1", true, bars, false);
    var second = Session.Tasks.on_screen (ws.all (), "HDMI-A-1", false, bars, false);
    yes (first.length == 2 && first[0].id == 4294967302 && first[1].id == 4294967303,
         "the first taskbar: its screen's windows and those on screens without a taskbar");
    yes (second.length == 1 && second[0].id == 4294967301, "another taskbar: only its screen's windows");
    yes (Session.Tasks.on_screen (ws.all (), "HDMI-A-1", false, bars, true).length == 3, "or every window everywhere");
    yes (Session.Comp.role_line ("dock", 42, "Taskbar", 0, 0, 0, 56, "HDMI-A-1") == "role\tdock\t42\tTaskbar\t0\t0\t0\t56\tHDMI-A-1",
         "a dock's role names its screen");
    yes (Session.Comp.role_line ("dock", 42, "Taskbar", 0, 0, 0, 48, "", 8) == "role\tdock\t42\tTaskbar\t0\t0\t0\t48\t\t8",
         "a taskbar reaching 8 above its strut (Start's banner) keeps the screen's place, empty");
}

void taskbar_edge_tests () {
    yes (Session.TaskbarEdge.parse ("top") == Session.TaskbarEdge.TOP && Session.TaskbarEdge.parse ("Left") == Session.TaskbarEdge.LEFT
         && Session.TaskbarEdge.parse ("right") == Session.TaskbarEdge.RIGHT, "TaskbarPosition: top, left and right");
    yes (Session.TaskbarEdge.parse ("bottom") == Session.TaskbarEdge.BOTTOM && Session.TaskbarEdge.parse (null) == Session.TaskbarEdge.BOTTOM
         && Session.TaskbarEdge.parse ("middle") == Session.TaskbarEdge.BOTTOM, "the bottom, unset, or anything else");
    foreach (var name in Session.TASKBAR_EDGES) yes (Session.TaskbarEdge.parse (name).to_name () == name, "its name back: " + name);
    yes (Session.TaskbarEdge.LEFT.vertical () && Session.TaskbarEdge.RIGHT.vertical () && !Session.TaskbarEdge.TOP.vertical ()
         && !Session.TaskbarEdge.BOTTOM.vertical (), "a column at the sides, a row at the top and bottom");
    // the room it keeps, in the role line's order (left, right, top, bottom): one edge only
    int[] expect = { 0, 0, 0, 56,   0, 0, 56, 0,   56, 0, 0, 0,   0, 56, 0, 0 };
    for (int e = 0; e < 4; e++) {
        int l, r, t, b;
        ((Session.TaskbarEdge) e).struts (56, out l, out r, out t, out b);
        yes (l == expect[e * 4] && r == expect[e * 4 + 1] && t == expect[e * 4 + 2] && b == expect[e * 4 + 3],
             "the room kept at the " + Session.TASKBAR_EDGES[e]);
    }
    int l, r, t, b;
    Session.TaskbarEdge.LEFT.struts (56, out l, out r, out t, out b);
    yes (Session.Comp.role_line ("dock", 42, "Taskbar", l, r, t, b, "eDP-1") == "role\tdock\t42\tTaskbar\t56\t0\t0\t0\teDP-1",
         "a taskbar at the left keeps a left strut in its role");
    // Start is resized by the edges facing away from the taskbar
    yes (Session.TaskbarEdge.BOTTOM.start_grows_up () && !Session.TaskbarEdge.TOP.start_grows_up ()
         && !Session.TaskbarEdge.LEFT.start_grows_up () && !Session.TaskbarEdge.RIGHT.start_grows_up (), "Start's top is free only above a bottom taskbar");
    yes (Session.TaskbarEdge.RIGHT.start_grows_left () && !Session.TaskbarEdge.LEFT.start_grows_left ()
         && !Session.TaskbarEdge.BOTTOM.start_grows_left (), "its left edge only beside a taskbar at the right");
}

void snap_assist_tests () {
    yes (Session.Switching.snap_remaining ("left") == "right" && Session.Switching.snap_remaining ("bottom-left") == "right", "left or a left corner: the right half is left over");
    yes (Session.Switching.snap_remaining ("top-right") == "left", "a right corner: the left half");
    yes (Session.Switching.snap_remaining ("top") == null, "maximised: nothing left over");
    var ws = new Session.Windows ();
    var ds = new Session.Desktops ();
    ds.handle ("desktops\t2\t0");
    ws.handle ("window\t4294967301\t-\t10\tfiles\tDocuments");
    ws.handle ("window\t4294967302\t-\t11\tterm\tShell");
    ws.handle ("window\t4294967303\t-\t12\tedit\tNotes");
    ws.handle ("window\t4294967304\t-\t13\tblank\t ");
    ws.handle ("on-desktop\t4294967303\t1");
    ds.handle ("on-desktop\t4294967303\t1");
    ws.handle ("stack\t4294967302\t4294967301\t4294967303");
    var offers = Session.Switching.snap_offers (ws, ds, 4294967302);
    yes (offers.length == 1 && offers[0].id == 4294967301, "the other windows of this desktop, with a title, not the snapped one");
}

void clip_tests () {
    var h = new Session.ClipHistory ();
    int changes = 0;
    h.changed.connect (() => changes++);
    h.copied ("one");
    h.copied ("two");
    h.copied ("two");
    h.copied ("   ");
    yes (h.texts.length == 2 && h.texts[0] == "two", "newest first, no repeat at the top, no blank texts");
    h.copied ("one");
    yes (h.texts.length == 2 && h.texts[0] == "one" && h.texts[1] == "two", "copied again: back to the top, once");
    h.act ("pin", "two");
    yes (h.is_pinned ("two") && h.rows ()[0] == "two", "pinned texts first");
    for (int i = 0; i < 40; i++) h.copied ("n%d".printf (i));
    yes (h.texts.length == Session.ClipHistory.MAX && h.is_pinned ("two") && "two" in h.texts, "at most 30, pins kept");
    h.act ("clear", "");
    yes (h.texts.length == 1 && h.texts[0] == "two", "clear keeps the pinned");
    h.act ("pause", "");
    h.copied ("secret");
    yes (h.paused && !("secret" in h.texts), "nothing kept while paused");
    h.act ("resume", "");
    h.copied ("three");
    string? back = null;
    h.put_back.connect ((t) => back = t);
    h.act ("use", "two");
    yes (back == "two" && h.texts[0] == "two", "use puts it back and on top");
    h.act ("use", "never copied");
    yes (back == "two", "use only takes what's in the list");
    h.act ("remove", "two");
    yes (!("two" in h.texts) && !h.is_pinned ("two"), "remove");
    yes (changes > 0, "changes are told");

    // the compositor link: parts of base64, put together
    var comp = new Session.Comp (null);
    string? got = null;
    comp.copied.connect ((t) => got = t);
    var big = new StringBuilder ();
    for (int i = 0; i < 1000; i++) big.append ("Line %d: ünïcode ☭\tand a tab\n".printf (i));
    var lines = Session.Comp.clip_lines (big.str);
    yes (lines.length > 2 && lines[lines.length - 1] == "clip-end", "a long text goes in parts");
    bool short_lines = true;
    foreach (var l in lines) if (l.length > 4000) short_lines = false;
    yes (short_lines, "every part fits redstar-comp's lines");
    foreach (var l in lines) comp.handle (l);
    yes (got == big.str, "the parts make the text again");
    got = null;
    comp.handle ("clip\t" + Base64.encode ("a\0b".data[0:3]));
    comp.handle ("clip-end");
    yes (got == null, "a text with a NUL isn't taken");

    // what the emoji panel may type
    foreach (var e in new string[] { "😀", "✊🏽", "❤️‍🔥", "👩🏿‍🚀", "🇳🇴", "🏴󠁧󠁢󠁳󠁣󠁴󠁿", "7️⃣", "©️", "😀😂🚩", "☭" })
        yes (Session.only_emoji (e), e + " is an emoji");
    foreach (var t in new string[] { "", "a", "7", "😀 ", "😀rm", "\n", "\t😀", "7️", "\xE2\x80\x8D", "é" })
        yes (!Session.only_emoji (t), "“%s” isn't only emoji".printf (t.escape ()));
}

void thumb_tests () {
    // redstar-comp's window pictures: "RSTHUMB1", width and height little-endian, then the pixels
    try {
        var dir = DirUtils.make_tmp ("thumb-XXXXXX");
        var path = Path.build_filename (dir, "t");
        uint8[] good = new uint8[16 + 3 * 2 * 4];
        Memory.copy (good, "RSTHUMB1".data, 8);
        good[8] = 3; good[12] = 2;
        good[16] = 0x11; good[good.length - 1] = 0xEE;
        FileUtils.set_data (path, good);
        int w, h;
        var px = Session.Comp.read_thumb (path, out w, out h);
        yes (px != null && w == 3 && h == 2 && px.length == 24, "a picture's size and pixels");
        yes (px != null && px.get (0) == 0x11 && px.get (23) == 0xEE, "the pixels in order");
        FileUtils.set_data (path, good[0:good.length - 1]);
        yes (Session.Comp.read_thumb (path, out w, out h) == null && w == 0, "cut short: none");
        good[0] = 'X';
        FileUtils.set_data (path, good);
        yes (Session.Comp.read_thumb (path, out w, out h) == null, "not a picture: none");
        yes (Session.Comp.read_thumb (Path.build_filename (dir, "gone"), out w, out h) == null, "no file: none");
    } catch (Error e) { yes (false, e.message); }
}

void lock_password_tests () {
    // RFC 7914's PBKDF2-HMAC-SHA256 test vectors
    yes (hex (Session.LockPassword.pbkdf2_sha256 ("passwd".data, "salt".data, 1, 64)) ==
         "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783",
         "PBKDF2-SHA256, one round, two blocks");
    yes (hex (Session.LockPassword.pbkdf2_sha256 ("Password".data, "NaCl".data, 80000, 64)) ==
         "4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56a1d425a1225833549adb841b51c9b3176a272bdebba1d078478f62b397f33c8d",
         "PBKDF2-SHA256, 80,000 rounds");
    try {
        var dir = DirUtils.make_tmp ("lockpw-XXXXXX");
        var path = Path.build_filename (dir, "settings.json");
        // saved as the C# shell's PasswordUtil saves it (the password "comrade")
        FileUtils.set_contents (path, """{"PasswordSalt": "AAECAwQFBgcICQoLDA0ODw==", "PasswordHash": "oWWfUBC/rqel5hOv5s2qSPIOp101VSndLYuPmY4WNMw="}""");
        var s = new Session.Settings (path);
        yes (Session.LockPassword.is_set (s) && Session.LockPassword.verify (s, "comrade") && !Session.LockPassword.verify (s, "Comrade"),
             "the C# shell's lock password");
        FileUtils.set_contents (path, "{}");
        var none = new Session.Settings (path);
        none.set_bool ("LockWithSystemPassword", false);
        yes (Session.LockPassword.use_system (none) && !Session.LockPassword.verify (none, "anything")
             && !Session.LockPassword.verify (none, ""), "an unset lock password requires system authentication");
        yes (Session.LockPassword.use_system (s), "system authentication takes priority over a saved lock password");
        s.set_bool ("LockWithSystemPassword", false);
        yes (!Session.LockPassword.use_system (s), "a configured lock password can be selected explicitly");
        s.set_string ("PasswordHash", "AA==");
        yes (!Session.LockPassword.verify (s, "comrade"), "a truncated lock hash is refused");
    } catch (Error e) { yes (false, "settings file: " + e.message); }
}

void session_env_tests () {
    try {
        var dir = DirUtils.make_tmp ("sessenv-XXXXXX");
        var path = Path.build_filename (dir, "settings.json");
        FileUtils.set_contents (path, """{"KeyboardLayouts": ["us", "de:nodeadkeys"], "KeyboardSwitch": "grp:alt_shift_toggle",
            "KeyboardCompose": "compose:ralt", "UiScale": 1.5, "CursorSize": 24, "LargeCursor": true, "WaylandApps": false,
            "WindowShadows": false}""");
        var s = new Session.Settings (path);
        string l, v, o;
        Session.Keyboard.xkb (s, out l, out v, out o);
        yes (l == "us,de" && v == ",nodeadkeys" && o == "grp:alt_shift_toggle,compose:ralt", "the keyboard's XKB names");
        yes (Session.Keyboard.comp_line (s) == "keymap\tus,de\t,nodeadkeys\tgrp:alt_shift_toggle,compose:ralt", "redstar-comp's keymap line");
        var env = Session.SessionEnv.build (s);
        yes (env.lookup ("XCURSOR_THEME") == "AeroGlass" && Session.LookAndFeel.cursor_line (s) == "cursor\tAeroGlass\t48",
             "the session and compositor share the default pointer");
        s.set_string ("CursorTheme", "CrimsonPointer");
        yes (s.cursor_theme == "AeroGlass" && new Session.ShellSettings (s).get ("CursorTheme") == "",
             "a retired pointer follows the new default in the session and the picker");
        s.set_int ("MouseSpeed", 125);
        s.set_bool ("NaturalScrolling", true);
        yes (Session.LookAndFeel.mouse_line (s) == "mouse\t125\t1", "pointer speed and reversed wheel");
        yes (env.lookup ("REDSTAR_UI_SCALE") == "1.5" && env.lookup ("XCURSOR_SIZE") == "48", "scale, and a large pointer");
        yes (env.lookup ("GDK_BACKEND") == "x11" && env.lookup ("REDSTAR_SHADOWS") == "0" && env.lookup ("XKB_DEFAULT_LAYOUT") == "us,de",
             "programs through Xwayland, no shadows, the layouts");
        FileUtils.set_contents (path, """{"KeyboardLayouts": ["fr"], "KeyboardSwitch": "grp:alt_shift_toggle"}""");
        var one = new Session.Settings (path);
        Session.Keyboard.xkb (one, out l, out v, out o);
        yes (l == "fr" && v == "" && o == "", "one layout: no switching");
        var plain = Session.SessionEnv.build (new Session.Settings ("/nonexistent/settings.json"));
        yes (!plain.contains ("REDSTAR_UI_SCALE") && !plain.contains ("XKB_DEFAULT_LAYOUT") && plain.contains ("GDK_BACKEND")
             && plain.lookup ("GDK_BACKEND") == null && plain.lookup ("XDG_SESSION_TYPE") == "wayland", "the defaults");
        Session.SessionEnv.nest (plain, null, "wayland-1");
        yes (plain.contains ("REDSTAR_SESSION") && plain.lookup ("REDSTAR_SESSION") == null && !plain.contains ("XDG_SESSION_DESKTOP")
             && plain.lookup ("REDSTAR_NESTED") == "1" && plain.lookup ("REDSTAR_HOST_WAYLAND_DISPLAY") == "wayland-1"
             && plain.lookup ("REDSTAR_HOST_DISPLAY") == null && plain.lookup ("XDG_SESSION_TYPE") == "wayland",
             "nested on another desktop: not the session, and that desktop's display kept");
        var lst = Path.build_filename (dir, "evdev.lst");
        FileUtils.set_contents (lst, "! model\n  pc105 Generic\n\n! layout\n  us   English (US)\n  de   German\n\n! variant\n  nodeadkeys   de: German (no dead keys)\n  intl   us: English (US, intl.)\n\n! option\n  grp  Switching\n");
        var all = Session.Keyboard.layouts (lst);
        yes (all.length == 2 && all[0].code == "us" && all[1].name == "German" && all[1].variants[0] == "nodeadkeys"
             && all[1].variant_names[0] == "German (no dead keys)", "XKB's list of layouts");
        yes (Session.Keyboard.offered (all, "de:nodeadkeys") && Session.Keyboard.offered (all, "us") && !Session.Keyboard.offered (all, "de:intl"),
             "an offered layout");
    } catch (Error e) { yes (false, "settings file: " + e.message); }
}

void look_tests () {
    // as the C# shell's LookAndFeelTests
    var ini = Session.LookAndFeel.merge_ini ("# mine\n[Settings]\ngtk-theme-name=Old\ngtk-enable-animations=0\n\n[Other]\nx=1\n", "Settings",
                                             { "gtk-theme-name=Adwaita", "gtk-cursor-theme-size=48" });
    yes (ini == "# mine\n[Settings]\ngtk-theme-name=Adwaita\ngtk-enable-animations=0\ngtk-cursor-theme-size=48\n\n[Other]\nx=1\n",
         "settings.ini: keys set, everything else kept");
    yes (Session.LookAndFeel.merge_ini (null, "Appearance", { "style=Fusion" }) == "[Appearance]\nstyle=Fusion\n", "a new file gets its section");
    try {
        var dir = DirUtils.make_tmp ("look-XXXXXX");
        var path = Path.build_filename (dir, "settings.json");
        FileUtils.set_contents (path, """{"UiFont": "Noto Sans", "UiFontSize": 14, "GtkTheme": "Arc", "IconTheme": "Papirus",
                                         "CursorTheme": "Bibata", "CursorSize": 32, "LargeCursor": true}""");
        var s = new Session.Settings (path);
        yes (Session.LookAndFeel.gtk_font (s) == "Noto Sans 10.5", "GTK's fonts are in points");
        s.set_double ("UiFontSize", 16);
        yes (Session.LookAndFeel.gtk_font (s) == "Noto Sans 12", "16 px is 12 pt");
        s.set_double ("UiFontSize", 15);
        yes (Session.LookAndFeel.gtk_font (s) == "Noto Sans 11", "half to even, as the C# shell");
        yes (Session.LookAndFeel.cursor_line (s) == "cursor\tBibata\t48", "the pointer: a large one is at least 48");
        var keys = string.joinv ("\n", Session.LookAndFeel.gtk_keys (s, true, "Arc", "Papirus"));
        yes ("gtk-application-prefer-dark-theme=1" in keys && "gtk-interface-color-scheme=dark" in keys && "gtk-theme-name=Arc" in keys
             && "gtk-icon-theme-name=Papirus" in keys && "gtk-cursor-theme-name=Bibata" in keys && "gtk-font-name=Noto Sans" in keys,
             "dark and the chosen themes reach GTK");
        // the on-screen keyboard: our look with our GTK theme, its own with another, black and white in high contrast
        var data = Path.build_filename (dir, "data"), looks = Path.build_filename (data, "crimson-banner", "squeekboard");
        foreach (var look in new string[] { "glass", "high-contrast" }) DirUtils.create_with_parents (Path.build_filename (looks, look), 0755);
        string[] dirs = { Path.build_filename (dir, "nothing-here"), data };
        var ours_is = "env GTK_THEME=CrimsonKeyboard G_RESOURCE_OVERLAYS=/sm/puri/squeekboard=" + looks
                      + "/%s:/org/gtk/libgtk/theme/CrimsonKeyboard=/run/mine squeekboard";
        s.set_bool ("StyleOtherApps", true);
        yes (string.joinv (" ", Session.LookAndFeel.keyboard_command (s, "/run/mine", dirs)) == "squeekboard", "the keyboard: another GTK theme keeps its own look");
        s.set_string ("GtkTheme", "CrimsonBanner");
        yes (string.joinv (" ", Session.LookAndFeel.keyboard_command (s, "/run/mine", dirs)) == ours_is.replace ("%s", "glass"), "the keyboard in our look");
        yes (string.joinv (" ", Session.LookAndFeel.keyboard_command (s, "/run/mine", { dirs[0] })) == "squeekboard", "the keyboard where our look isn't installed");
        s.set_bool ("StyleOtherApps", false);
        yes (string.joinv (" ", Session.LookAndFeel.keyboard_command (s, "/run/mine", dirs)) == "squeekboard", "the keyboard with other programs left alone");
        s.set_bool ("HighContrast", true);
        yes (string.joinv (" ", Session.LookAndFeel.keyboard_command (s, "/run/mine", dirs)) == ours_is.replace ("%s", "high-contrast"),
             "the keyboard in high contrast, whatever the theme");
        var theme = Session.LookAndFeel.keyboard_theme (true, "#0078D4", "rgba(1, 2, 3, 0.80)", dirs);
        yes (theme.contains ("Adwaita/gtk-dark.css") && theme.contains ("@define-color accent #0078D4;") && theme.contains ("@define-color glass_pane rgba(1, 2, 3, 0.80);"),
             "the keyboard's theme: the accent and the glass, on GTK's own theme where ours isn't installed");
        var gtk3 = Path.build_filename (data, "themes", "CrimsonBanner", "gtk-3.0");
        DirUtils.create_with_parents (gtk3, 0755);
        FileUtils.set_contents (Path.build_filename (gtk3, "gtk.css"), "");
        yes (Session.LookAndFeel.keyboard_theme (false, "#0078D4", "black", dirs).has_prefix ("@import url(\"file://"), "the keyboard's theme starts from ours");
    } catch (Error e) { yes (false, "settings file: " + e.message); }
    var ours = "[X-GNOME-Metatheme]\nGtkTheme=CrimsonBanner\n# accent: #0078D4\n";
    bool want, mine, current;
    Session.LookAndFeel.user_theme_plan ("#C8102E", ours, out want, out mine, out current);
    yes (!want && mine && !current, "crimson: no copy of the theme of their own");
    Session.LookAndFeel.user_theme_plan ("#0078d4", ours, out want, out mine, out current);
    yes (want && mine && current, "the copy's accent: nothing to do");
    Session.LookAndFeel.user_theme_plan ("#107C10", "[Desktop Entry]\nName=Mine\n", out want, out mine, out current);
    yes (want && !mine && !current, "a folder of the person's own: never touched");
    yes (Session.LookAndFeel.gnome_accent ("#C8102E") == "red" && Session.LookAndFeel.gnome_accent ("#0078D4") == "blue"
         && Session.LookAndFeel.gnome_accent ("#107C10") == "green" && Session.LookAndFeel.gnome_accent ("#D83B01") == "orange"
         && Session.LookAndFeel.gnome_accent ("#808080") == "slate", "GNOME's accent nearest ours");
    var qt = Session.LookAndFeel.qt_palette ("#C8102E", true).split ("\n");
    var active = qt[1].substring (qt[1].index_of ("=") + 1).split (", ");
    yes (qt[0] == "[ColorScheme]" && active.length == 22 && active[12] == "#ffc8102e" && active[13] == "#ffffffff"
         && !("#ff308cc6" in qt[1]), "Qt programs highlight in the accent");
}

void sounds_tests () {
    try {
        var dir = DirUtils.make_tmp ("sounds-XXXXXX");
        string[] files = { "a/stereo/desktop-login.wav", "a/stereo/desktop-login.oga", "b/stereo/dialog-error.wav", "freedesktop/stereo/bell.oga" };
        string[] indexes = { "a", "[Sound Theme]\nName=A\nInherits=b\nDirectories=stereo\n\n[stereo]\nOutputProfile=stereo\n",
                             "b", "[Sound Theme]\nName=B\nDirectories=stereo\n",
                             "freedesktop", "[Sound Theme]\nName=Default\nDirectories=stereo\n" };
        for (int i = 0; i < indexes.length; i += 2) {
            DirUtils.create_with_parents (Path.build_filename (dir, indexes[i], "stereo"), 0755);
            FileUtils.set_contents (Path.build_filename (dir, indexes[i], "index.theme"), indexes[i + 1]);
        }
        foreach (var f in files) FileUtils.set_contents (Path.build_filename (dir, f), "x");
        string[] dirs = { dir };
        yes (Session.Sounds.file_for ("startup", "a", dirs) == Path.build_filename (dir, "a/stereo/desktop-login.oga"), "a theme's sound, .oga first");
        yes (Session.Sounds.file_for ("error", "a", dirs) == Path.build_filename (dir, "b/stereo/dialog-error.wav"), "one it inherits");
        yes (Session.Sounds.file_for ("notify", "a", dirs) == Path.build_filename (dir, "freedesktop/stereo/bell.oga"), "freedesktop's last");
        yes (Session.Sounds.file_for ("camera", "a", dirs) == null && Session.Sounds.file_for ("startup", "../a", dirs) == null, "none, and no climbing out");
    } catch (Error e) { yes (false, "sound themes: " + e.message); }
    // the start-up sound waits for a sound card (pactl list short sinks)
    yes (!Session.Sounds.has_output ("") && !Session.Sounds.has_output ("0\tauto_null\tmodule-null-sink.c\ts16le 2ch 44100Hz\tIDLE\n"),
         "no output yet: nothing, or only PulseAudio's stand-in");
    yes (Session.Sounds.has_output ("47\talsa_output.pci-0000_00_1f.3.analog-stereo\tPipeWire\ts32le 2ch 48000Hz\tSUSPENDED\n"),
         "a sound card's output");
    // Modern Minimal UI as the package installs it
    string[] packaged = { Path.build_filename (Environment.get_variable ("SHELL_DATA") ?? "data", "..", "..", "packaging", "sounds") };
    foreach (var e in new string[] { "startup", "login", "notify", "error", "camera" }) {
        var f = Session.Sounds.file_for (e, Session.Sounds.DEFAULT_THEME, packaged);
        yes (f != null && "modern-minimal-ui" in f, "Modern Minimal UI has " + e);
    }
}

void settings_methods_tests () {
    try {
        var dir = DirUtils.make_tmp ("methods-XXXXXX");
        var path = Path.build_filename (dir, "settings.json");
        FileUtils.set_contents (path, "{}");
        var s = new Session.Settings (path);
        // recent documents, as the C# shell's RecentDocs
        var a = Path.build_filename (dir, "a.odt");
        var b = Path.build_filename (dir, "b.csv");
        var pic = Path.build_filename (dir, "c.png");
        var writer = Path.build_filename (dir, "recent.json");
        foreach (var f in new string[] { a, b, pic }) FileUtils.set_contents (f, "x");
        FileUtils.set_contents (writer, "[\"%s\", \"/gone.odt\"]".printf (b));
        Session.RecentDocs.add (s, b);
        Session.RecentDocs.add (s, pic);
        Session.RecentDocs.add (s, a);
        Session.RecentDocs.add (s, b);
        var docs = Session.RecentDocs.list (s, 12, writer);
        yes (docs.length == 2 && docs[0] == b && docs[1] == a, "recent documents: newest first, once, only documents still there");
        Session.RecentDocs.clear (s, writer);
        string w;
        FileUtils.get_contents (writer, out w);
        var left = s.get_strv ("RecentFiles");
        yes (left.length == 1 && left[0] == pic && w == "[]", "clearing them keeps other recent files");
        // a new lock password, checked as the C# shell checks it
        Session.LockPassword.set_password (s, "comrade");
        yes (Session.LockPassword.is_set (s) && Session.LockPassword.verify (s, "comrade") && !Session.LockPassword.verify (s, "x")
             && Base64.decode (s.get_string ("PasswordSalt")).length == 16, "a new lock password");
        Session.LockPassword.set_password (s, "");
        yes (!Session.LockPassword.is_set (s), "and none");
        // keyboard layouts
        var lst = Path.build_filename (dir, "evdev.lst");
        FileUtils.set_contents (lst, "! layout\n  us   English (US)\n  de   German\n! variant\n  nodeadkeys   de: German (no dead keys)\n");
        var all = Session.Keyboard.layouts (lst);
        Session.Keyboard.set_layouts (s, { "us", "de:nodeadkeys", "us" }, all);
        yes (string.joinv (",", s.get_strv ("KeyboardLayouts")) == "us,de:nodeadkeys", "layouts chosen, each once");
        bool refused = false;
        try { Session.Keyboard.set_layouts (s, { "us", "xx" }, all); } catch (Error e) { refused = true; }
        yes (refused && string.joinv (",", s.get_strv ("KeyboardLayouts")) == "us,de:nodeadkeys", "one XKB hasn't: refused");
        // network interfaces from a sysfs of our own
        var net = Path.build_filename (dir, "net");
        foreach (var n in new string[] { "lo", "eth0", "wlan0", "tun0" }) DirUtils.create_with_parents (Path.build_filename (net, n), 0755);
        FileUtils.set_contents (Path.build_filename (net, "lo", "type"), "772\n");
        FileUtils.set_contents (Path.build_filename (net, "eth0", "type"), "1\n");
        FileUtils.set_contents (Path.build_filename (net, "eth0", "address"), "52:54:00:12:34:56\n");
        FileUtils.set_contents (Path.build_filename (net, "eth0", "operstate"), "up\n");
        FileUtils.set_contents (Path.build_filename (net, "wlan0", "type"), "1\n");
        DirUtils.create (Path.build_filename (net, "wlan0", "wireless"), 0755);
        FileUtils.set_contents (Path.build_filename (net, "wlan0", "operstate"), "down\n");
        FileUtils.set_contents (Path.build_filename (net, "tun0", "type"), "65534\n");
        FileUtils.set_contents (Path.build_filename (net, "tun0", "operstate"), "unknown\n");
        FileUtils.set_contents (Path.build_filename (net, "tun0", "flags"), "0x1091\n");
        var ifs = Session.Net.interfaces (net);
        yes (ifs.length == 3 && ifs[0].name == "eth0" && ifs[0].kind == "Ethernet" && ifs[0].up && ifs[0].mac == "52:54:00:12:34:56"
             && ifs[1].kind == "Tunnel" && ifs[1].up && ifs[2].kind == "Wi-Fi" && !ifs[2].up, "network interfaces, without loopback");
        FileUtils.set_contents (Path.build_filename (net, "tun0", "flags"), "0x1090\n");
        yes (!Session.Net.interfaces (net)[1].up, "a tunnel that's down");
        // which of NetworkManager's connections are a VPN that's up
        var vpn = new VariantType ("a{sv}");
        yes (Session.Vpns.counts (Variant.parse (vpn, "{'Vpn': <true>, 'Type': <'vpn'>, 'State': <uint32 2>}"))
             && Session.Vpns.counts (Variant.parse (vpn, "{'Vpn': <false>, 'Type': <'wireguard'>, 'State': <uint32 2>}"))
             && !Session.Vpns.counts (Variant.parse (vpn, "{'Vpn': <true>, 'Type': <'vpn'>, 'State': <uint32 1>}"))
             && !Session.Vpns.counts (Variant.parse (vpn, "{'Vpn': <false>, 'Type': <'tun'>, 'State': <uint32 2>}"))
             && !Session.Vpns.counts (Variant.parse (vpn, "{'Vpn': <false>, 'Type': <'802-11-wireless'>, 'State': <uint32 2>}")),
             "a VPN that's connected, and not another tunnel");
    } catch (Error e) { yes (false, "settings methods: " + e.message); }
}

void browser_and_diagnostics_tests () {
    yes (Session.Diagnostics.crc32 ("123456789".data) == (uint32) 0xCBF43926, "CRC-32's check value");
    try {
        var dir = DirUtils.make_tmp ("bd-XXXXXX");
        // a diagnostics zip
        FileUtils.set_contents (Path.build_filename (dir, "crash.log"), "boom\n");
        var zip = Session.Diagnostics.export (dir, "System: test", dir);
        uint8[] z;
        FileUtils.get_data (zip, out z);
        yes (Path.get_basename (zip).has_prefix ("redstar-diagnostics-") && z[0] == 'P' && z[1] == 'K' && z[2] == 3 && z[3] == 4
             && z[z.length - 22] == 'P' && z[z.length - 12] == 2, "a zip of two files");
        yes (Session.Diagnostics.tail ("/nonexistent", 5) == "" && "Kernel: " in Session.Diagnostics.facts ("26.12.0", false), "facts");
        // the browser's site data
        var data = Path.build_filename (dir, "browser-data.json");
        FileUtils.set_contents (data, """{"Bookmarks": [{"Title": "Ours", "Url": "https://a.example/", "Added": 5}],
            "History": [{"Url": "https://old.example/", "Title": "", "Time": 100, "Visits": 1},
                        {"Url": "https://new.example/", "Title": "", "Time": 99000, "Visits": 2}],
            "Settings": {"SearchEngine": "DuckDuckGo", "SiteZoom": {"b.example": 1.25}, "SitePermissions": {"a.example|camera": true}}}""");
        var rows = Session.BrowserData.site_data (data);
        yes (rows.length == 2 && rows[0] == "permission\ta.example|camera\ttrue" && rows[1] == "zoom\tb.example\t125", "sites' permissions and zoom");
        Session.BrowserData.forget ("zoom", "b.example", data);
        yes (Session.BrowserData.site_data (data).length == 1, "a site's zoom forgotten");
        var dial = Path.build_filename (dir, "online-dial.json");
        FileUtils.set_contents (dial, "{\"Format\":1,\"Pages\":[[\"https://a.example/\",\"A\"],[\"https://b.example/\",\"B\"],[\"https://c.example/\",\"C\"]],\"Moments\":[[10,0,2],[99000,1,2]]}");
        var done = Session.BrowserData.clear ({ "history" }, 1, 100000, data, dial);
        string turned;
        FileUtils.get_contents (dial, out turned);
        yes (turned.contains ("[10,0,2]") && !turned.contains ("99000") && !turned.contains ("b.example") && turned.contains ("null,[\"https://c.example/\""),
             "the last day's open tabs cleared from the browser's dial, and older ones kept");
        Session.BrowserData.clear ({ "history" }, 3, 100000, data + ".none", dial);
        yes (!FileUtils.test (dial, FileTest.EXISTS), "and all of them");
        yes (done.length == 1 && done[0] == "history", "the last day's history cleared");
        string text;
        FileUtils.get_contents (data, out text);
        yes ("old.example" in text && !("new.example" in text) && "DuckDuckGo" in text, "older history and the rest kept");
        // the browser's own settings, as Settings shows and changes them
        yes (Session.BrowserData.get_setting ("BrowserSearchEngine", data) == "DuckDuckGo"
             && Session.BrowserData.get_setting ("BrowserSaveHistory", data) == "true"
             && Session.BrowserData.get_setting ("BrowserBlockedSites", data) == "", "the browser's settings, and its defaults");
        Session.BrowserData.set_setting ("BrowserSaveHistory", "false", data);
        Session.BrowserData.set_setting ("BrowserSearchEngine", "Startpage", data);
        Session.BrowserData.set_setting ("BrowserBlockedSites", "casino.example\nads.example", data);
        yes (Session.BrowserData.get_setting ("BrowserSaveHistory", data) == "false"
             && Session.BrowserData.get_setting ("BrowserSearchEngine", data) == "Startpage"
             && Session.BrowserData.get_setting ("BrowserBlockedSites", data) == "casino.example\nads.example", "changed");
        FileUtils.get_contents (data, out text);
        yes ("old.example" in text && "a.example|camera" in text && "Bookmarks" in text, "and the rest of the file kept");
        yes (!Session.BrowserData.takes ("BrowserSearchEngine", "Nonsense") && !Session.BrowserData.takes ("BrowserSaveHistory", "yes")
             && !Session.BrowserData.takes ("BrowserOther", "true"), "values and settings there aren't, refused");
        var fresh = Path.build_filename (dir, "new", "browser-data.json");
        Session.BrowserData.set_setting ("BrowserRestoreSession", "false", fresh);
        yes (Session.BrowserData.get_setting ("BrowserRestoreSession", fresh) == "false", "before the browser's first start");
        FileUtils.set_contents (fresh, "{ cut short");
        bool left_alone = false;
        try { Session.BrowserData.set_setting ("BrowserRestoreSession", "true", fresh); } catch (Error e) { left_alone = true; }
        FileUtils.get_contents (fresh, out text);
        yes (left_alone && text == "{ cut short", "a file that can't be read isn't written over");
        // importing: a mozLz4 block ("abc" and a match of 9 at 3), Chromium's bookmarks, the merge
        uint8[] lz = { 'm', 'o', 'z', 'L', 'z', '4', '0', 0, 12, 0, 0, 0, 0x35, 'a', 'b', 'c', 3, 0 };
        var plain = Session.BrowserImport.moz_lz4 (lz);
        yes (plain.length == 12 && Memory.cmp (plain, "abcabcabcabc".data, 12) == 0, "mozLz4");
        bool refused = false;
        uint8[] broken = { 'm', 'o', 'z', 'L', 'z', '4', '0', 0, 12, 0, 0, 0, 0x35, 'a', 'b', 'c', 9, 0 };
        try { Session.BrowserImport.moz_lz4 (broken); } catch (Error e) { refused = true; }
        yes (refused, "a match from before the start: refused, not read");
        var home = Path.build_filename (dir, "home");
        var chrome = Path.build_filename (home, ".config", "chromium", "Default");
        DirUtils.create_with_parents (chrome, 0755);
        FileUtils.set_contents (Path.build_filename (chrome, "Bookmarks"), """{"roots": {"bookmark_bar": {"type": "folder", "children": [
            {"type": "url", "name": "A", "url": "https://a.example/", "date_added": "13300000000000000"},
            {"type": "url", "name": "B", "url": "https://b.example/", "date_added": "13300000000000000"},
            {"type": "url", "name": "Local", "url": "chrome://flags"}]}}}""");
        var found = Session.BrowserImport.detect (home);
        yes (found.length == 1 && found[0].name == "Chromium" && found[0].kind == "chromium", "a browser found");
        // a Windows drive: its people without Windows' own, their folders with files in them, their browsers
        var win = Path.build_filename (dir, "win dows");
        var ana = Path.build_filename (win, "Users", "Ana");
        foreach (var d in new string[] { "Windows", "Users/Public/AppData", "Users/Default/AppData", "Users/Ana/Documents", "Users/Ana/Music",
                                         "Users/Ana/OneDrive/Pictures", "Users/Ana/AppData/Local/Microsoft/Edge/User Data/Default",
                                         "Users/Ana/AppData/Roaming/Mozilla/Firefox/Profiles/ab.default-release/bookmarkbackups" })
            DirUtils.create_with_parents (Path.build_filename (win, d), 0755);
        FileUtils.set_contents (Path.build_filename (ana, "Documents", "a.docx"), "x");
        FileUtils.set_contents (Path.build_filename (ana, "Music", "desktop.ini"), "x");
        FileUtils.set_contents (Path.build_filename (ana, "OneDrive", "Pictures", "a.jpg"), "x");
        FileUtils.set_contents (Path.build_filename (ana, "AppData", "Local", "Microsoft", "Edge", "User Data", "Default", "Bookmarks"), "{}");
        var mounts = "/dev/sda3 %s ntfs3 ro 0 0\n/dev/sda4 %s ext4 rw 0 0\n/dev/sda5 /nowhere ntfs3 ro 0 0\n".printf (win.replace (" ", "\\040"), dir);
        var roots = WindowsDrive.roots (mounts);
        yes (roots.length == 1 && roots[0] == win, "a Windows drive that is open, by its folders");
        var people = WindowsDrive.people (win);
        yes (people.length == 1 && people[0].name == "Ana", "its people, not Windows' own accounts");
        string[] brought = {};
        foreach (var f in WindowsDrive.folders (people[0])) brought += f.label;
        yes (string.joinv (",", brought) == "Documents,Pictures in OneDrive", "their folders with files in them");
        string[] browsers = {};
        foreach (var s in Session.BrowserImport.detect_windows (win)) browsers += s.kind + ":" + s.name;
        yes (string.joinv (";", browsers) == "firefox:Firefox, Ana on Windows;chromium:Microsoft Edge, Ana on Windows", "their browsers");
        var marks = Session.BrowserImport.chrome_bookmarks (Path.build_filename (chrome, "Bookmarks"));
        yes (marks.length == 2 && marks[1].url == "https://b.example/" && marks[1].time == 1655526400, "Chromium's bookmarks, its time");
        int nb, nh;
        Session.BrowserImport.merge (marks, { new Session.BrowserImport.Page ("https://old.example/", "", 5), new Session.BrowserImport.Page ("https://c.example/", "C", 200) },
                                     out nb, out nh, data);
        yes (nb == 1 && nh == 1, "only what isn't there yet is added");
    } catch (Error e) { yes (false, "browser data: " + e.message); }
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
        var dir = DirUtils.make_tmp ("live-XXXXXX");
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
        var dir = DirUtils.make_tmp ("live-more-XXXXXX");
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

Variant udisks_props (string[] pairs_kv, Variant[] values) {
    var b = new VariantBuilder (new VariantType ("a{sv}"));
    for (int i = 0; i < pairs_kv.length; i++) b.add ("{sv}", pairs_kv[i], values[i]);
    return b.end ();
}

Variant ay (string s) { return new Variant.bytestring (s); }

void drives_and_background_tests () {
    // UDisks2's GetManagedObjects: a USB stick (mounted), an SD card (not), the computer's own disk, an ignored one
    var objs = new VariantBuilder (new VariantType ("a{oa{sa{sv}}}"));
    void add (VariantBuilder objs, string path, string[] ifaces, Variant[] props) {
        var i = new VariantBuilder (new VariantType ("a{sa{sv}}"));
        for (int k = 0; k < ifaces.length; k++) i.add ("{s@a{sv}}", ifaces[k], props[k]);
        objs.add ("{o@a{sa{sv}}}", path, i.end ());
    }
    string D = "/org/freedesktop/UDisks2/drives/", B = "/org/freedesktop/UDisks2/block_devices/";
    var mounts = new Variant.array (new VariantType ("ay"), { ay ("/run/media/me/STICK") });
    var none = new Variant.array (new VariantType ("ay"), {});
    add (objs, D + "stick", { Session.Drives.DRIVE }, { udisks_props ({ "ConnectionBus", "Vendor", "Model", "CanPowerOff" },
         { new Variant.string ("usb"), new Variant.string ("SanDisk"), new Variant.string ("Cruzer"), new Variant.boolean (true) }) });
    add (objs, B + "sdb1", { Session.Drives.BLOCK, Session.Drives.FILESYSTEM },
         { udisks_props ({ "Drive", "IdLabel", "Size", "PreferredDevice", "HintAuto" },
                         { new Variant.object_path (D + "stick"), new Variant.string ("STICK"), new Variant.uint64 (8000000000),
                           ay ("/dev/sdb1"), new Variant.boolean (true) }),
           udisks_props ({ "MountPoints" }, { mounts }) });
    add (objs, D + "card", { Session.Drives.DRIVE }, { udisks_props ({ "MediaRemovable", "Vendor", "Model" },
         { new Variant.boolean (true), new Variant.string (""), new Variant.string ("SD Reader") }) });
    add (objs, B + "mmc1", { Session.Drives.BLOCK, Session.Drives.FILESYSTEM },
         { udisks_props ({ "Drive", "Size", "Device", "HintAuto" },
                         { new Variant.object_path (D + "card"), new Variant.uint64 (32 * 1024 * 1024 * 1024LL), ay ("/dev/mmcblk0p1"),
                           new Variant.boolean (false) }),
           udisks_props ({ "MountPoints" }, { none }) });
    add (objs, D + "ssd", { Session.Drives.DRIVE }, { udisks_props ({ "Removable" }, { new Variant.boolean (false) }) });
    add (objs, B + "nvme", { Session.Drives.BLOCK, Session.Drives.FILESYSTEM },
         { udisks_props ({ "Drive", "HintSystem" }, { new Variant.object_path (D + "ssd"), new Variant.boolean (true) }),
           udisks_props ({ "MountPoints" }, { none }) });
    add (objs, B + "ignored", { Session.Drives.BLOCK, Session.Drives.FILESYSTEM },
         { udisks_props ({ "HintIgnore" }, { new Variant.boolean (true) }), udisks_props ({ "MountPoints" }, { none }) });
    add (objs, B + "swap", { Session.Drives.BLOCK }, { udisks_props ({ "Size" }, { new Variant.uint64 (1) }) });
    var v = Session.Drives.parse (objs.end ());
    yes (v.length == 2 && v[0].label == "32 GB SD Reader" && v[1].label == "STICK", "drives: removable filesystems, by label");
    yes (v[1].mount_point == "/run/media/me/STICK" && v[1].device == "/dev/sdb1" && v[1].removable && v[1].can_power_off
         && v[1].auto_mount && v[1].drive_path == D + "stick", "a mounted USB stick");
    yes (v[0].mount_point == null && v[0].device == "/dev/mmcblk0p1" && !v[0].auto_mount, "an SD card, not mounted, not by itself");
    yes (Session.Drives.arrived ({ v[1] }, v).length == 1 && Session.Drives.arrived (v, v).length == 0, "just plugged in");
    yes (Session.Drives.size_text (512) == "512 B" && Session.Drives.size_text (1536) == "1.5 KB"
         && Session.Drives.size_text (8000000000) == "7.5 GB", "sizes as Files shows them");

    // the system's updates
    var u = Session.Updates.parse_check_updates ("zlib 1.3-1 -> 1.3.1-1\nlinux 6.17.1-1 -> 6.17.2-1\n\nnot a line\n");
    yes (u.length == 2 && u[0].name == "linux" && u[0].version == "6.17.2-1" && u[0].summary == "6.17.1-1 → 6.17.2-1",
         "checkupdates' lines, by name");
    var pk = Session.Updates.from_packagekit (Session.Updates.INFO_SECURITY, "openssl;3.0.15-1;x86_64;updates", "TLS");
    yes (pk.name == "openssl" && pk.version == "3.0.15-1" && pk.security, "a PackageKit package id");
    yes (Session.Updates.ready_text (u) == "2 updates are ready." && Session.Updates.ready_text ({ pk }) == "1 update is ready, 1 for security.",
         "what the notification says");
    var at = new DateTime.local (2026, 12, 11, 9, 0, 0);
    yes (Session.Updates.due (null, at) && !Session.Updates.due ("2026-12-10T22:00:00", at)
         && Session.Updates.due ("2026-12-10T12:59:59.1234567", at) && Session.Updates.stamp (at) == "2026-12-11T09:00:00",
         "once a day (20 hours), in .NET's local format");

    // the portal's settings: written once, never over the person's own
    try {
        var dir = DirUtils.make_tmp ("portal-XXXXXX");
        yes (Session.Portal.write_configs (dir) == 3, "the portal's settings written");
        string got;
        var current = Path.build_filename (dir, "xdg-desktop-portal", "redstar-portals.conf");
        var alias = Path.build_filename (dir, "xdg-desktop-portal", "redstaros-portals.conf");
        FileUtils.get_contents (current, out got);
        var preferred = new KeyFile ();
        preferred.load_from_file (current, KeyFileFlags.NONE);
        yes (preferred.get_string ("preferred", "org.freedesktop.impl.portal.FileChooser") == "crimson;gtk" &&
             preferred.get_string ("preferred", "org.freedesktop.impl.portal.Screenshot") == "wlr" &&
             preferred.get_string ("preferred", "org.freedesktop.impl.portal.ScreenCast") == "wlr",
             "our own chooser handles files and wlr still handles screen capture");
        FileUtils.set_contents (current, Session.Portal.OLD_CONFIG);
        FileUtils.set_contents (alias, Session.Portal.OLD_CONFIG + "# personal settings\n");
        yes (Session.Portal.write_configs (dir) == 1, "only update the unmodified desktop preferences");
        string updated;
        FileUtils.get_contents (current, out updated);
        yes (updated == got, "existing sessions get the same file picker as new ones");
        FileUtils.set_contents (current, Session.Portal.GTK_CONFIG);
        yes (Session.Portal.write_configs (dir) == 1, "leave GTK's file picker behind");
        FileUtils.get_contents (current, out updated);
        yes (updated == got, "and take up our own");
        FileUtils.set_contents (current, Session.Portal.CHOOSER_CONFIG);
        yes (Session.Portal.write_configs (dir) == 1, "leave GTK's print window behind");
        FileUtils.get_contents (current, out updated);
        yes (updated.contains ("portal.Print=crimson-print;gtk"), "and take up our own print prompt");
        FileUtils.get_contents (alias, out updated);
        yes (updated == Session.Portal.OLD_CONFIG + "# personal settings\n", "keep the person's portal settings");
        FileUtils.unlink (alias);
        FileUtils.symlink (alias + ".missing", alias);
        yes (Session.Portal.write_configs (dir) == 0 && FileUtils.test (alias, FileTest.IS_SYMLINK),
             "leave dangling portal configuration links alone");
        var legacy = Path.build_filename (dir, "xdg-desktop-portal-wlr", "config");
        var picker = Path.build_filename (dir, "xdg-desktop-portal-wlr", "RedStar");
        string config;
        FileUtils.get_contents (picker, out config);
        yes (config.contains ("chooser_type=dmenu") && config.contains ("--ok-label='Share'") &&
             config.contains ("|| exit 1") && !config.contains ("chooser_type=none"), "share only after a source is chosen");
        FileUtils.set_contents (picker, Session.Portal.MONITOR_CONFIG);
        yes (Session.Portal.write_configs (dir) == 1, "upgrade the generated monitor picker");
        FileUtils.get_contents (picker, out config);
        yes (config == Session.Portal.WLR_CONFIG && config.contains ("window or monitor"), "offer individual windows");
        FileUtils.set_contents (legacy, Session.Portal.OLD_WLR_CONFIG);
        yes (Session.Portal.write_configs (dir) == 1, "migrate the old automatic screen selection");
        FileUtils.get_contents (legacy, out config);
        yes (config == Session.Portal.WLR_CONFIG, "upgrades also use the picker");
        FileUtils.set_contents (legacy, "mine");
        FileUtils.set_contents (picker, "custom");
        yes (got.contains ("ScreenCast=wlr") && Session.Portal.write_configs (dir) == 0, "and not again");
    } catch (Error e) { yes (false, "portal: " + e.message); }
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

void desktop_files_tests () {
    try {
        var dir = DirUtils.make_tmp ("deskfiles-XXXXXX");
        var desktop = Path.build_filename (dir, "Desktop");
        var other = Path.build_filename (dir, "Other");
        DirUtils.create_with_parents (desktop, 0755);
        DirUtils.create_with_parents (Path.build_filename (other, "Folder", "inner"), 0755);
        FileUtils.set_contents (Path.build_filename (other, "Folder", "inner", "deep.txt"), "deep");
        FileUtils.set_contents (Path.build_filename (other, "note.txt"), "hello");
        // free names, as the C# shell's FileOps.UniquePath
        yes (Session.FileOps.unique_path (desktop, "note.txt") == Path.build_filename (desktop, "note.txt"), "a free name as it is");
        var copied = Session.FileOps.copy_into (Path.build_filename (other, "note.txt"), desktop);
        var again = Session.FileOps.copy_into (Path.build_filename (other, "note.txt"), desktop);
        var third = Session.FileOps.copy_into (Path.build_filename (other, "note.txt"), desktop);
        yes (Path.get_basename (copied) == "note.txt" && Path.get_basename (again) == "note (copy).txt"
             && Path.get_basename (third) == "note (copy 2).txt", "copies under free names");
        var tree = Session.FileOps.copy_into (Path.build_filename (other, "Folder"), desktop);
        string deep;
        FileUtils.get_contents (Path.build_filename (tree, "inner", "deep.txt"), out deep);
        yes (deep == "deep" && Path.get_basename (Session.FileOps.copy_into (Path.build_filename (other, "Folder"), desktop)) == "Folder (copy)",
             "a whole folder copied; a folder keeps its whole name");
        var moved = Session.FileOps.move_into (Path.build_filename (other, "note.txt"), desktop);
        yes (Path.get_basename (moved) == "note (copy 3).txt" && !FileUtils.test (Path.build_filename (other, "note.txt"), FileTest.EXISTS),
             "moved in, under a free name");
        yes (Session.FileOps.move_into (moved, desktop) == moved, "moving into its own folder: nothing to do");

        // the clipboard as Files and GNOME's file managers put it
        string[] paths = { "/home/me/a b.txt", "/home/me/Folder" };
        var text = Session.FileClip.to_text (paths, true);
        yes (text == "cut\nfile:///home/me/a%20b.txt\nfile:///home/me/Folder", "GNOME's copied-files list");
        bool cut;
        var back = Session.FileClip.parse (text, out cut);
        yes (cut && back.length == 2 && back[0] == "/home/me/a b.txt", "and read back");
        back = Session.FileClip.parse (Session.FileClip.to_uri_list (paths), out cut);
        yes (!cut && back.length == 2 && back[1] == "/home/me/Folder", "a URI list: copied");

        // the layout: a renamed icon keeps its place; sorting or auto arrange lays them out afresh
        var lpath = Path.build_filename (dir, "desktop.json");
        var l = new Session.Layout (lpath);
        l.keep ("a.txt", 2, 3);
        l.rename ("a.txt", "b.txt");
        var at = l.place ({ "b.txt" }, 5, 5);
        yes (at.lookup ("b.txt") == 2 * 5 + 3, "renamed, it keeps its place");
        l.sort_by (3);
        at = l.place ({ "b.txt" }, 5, 5);
        yes (l.sort == 3 && at.lookup ("b.txt") == 0, "sorting lays them out afresh");
        l.keep ("b.txt", 1, 1);
        l.arrange (true);
        l.save ();
        var read = new Session.Layout (lpath);
        yes (read.auto_arrange && read.sort == 3 && read.place ({ "b.txt" }, 5, 5).lookup ("b.txt") == 0, "auto arrange, saved");
    } catch (Error e) { yes (false, "desktop files: " + e.message); }
}

void displays_and_idle_tests () {
    yes (Session.Comp.output_line ("DP-1", true, 2560, 1440, 144000, 0, 0, 1.25, 0) == "output-set\tDP-1\t1\t2560x1440@144000\t0\t0\t1.25\t0"
         && Session.Comp.output_line ("HDMI-A-1", false, 1920, 1080, 60000, 2560, 0, 1, 1).has_suffix ("\t2560\t0\t1\t1"), "output-set lines");
    yes (Session.IdleTimer.first_step_seconds (10, 0) == 600 && Session.IdleTimer.first_step_seconds (10, 5) == 300
         && Session.IdleTimer.first_step_seconds (0, 0) == 0, "the first idle step");
}

void dbus_description_tests () {
    // the shell's bus interface, one description for both shells (the C# tests check theirs is the same)
    try {
        string xml;
        FileUtils.get_contents (Path.build_filename (Environment.get_variable ("SHELL_DATA") ?? "data", "org.redstaros.Shell.xml"), out xml);
        var node = new DBusNodeInfo.for_xml (xml);
        var shell = node.lookup_interface ("org.redstaros.Shell");
        yes (shell != null, "org.redstaros.Shell is described");
        yes (shell.lookup_method ("PanelState") != null && shell.lookup_method ("OpenApp") != null
             && shell.lookup_signal ("PanelsChanged") != null, "with what the panels and the apps ask");
        yes (shell.lookup_method ("OpenApp").in_args[1].signature == "as", "and the arguments' types");
        foreach (var m in new string[] { "GetSettings", "SettingsOverview", "Accents", "SettingsPages", "AppearanceOptions",
                                         "AppearanceChoices", "SetSetting", "SetNightLightHours", "InstalledApps",
                                         "DefaultAppKinds", "SetDefaultApp", "StartupEntries", "SetStartupEntry",
                                         "DisplayOutputs", "SetDisplayOutput", "SaveDisplayOutputs", "OpenUri", "SetAccountType" })
            yes (shell.lookup_method (m) != null, m + ", which Settings asks this desktop");
    } catch (Error e) {
        yes (false, "the D-Bus description: " + e.message);
    }
}

void icon_tiles_tests () {
    string root;
    try { root = DirUtils.make_tmp ("shell-tiles-XXXXXX"); } catch (Error e) { error ("tmp: %s", e.message); }
    var sys = Path.build_filename (root, "usr-share");
    var theme = Path.build_filename (sys, "icons", "CrimsonBanner");
    DirUtils.create_with_parents (Path.build_filename (theme, "scalable", "apps"), 0755);
    DirUtils.create_with_parents (Path.build_filename (theme, "48x48", "apps"), 0755);
    try {
        FileUtils.set_contents (Path.build_filename (theme, "index.theme"), "[Icon Theme]\nName=Crimson Banner\n");
        FileUtils.set_contents (Path.build_filename (theme, "scalable", "apps", "org.gnome.Nautilus.svg"), "<svg/>");
        FileUtils.set_contents (Path.build_filename (theme, "48x48", "apps", "vlc.png"), "x");
    } catch (Error e) { error ("%s", e.message); }
    yes (Session.IconTiles.system_dir ({ Path.build_filename (root, "nothing"), sys }) == theme, "the installed theme is found");
    yes (Session.IconTiles.theme_draws (theme, "org.gnome.Nautilus") && Session.IconTiles.theme_draws (theme, "vlc")
         && !Session.IconTiles.theme_draws (theme, "firefox"), "what the theme draws itself, at any size");

    Session.App[] apps = {};
    string[,] list = { { "Firefox", "firefox" }, { "Files", "org.gnome.Nautilus" }, { "VLC", "vlc" }, { "Steam", "steam.png" },
                       { "Firefox again", "firefox" }, { "From a file", "/opt/thing/icon.png" }, { "No icon", "" } };
    for (int i = 0; i < list.length[0]; i++) {
        var a = new Session.App (list[i, 0], "x", "/x/%d.desktop".printf (i));
        a.icon = list[i, 1];
        apps += a;
    }
    var ours = new Session.App ("Music", "crimson-music", "/x/crimson-music.desktop");
    ours.icon = "crimson-music";
    ours.ours = true;
    apps += ours;
    var wanted = Session.IconTiles.wanted (apps, theme);
    yes (string.joinv (",", wanted) == "firefox,steam",
         "tiles for branded programs only: once each, not ours, not drawn, not files, \"name.png\" as name (%s)".printf (string.joinv (",", wanted)));

    // an old export (no stamp) is moved aside, not deleted, and the copy made ready
    var data = Path.build_filename (root, "home-share");
    var dir = Session.IconTiles.user_dir (data);
    DirUtils.create_with_parents (Path.build_filename (dir, "128x128", "apps"), 0755);
    try { FileUtils.set_contents (Path.build_filename (dir, "128x128", "apps", "firefox.png"), "old"); } catch (Error e) { error ("%s", e.message); }
    var kept = Session.IconTiles.prepare (dir, theme, data);
    yes (kept != null && kept.length == 0, "an old export is replaced");
    var aside = Path.build_filename (data, "crimson-banner", "old-icon-tiles");
    bool moved = false;
    try {
        var d = Dir.open (aside);
        string? n = d.read_name ();
        moved = n != null && n.has_prefix ("CrimsonBanner-")
                && FileUtils.test (Path.build_filename (aside, n, "128x128", "apps", "firefox.png"), FileTest.EXISTS);
    } catch (FileError e) { }
    yes (moved, "the old export kept under crimson-banner/old-icon-tiles");
    yes (!FileUtils.test (Path.build_filename (dir, "128x128", "apps", "firefox.png"), FileTest.EXISTS)
         && FileUtils.test (Path.build_filename (dir, "32x32", "apps"), FileTest.IS_DIR)
         && FileUtils.test (Path.build_filename (dir, "index.theme"), FileTest.EXISTS), "the copy ready, with the theme's index");

    // the shell's own copy is kept; tiles for programs gone are taken away
    try {
        FileUtils.set_contents (Path.build_filename (dir, Session.IconTiles.STAMP), Session.IconTiles.stamp_text ({ "firefox", "discord" }));
        foreach (var sz in Session.IconTiles.SIZES) {
            FileUtils.set_contents (Session.IconTiles.tile_path (dir, "firefox", sz), "t");
            FileUtils.set_contents (Session.IconTiles.tile_path (dir, "discord", sz), "t");
        }
    } catch (Error e) { error ("%s", e.message); }
    kept = Session.IconTiles.prepare (dir, theme, data);
    yes (kept != null && string.joinv (",", kept) == "firefox,discord", "the shell's own copy kept as it is");
    Session.IconTiles.remove_unwanted (dir, kept, wanted);
    yes (FileUtils.test (Session.IconTiles.tile_path (dir, "firefox", 64), FileTest.EXISTS)
         && !FileUtils.test (Session.IconTiles.tile_path (dir, "discord", 64), FileTest.EXISTS), "an uninstalled program's tiles taken away");
    // an update adds folders to the theme: the copy's index follows at once, but only in the shell's own copy
    var copy_index = Path.build_filename (dir, "index.theme");
    string index_now = "";
    try { FileUtils.set_contents (copy_index, "[Icon Theme]\nName=older\n"); } catch (Error e) { error ("%s", e.message); }
    bool first_time = Session.IconTiles.refresh_index (dir, theme), again = Session.IconTiles.refresh_index (dir, theme);
    try { FileUtils.get_contents (copy_index, out index_now); } catch (Error e) { error ("%s", e.message); }
    yes (first_time && !again && index_now.contains ("Name=Crimson Banner"), "the copy's index follows an updated theme, once");
    yes (!Session.IconTiles.refresh_index (Path.build_filename (data, "none"), theme)
         && !FileUtils.test (Path.build_filename (data, "none"), FileTest.EXISTS), "no copy, nothing made");
    try { FileUtils.set_contents (Path.build_filename (dir, Session.IconTiles.STAMP), "version 1\nfirefox\n"); } catch (Error e) { }
    yes (Session.IconTiles.read_stamp (dir) == null, "a copy for an older key is made again");

    // our pictures in the accent (crimson-theme icons): drawn for another accent, again for a new one or a newer
    // theme, taken away for crimson, and never counted while only half made
    var mark = Path.build_filename (dir, Session.IconTiles.ACCENT_MARK);
    yes (!Session.IconTiles.accent_wanted (dir, "#C8102E", theme) && Session.IconTiles.accent_wanted (dir, "#0078D4", theme)
         && Session.IconTiles.accent_of (dir) == null, "nothing to draw for crimson, the theme's own");
    try { FileUtils.set_contents (mark, "pending\nscalable/apps/x.svg\n"); } catch (Error e) { }
    yes (Session.IconTiles.accent_of (dir) == null && Session.IconTiles.accent_wanted (dir, "#0078D4", theme)
         && Session.IconTiles.accent_wanted (dir, "#C8102E", theme), "a run cut short is done again, or cleaned up");
    try { FileUtils.set_contents (mark, "accent #0078D4\nscalable/apps/x.svg\n"); } catch (Error e) { }
    // (the installed theme older than the mark)
    var past = new DateTime.now_utc ().add_days (-1);
    try {
        var info = new FileInfo ();
        info.set_modification_date_time (past);
        File.new_for_path (Path.build_filename (theme, "index.theme")).set_attributes_from_info (info, FileQueryInfoFlags.NONE);
    } catch (Error e) { error ("%s", e.message); }
    yes (Session.IconTiles.accent_of (dir) == "#0078D4" && !Session.IconTiles.accent_wanted (dir, "#0078d4", theme)
         && Session.IconTiles.accent_wanted (dir, "#107C10", theme) && Session.IconTiles.accent_wanted (dir, "#C8102E", theme),
         "drawn once for an accent; again for another, or to take them away for crimson");
    try { FileUtils.set_contents (Path.build_filename (theme, "index.theme"), "[Icon Theme]\nName=Crimson Banner\n"); } catch (Error e) { }
    var future = new DateTime.now_utc ().add_days (1);
    try {
        var info = new FileInfo ();
        info.set_modification_date_time (future);
        File.new_for_path (Path.build_filename (theme, "index.theme")).set_attributes_from_info (info, FileQueryInfoFlags.NONE);
    } catch (Error e) { error ("%s", e.message); }
    yes (Session.IconTiles.accent_wanted (dir, "#0078D4", theme), "drawn again after the theme is updated");
}

Variant properties (string text) {
    try { return Variant.parse (new VariantType ("a{sv}"), text); } catch (Error e) { error ("%s: %s", text, e.message); }
}

void task_work_tests () {
    const string FILES = "application://crimson-files.desktop";
    const int64 S = 1000000;
    var all = new Session.TaskWork ();
    all.heard (":1.5", FILES, Crimson.TaskProgress.message ("under-way", 0.4, "Copying 2 of 5, 40%"), 10 * S);
    yes (all.of ("crimson-files", 11 * S) == null, "progress: nothing for work that has only begun");
    var w = all.of ("crimson-files", 12 * S);
    yes (w != null && w.fraction == 0.4 && w.words == "Copying 2 of 5, 40%" && w.state == Session.WorkState.UNDER_WAY, "progress: shown after two seconds, in its words");
    yes (all.of ("crimson-notes", 12 * S) == null, "progress: on no other program's button");
    all.heard (":1.5", FILES, properties ("{'progress': <0.5>}"), 13 * S);
    w = all.of ("crimson-files", 13 * S);
    yes (w.fraction == 0.5 && w.words == "Copying 2 of 5, 40%", "progress: a message changes only what it carries");
    all.heard (":1.6", FILES, properties ("{'progress': <0.1>, 'progress-visible': <true>}"), 13 * S);
    w = all.of ("crimson-files", 16 * S);
    yes (w.fraction == 0.1 && w.words == "10%", "progress: of two, the one with the most left; another desktop's message in per cent");
    all.heard (":1.6", FILES, Crimson.TaskProgress.message ("paused", 0.9, "Paused at 90%"), 17 * S);
    yes (all.of ("crimson-files", 17 * S).state == Session.WorkState.PAUSED, "progress: what waits for the person comes first");
    all.gone (":1.6");
    yes (all.of ("crimson-files", 17 * S).fraction == 0.5, "progress: a program that ended has none");
    all.heard (":1.5", FILES, Crimson.TaskProgress.message ("failed", 0.5, "1 item couldn't be copied"), 18 * S);
    yes (all.of ("crimson-files", 18 * S).state == Session.WorkState.FAILED, "progress: a failure shows");
    all.looked_at ("crimson-files");
    yes (all.of ("crimson-files", 18 * S) == null, "progress: until the person looks");
    all.heard (":1.5", FILES, Crimson.TaskProgress.message ("failed", 0, "It failed"), 19 * S);
    yes (all.of ("crimson-files", 19 * S) != null, "progress: a failure shows at once");
    all.heard (":1.5", FILES, properties ("{'progress-visible': <false>}"), 20 * S);
    yes (all.of ("crimson-files", 30 * S) == null, "progress: gone when the work ends");
    all.heard (":1.7", "application://a.desktop", Crimson.TaskProgress.message ("under-way", -1, "Exporting"), 20 * S);
    yes (all.of ("a", 23 * S).state == Session.WorkState.UNKNOWN, "progress: a length nobody knows");
    all.heard (":1.7", "application://b.desktop", properties ("{'progress': <7.5>, 'progress-visible': <true>, 'crimson-words': <'%s'>}".printf (string.nfill (500, 'x'))), 20 * S);
    w = all.of ("b", 23 * S);
    yes (w.fraction == 1 && w.words.char_count () == 121, "progress: out of bounds is cut to size");
    all.heard (":1.7", "nonsense", properties ("{'progress-visible': <true>, 'progress': <'x'>}"), 20 * S);
    for (int i = 0; i < 200; i++) all.heard (":1.8", "application://c%d.desktop".printf (i), properties ("{'progress-visible': <true>}"), 20 * S);
    yes (all.of ("c10", 23 * S) != null && all.of ("c199", 23 * S) == null, "progress: only so many at once");
}

uint8[] picture_of (uint32[] colours) {
    uint8[] p = {};
    foreach (var c in colours) { p += (uint8) c; p += (uint8) (c >> 8); p += (uint8) (c >> 16); p += (uint8) (c >> 24); }
    return p;
}

void icon_colour_tests () {
    double r, g, b;
    yes (!Session.strongest_colour (picture_of ({ 0xFF404047U, 0xFFFFFFFFU, 0xFF000000U, 0U }), 2, 2, 8, out r, out g, out b) && r == 1 && g == 1 && b == 1,
         "icon light: greys, black and white have no colour, so it's white");
    yes (Session.strongest_colour (picture_of ({ 0xFF404047U, 0xFF800000U, 0xFF800000U, 0xFF1040A0U }), 2, 2, 8, out r, out g, out b) && r == 1 && g < 0.01 && b < 0.01,
         "icon light: the strongest colour, at full brightness");
    yes (Session.strongest_colour (picture_of ({ 0x80004080U }), 1, 1, 4, out r, out g, out b) && r < 0.01 && b == 1 && g > 0.45 && g < 0.55,
         "icon light: a half-clear blue is still that blue");
    yes (!Session.strongest_colour (picture_of ({ 0x20200000U }), 1, 1, 4, out r, out g, out b), "icon light: what is hardly there doesn't count");
}

int main (string[] args) {
    task_work_tests ();
    icon_colour_tests ();
    settings_tests ();
    shell_settings_tests ();
    tablet_tests ();
    autostart_tests ();
    default_apps_tests ();
    windows_program_tests ();
    night_light_tests ();
    displays_and_idle_tests ();
    notification_tests ();
    recent_tests ();
    tiles_tests ();
    live_tests ();
    more_live_tests ();
    tray_tests ();
    lock_password_tests ();
    session_env_tests ();
    look_tests ();
    sounds_tests ();
    settings_methods_tests ();
    browser_and_diagnostics_tests ();
    drives_and_background_tests ();
    desktop_files_tests ();
    jump_list_tests ();
    clip_tests ();
    thumb_tests ();
    screen_tests ();
    taskbar_edge_tests ();
    snap_assist_tests ();
    dbus_description_tests ();
    apps_tests ();
    search_tests ();
    windows_tests ();
    switching_tests ();
    desktops_tests ();
    layout_tests ();
    desktop_icon_tests ();
    status_tests ();
    tasks_tests ();
    icon_tiles_tests ();
    if (failures > 0) printerr ("%d failed\n", failures);
    return failures > 0 ? 1 : 0;
}
