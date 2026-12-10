// SPDX-License-Identifier: GPL-3.0-or-later
// The desktop's own services (shell/session/), without a display: each reads the files the C# shell wrote the way
// it wrote them (test/fixtures/, which the C# tests read too).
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
    yes (string.joinv (",", missing.pinned_apps) == "files,online,video" && missing.clock_24h && missing.taskbar_labels
         && missing.theme == "Dark" && missing.accent == "#C8102E" && missing.wallpaper == null && missing.desktop_count == 1,
         "no file: the C# shell's defaults");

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
    } catch (Error e) {
        yes (false, "the D-Bus description: " + e.message);
    }
}

int main (string[] args) {
    settings_tests ();
    dbus_description_tests ();
    if (failures > 0) printerr ("%d failed\n", failures);
    return failures > 0 ? 1 : 0;
}
