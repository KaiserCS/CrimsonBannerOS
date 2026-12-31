// SPDX-License-Identifier: GPL-3.0-or-later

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
    if (keep == null) Environment.unset_variable ("CRIMSON_WALLPAPERS");
    else Environment.set_variable ("CRIMSON_WALLPAPERS", keep, true);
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

void shell_settings_tests () {
    // what Settings reads and changes over the bus, on a copy of the C# shell's file
    var tmp = test_path ("settings.json");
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
    yes (all.lookup ("WallpaperPlacement") == "cover" && shared.check ("WallpaperPlacement", "tile") == null
         && shared.check ("WallpaperPlacement", "center") == null && shared.check ("WallpaperPlacement", "stretch") == null
         && shared.check ("WallpaperPlacement", "unknown") != null, "wallpaper placement defaults to cover and checks each choice");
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
        yes (shared.set ("WallpaperPlacement", "tile"), "set the wallpaper placement");
        var again = new Session.Settings (tmp);
        yes (again.get_string ("WallpaperPlacement", "cover") == "tile", "wallpaper placement survives a reload");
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
    var s = new Session.Settings (test_path ("tablet.json"));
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

void session_env_tests () {
    try {
        var dir = test_dir ("sessenv");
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
        yes (Session.LookAndFeel.touchpad_line (s) == "touchpad\t000", "preserve device defaults");
        var pad = new Session.ShellSettings (s);
        yes (pad.set ("TouchpadTap", "on") && pad.set ("TouchpadNaturalScroll", "off")
             && !pad.set ("TouchpadDisableWhileTyping", "invalid")
             && Session.LookAndFeel.touchpad_line (s) == "touchpad\t120", "independent touchpad options");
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

int main (string[] args) {
    init_tests (ref args);
    Test.add_func ("/settings/settings", settings_tests);
    Test.add_func ("/settings/shell-settings", shell_settings_tests);
    Test.add_func ("/settings/tablet", tablet_tests);
    Test.add_func ("/settings/session-env", session_env_tests);
    Test.add_func ("/settings/dbus-description", dbus_description_tests);
    return Test.run ();
}
