// SPDX-License-Identifier: GPL-3.0-or-later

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
    try { home = test_dir ("shell-home"); } catch (Error e) { error ("tmp: %s", e.message); }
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

void put_file (string path, string text) {
    try { FileUtils.set_contents (path, text); } catch (Error e) { yes (false, "writing " + path); }
}

void autostart_tests () {
    // the person's folder and a system folder, the person's file of a name winning
    var dir = test_path ("autostart");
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
    var tmp = test_path ("defaults.json");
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

int main (string[] args) {
    init_tests (ref args);
    Test.add_func ("/apps/apps", apps_tests);
    Test.add_func ("/apps/search", search_tests);
    Test.add_func ("/apps/autostart", autostart_tests);
    Test.add_func ("/apps/default-apps", default_apps_tests);
    Test.add_func ("/apps/windows-program", windows_program_tests);
    return Test.run ();
}
