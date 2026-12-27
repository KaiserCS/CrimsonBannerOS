// SPDX-License-Identifier: GPL-3.0-or-later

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
        var dir = test_dir ("thumb");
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

void displays_and_idle_tests () {
    yes (Session.Comp.output_line ("DP-1", true, 2560, 1440, 144000, 0, 0, 1.25, 0) == "output-set\tDP-1\t1\t2560x1440@144000\t0\t0\t1.25\t0"
         && Session.Comp.output_line ("HDMI-A-1", false, 1920, 1080, 60000, 2560, 0, 1, 1).has_suffix ("\t2560\t0\t1\t1"), "output-set lines");
    yes (Session.IdleTimer.first_step_seconds (10, 0) == 600 && Session.IdleTimer.first_step_seconds (10, 5) == 300
         && Session.IdleTimer.first_step_seconds (0, 0) == 0, "the first idle step");
}

int main (string[] args) {
    init_tests (ref args);
    Test.add_func ("/windows/windows", windows_tests);
    Test.add_func ("/windows/switching", switching_tests);
    Test.add_func ("/windows/desktops", desktops_tests);
    Test.add_func ("/windows/snap-assist", snap_assist_tests);
    Test.add_func ("/windows/clip", clip_tests);
    Test.add_func ("/windows/thumb", thumb_tests);
    Test.add_func ("/windows/displays-and-idle", displays_and_idle_tests);
    return Test.run ();
}
