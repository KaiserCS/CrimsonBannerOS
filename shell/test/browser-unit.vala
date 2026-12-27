// SPDX-License-Identifier: GPL-3.0-or-later

void browser_and_diagnostics_tests () {
    yes (Session.Diagnostics.crc32 ("123456789".data) == (uint32) 0xCBF43926, "CRC-32's check value");
    try {
        var dir = test_dir ("bd");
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

int main (string[] args) {
    init_tests (ref args);
    Test.add_func ("/browser/browser-and-diagnostics", browser_and_diagnostics_tests);
    return Test.run ();
}
