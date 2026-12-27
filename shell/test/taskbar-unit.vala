// SPDX-License-Identifier: GPL-3.0-or-later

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

int main (string[] args) {
    init_tests (ref args);
    Test.add_func ("/taskbar/tasks", tasks_tests);
    Test.add_func ("/taskbar/task-work", task_work_tests);
    Test.add_func ("/taskbar/icon-colour", icon_colour_tests);
    Test.add_func ("/taskbar/taskbar-edge", taskbar_edge_tests);
    Test.add_func ("/taskbar/tray", tray_tests);
    Test.add_func ("/taskbar/notification", notification_tests);
    Test.add_func ("/taskbar/screen", screen_tests);
    return Test.run ();
}
