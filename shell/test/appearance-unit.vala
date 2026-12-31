// SPDX-License-Identifier: GPL-3.0-or-later

void look_tests () {
    // as the C# shell's LookAndFeelTests
    var ini = Session.LookAndFeel.merge_ini ("# mine\n[Settings]\ngtk-theme-name=Old\ngtk-enable-animations=0\n\n[Other]\nx=1\n", "Settings",
                                             { "gtk-theme-name=Adwaita", "gtk-cursor-theme-size=48" });
    yes (ini == "# mine\n[Settings]\ngtk-theme-name=Adwaita\ngtk-enable-animations=0\ngtk-cursor-theme-size=48\n\n[Other]\nx=1\n",
         "settings.ini: keys set, everything else kept");
    yes (Session.LookAndFeel.merge_ini (null, "Appearance", { "style=Fusion" }) == "[Appearance]\nstyle=Fusion\n", "a new file gets its section");
    try {
        var dir = test_dir ("look");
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
        string overlay;
        {
            var kde = new Session.LookAndFeel.KdeDefaults (dir, "/etc/site:/etc/xdg");
            overlay = kde.search_path.split (":")[0];
            yes (kde.search_path == overlay + ":/etc/site:/etc/xdg", "the session keeps existing config paths in order");
            var rc = new KeyFile ();
            rc.load_from_file (Path.build_filename (overlay, "kded5rc"), KeyFileFlags.NONE);
            yes (!rc.get_boolean ("Module-gtkconfig", "autoload"), "KDE's GTK bridge stays idle by default");
            var fallback = new Session.LookAndFeel.KdeDefaults (dir, "");
            yes (fallback.search_path.has_suffix (":/etc/xdg"), "the standard config directory remains available");
        }
        yes (!FileUtils.test (overlay, FileTest.EXISTS), "session defaults disappear at exit");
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
        var dir = test_dir ("sounds");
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

void icon_tiles_tests () {
    string root;
    try { root = test_dir ("shell-tiles"); } catch (Error e) { error ("tmp: %s", e.message); }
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

int main (string[] args) {
    init_tests (ref args);
    Test.add_func ("/appearance/look", look_tests);
    Test.add_func ("/appearance/sounds", sounds_tests);
    Test.add_func ("/appearance/icon-tiles", icon_tiles_tests);
    return Test.run ();
}
