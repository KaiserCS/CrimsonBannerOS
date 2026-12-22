// SPDX-License-Identifier: GPL-3.0-or-later
// What Settings (crimson-settings), Welcome and Wallpapers may read and change in the desktop's settings over the
// session bus (org.redstaros.Shell: GetSettings, SetSetting, SettingsOverview, Accents, SettingsPages,
// AppearanceOptions), as the C# shell's ShellSettings did: only the keys listed here, each value checked, and stored in
// settings.json with the type the C# shell gives it, so either desktop reads the file the other wrote.
namespace Session {

public class ShellSettings : Object {
    private enum Kind { BOOL, INT, DOUBLE, TEXT, OPTIONAL }

    private struct Key {
        public string name;
        public Kind kind;
        public string fallback;
        /// the values it takes, "|"-separated ("" for any of its kind; checked further in check () for some)
        public string choices;
    }

    // The C# shell's keys and defaults (the C# shell's SettingsStore.cs and ShellSettings.cs).
    private const Key[] KEYS = {
        { "Theme", Kind.TEXT, "Dark", "Light|Dark|System" },
        { "Accent", Kind.TEXT, "#C8102E", "" },
        { "UiFont", Kind.OPTIONAL, "", "" },
        { "UiFontSize", Kind.DOUBLE, "14", "11|12|13|14|15|16|18|20" },
        { "CursorTheme", Kind.OPTIONAL, "", "" },
        { "MouseSpeed", Kind.INT, "100", "50|75|100|125|150|175|200" },
        { "NaturalScrolling", Kind.BOOL, "false", "" },
        { "CursorSize", Kind.INT, "24", "24|32|40|48|64|96" },
        { "GtkTheme", Kind.OPTIONAL, "", "" },
        { "IconTheme", Kind.OPTIONAL, "", "" },
        { "QtStyle", Kind.TEXT, "gtk", "gtk|qt6ct|off" },
        { "UiScale", Kind.DOUBLE, "1", "1|1.25|1.5|1.75|2" },
        { "HighContrast", Kind.BOOL, "false", "" },
        { "ReduceMotion", Kind.BOOL, "false", "" },
        { "SoundTheme", Kind.OPTIONAL, "", "" },
        { "WindowShadows", Kind.BOOL, "true", "" },
        { "SnapAssist", Kind.BOOL, "true", "" },
        { "PeekDesktop", Kind.BOOL, "true", "" },
        { "TaskbarPreviews", Kind.BOOL, "true", "" },
        { "TaskViewButton", Kind.BOOL, "true", "" },
        { "VoiceAssistantButton", Kind.BOOL, "true", "" },
        { "TaskbarAllDesktops", Kind.BOOL, "false", "" },
        { "TaskbarAllScreens", Kind.BOOL, "false", "" },
        { "TaskbarPosition", Kind.TEXT, "bottom", "bottom|top|left|right" },
        { "TaskbarOpacity", Kind.INT, "60", "" },
        { "TaskbarTint", Kind.OPTIONAL, "", "" },
        { "WindowChrome", Kind.TEXT, "metal", "metal|glass" },
        { "AltTabAllDesktops", Kind.BOOL, "false", "" },
        { "AltTabStyle", Kind.TEXT, "standard", "standard|stack" },
        { "StartBanner", Kind.BOOL, "true", "" },
        { "TaskbarLabels", Kind.BOOL, "true", "" },
        { "Clock24h", Kind.BOOL, "false", "" },
        { "NightLight", Kind.BOOL, "false", "" },
        { "NightLightKelvin", Kind.INT, "3400", "" },
        { "NightLightSchedule", Kind.TEXT, "off", "off|sunset|hours" },
        { "AutoUpdateCheck", Kind.BOOL, "true", "" },
        { "UpdateUrl", Kind.OPTIONAL, "", "" },
        { "SkippedVersion", Kind.OPTIONAL, "", "" },
        { "AccountType", Kind.TEXT, "Admin", "Admin|Child" },
        { "DoNotDisturb", Kind.BOOL, "false", "" },
        { "LockWithSystemPassword", Kind.BOOL, "true", "" },
        { "RunAutostart", Kind.BOOL, "true", "" },
        { "Graphics", Kind.TEXT, "auto", "auto|gpu|software" },
        { "TracePointer", Kind.BOOL, "false", "" },
        { "KeyboardSwitch", Kind.TEXT, "grp:alt_shift_toggle",
          "grp:alt_shift_toggle|grp:win_space_toggle|grp:ctrl_shift_toggle|grp:caps_toggle" },
        { "KeyboardCompose", Kind.TEXT, "", "|compose:ralt|compose:menu|compose:rctrl" },
        { "KeyboardCapsLock", Kind.TEXT, "", "|caps:escape|ctrl:nocaps|caps:none" },
        { "WaylandApps", Kind.BOOL, "true", "" },
        { "LargeCursor", Kind.BOOL, "false", "" },
        { "ScreenReaderOn", Kind.BOOL, "false", "" },
        { "OnScreenKeyboardAuto", Kind.BOOL, "false", "" },
        { "TabletMode", Kind.TEXT, "auto", "auto|on|off" },
        { "TabletFill", Kind.BOOL, "true", "" },
        { "TabletControls", Kind.BOOL, "true", "" },
        { "TabletKeyboard", Kind.BOOL, "true", "" },
        { "TabletEdgeLeft", Kind.TEXT, "task-view", TabletMode.EDGE_ACTIONS },
        { "TabletEdgeRight", Kind.TEXT, "sidebar", TabletMode.EDGE_ACTIONS },
        { "TabletEdgeTop", Kind.TEXT, "desktop", TabletMode.EDGE_ACTIONS },
        { "TabletEdgeBottom", Kind.TEXT, "start", TabletMode.EDGE_ACTIONS },
        { "ScreenOffMinutes", Kind.INT, "10", "0|1|2|5|10|15|30|60" },
        { "SleepMinutes", Kind.INT, "0", "0|10|15|30|60|120" },
        { "LockOnScreenOff", Kind.BOOL, "true", "" },
        { "WelcomeDone", Kind.BOOL, "false", "" },
        { "SlideshowEnabled", Kind.BOOL, "false", "" },
        { "SlideshowMinutes", Kind.INT, "10", "" },
        { "WallpaperFolder", Kind.OPTIONAL, "", "" },
    };

    /// The faintest taskbar Settings offers (TaskbarOpacity, in percent): below it the labels wash out on a bright wallpaper.
    public const int TASKBAR_OPACITY_MIN = 30;

    /// TaskbarTint's values: "" the smoked glass, "accent" the accent, or any colour as #RRGGBB (the shell deepens a
    /// pale one: Crimson.Theme.taskbar_tint).
    public static bool is_taskbar_tint (string value) {
        if (value == "" || value == "accent") return true;
        if (value.length != 7 || value[0] != '#') return false;
        for (int i = 1; i < 7; i++) if (!value[i].isxdigit ()) return false;
        return true;
    }

    /// The accents, as the C# shell's ThemeService had them.
    public const string[] ACCENTS = { "Blue\t#0078D4", "Crimson\t#C8102E", "Green\t#107C10", "Orange\t#D83B01",
                                      "Purple\t#744DA9", "Teal\t#00828A", "Gray\t#5D5A58" };

    /// Settings' pages and the words that find them (the C# shell's SettingsLauncher.PageDirectory).
    public const string[] PAGES = {
        "Appearance\ttheme dark light accent colour color font",
        "Desktop & Taskbar\ttaskbar pinned labels desktop icons virtual desktops task view position top left right bottom move tint colour color opacity transparency glass title bars window chrome frame",
        "Tablet mode\ttouch touchscreen finger swipe edge gesture fold convertible 2-in-1 detach on-screen keyboard large controls",
        "Wallpapers\tbackground picture slideshow wallpaper search download",
        "Wi-Fi & Network\twifi wi-fi internet ethernet wired airplane network vpn hidden",
        "Sound\tvolume speaker headphones microphone audio output input",
        "Bluetooth\theadphones pair device mouse keyboard",
        "Mouse\tpointer cursor speed wheel natural scrolling size theme",
        "Displays\tscreen monitor resolution rotate mirror projector scale night light warm blue light",
        "Printers\tprint printer cups queue test page",
        "Default apps\topen with browser default program",
        "Startup apps\tsign in autostart programs",
        "Power & battery\tidle sleep lock power mode",
        "Date & time\ttimezone clock date",
        "Users\taccounts login password add user administrator",
        "Region & keyboard\tlanguage layout locale",
        "Crimson Online\tweb browser privacy history bookmarks cookies cache permissions zoom import",
        "Accessibility\tsize scale bigger text zoom contrast motion animation cursor pointer sounds keyboard screen reader orca",
        "Account\tpassword user photo child parental lock screen",
        "Software Updates\tupdate upgrade version release channel testing packages",
        "Diagnostics\tcrash log error bug report system info toolbox tools memory uptime kernel storage disks processes task manager software",
        "Games\tpong blocks mahjongg gems scores",
        "About\tversion licence license source code suggestion feedback committee",
    };

    public const int WARMEST = 2000;
    public const int COOLEST = 5500;
    private const string PIN = "TaskbarPin.";

    private Settings settings;
    private Apps? apps;
    /// What's installed, for the keys that name one (fonts come from the desktop: Pango, which this can't use).
    public string[] fonts = {};
    public string[] cursor_themes = {};
    public string[] gtk_themes = {};
    public string[] icon_themes = {};
    /// The sound themes: "id\tName".
    public string[] sound_themes = {};
    /// Where the system's data is (XDG_DATA_DIRS and the person's own), for finding themes.
    public string[] data_dirs;
    /// Whether the system's sign-in (PAM) can check the lock screen's password: the desktop looks, as this has no libpam.
    public bool system_auth_available = false;
    public bool screen_reader_installed = false;
    public bool keyboard_installed = false;
    /// Whether the screens took night light's tint: -1 not known yet (NightLight.supported).
    public int night_light_supported = -1;
    /// Tablet mode as it is now, for its page.
    public TabletMode? tablet = null;
    /// Whether the desktop is the session (redstaros-session sets REDSTAR_SESSION): it then starts the sign-in
    /// programs and minds the idle time, rather than a host desktop.
    public static bool is_session () { return Environment.get_variable ("REDSTAR_SESSION") == "1"; }

    /// Raised after a change Settings made, with the key (the desktop applies what it can).
    public signal void changed (string key);

    public ShellSettings (Settings settings, Apps? apps = null) {
        this.settings = settings;
        this.apps = apps;
        string[] d = { Environment.get_user_data_dir (), Path.build_filename (Environment.get_home_dir (), ".icons") };
        foreach (var s in Environment.get_system_data_dirs ()) d += s;
        data_dirs = d;
        screen_reader_installed = Environment.find_program_in_path ("orca") != null;
        keyboard_installed = Environment.find_program_in_path ("squeekboard") != null;
    }

    /// Looks for the installed themes (call again when they may have changed).
    public void find_themes () {
        var cursors = new GenericArray<string> ();
        var icons = new GenericArray<string> ();
        var gtk = new GenericArray<string> ();
        var sounds = new GenericArray<string> ();
        foreach (var dir in data_dirs) {
            var icon_dir = dir.has_suffix ("/.icons") ? dir : Path.build_filename (dir, "icons");
            foreach (var name in names_in (icon_dir)) {
                var at = Path.build_filename (icon_dir, name);
                if (name != "CrimsonPointer" && FileUtils.test (Path.build_filename (at, "cursors"), FileTest.IS_DIR))
                    add_once (cursors, name);
                if (name != "default" && name != "hicolor" && name != "locolor"
                    && FileUtils.test (Path.build_filename (at, "index.theme"), FileTest.EXISTS)
                    && !only_cursors (at)) add_once (icons, name);
            }
            if (dir.has_suffix ("/.icons")) continue;
            var theme_dir = Path.build_filename (dir, "themes");
            foreach (var name in names_in (theme_dir))
                if (name != "Adwaita" && (FileUtils.test (Path.build_filename (theme_dir, name, "gtk-3.0"), FileTest.IS_DIR)
                                          || FileUtils.test (Path.build_filename (theme_dir, name, "gtk-4.0"), FileTest.IS_DIR)))
                    add_once (gtk, name);
            var sound_dir = Path.build_filename (dir, "sounds");
            foreach (var name in names_in (sound_dir)) {
                var index = Path.build_filename (sound_dir, name, "index.theme");
                if (!FileUtils.test (index, FileTest.EXISTS)) continue;
                string label = name;
                try {
                    var k = new KeyFile ();
                    k.load_from_file (index, KeyFileFlags.NONE);
                    label = k.get_string ("Sound Theme", "Name");
                } catch (Error e) { }
                bool seen = false;
                foreach (var s in sounds.data) if (s.has_prefix (name + "\t")) seen = true;
                if (!seen) sounds.add (name + "\t" + label);
            }
        }
        cursor_themes = sorted (cursors);
        icon_themes = sorted (icons);
        gtk_themes = sorted (gtk);
        sound_themes = sorted (sounds);
    }

    private static string[] names_in (string dir) {
        string[] list = {};
        try {
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null) if (FileUtils.test (Path.build_filename (dir, n), FileTest.IS_DIR)) list += n;
        } catch (Error e) { }
        return list;
    }

    private static bool only_cursors (string theme) {
        foreach (var n in names_in (theme)) if (n != "cursors") return false;
        return true;
    }

    private static void add_once (GenericArray<string> list, string name) {
        foreach (var s in list.data) if (s == name) return;
        list.add (name);
    }

    private static string[] sorted (GenericArray<string> list) {
        list.sort ((a, b) => a.collate (b));
        return list.data;
    }

    private static string? find_key (string name) {
        foreach (var k in KEYS) if (k.name == name) return name;
        return null;
    }

    private static Key? key_of (string name) {
        foreach (var k in KEYS) if (k.name == name) return k;
        return null;
    }

    private static bool is_bool (string v) { return v == "true" || v == "false"; }

    private static bool in_list (string v, string[] list) {
        foreach (var s in list) if (s == v) return true;
        return false;
    }

    private bool sounds_on () {
        return FileUtils.test (Paths.config_file ("sounds-on"), FileTest.EXISTS);
    }

    /// A key's value now, as text (true/false, numbers as the C# shell wrote them).
    public string get (string name) {
        if (name == "CursorTheme") return settings.cursor_theme == "AeroGlass" ? "" : settings.cursor_theme;
        if (name == "Sounds") return sounds_on () ? "true" : "false";
        if (name in BrowserData.keys ()) return BrowserData.get_setting (name);
        // an older desktop offered "Developer", the same as an administrator
        if (name == "AccountType") return settings.account_type == "Child" ? "Child" : "Admin";
        if (name == "StyleOtherApps") return settings.get_bool (name, Environment.get_variable ("REDSTAR_SESSION") == "1") ? "true" : "false";
        if (name == "SoundTheme") return settings.get_optional (name) ?? "modern-minimal-ui";
        var k = key_of (name);
        if (k == null) return "";
        switch (k.kind) {
            case Kind.BOOL: return settings.get_bool (name, k.fallback == "true") ? "true" : "false";
            case Kind.INT: return settings.get_int (name, int.parse (k.fallback)).to_string ();
            case Kind.DOUBLE: return number (settings.get_double (name, double.parse (k.fallback)));
            case Kind.TEXT: return settings.get_string (name, k.fallback);
            default: return settings.get_optional (name) ?? "";
        }
    }

    /// 14 as "14", 1.25 as "1.25": the culture-free way the C# shell wrote numbers.
    public static string number (double d) {
        if (d == Math.floor (d) && d.abs () < 1e9) return ((int64) d).to_string ();
        return "%g".printf (d).replace (",", ".");
    }

    /// Every key and its value, and what Settings shows beside them (the C# shell's ShellSettings.All).
    public HashTable<string, string> all (bool in_redstar_comp = true) {
        var t = new HashTable<string, string> (str_hash, str_equal);
        foreach (var k in KEYS) t.insert (k.name, get (k.name));
        foreach (var n in new string[] { "Sounds", "StyleOtherApps" }) t.insert (n, get (n));
        foreach (var n in BrowserData.keys ()) t.insert (n, get (n));
        if (!screen_reader_installed) t.remove ("ScreenReaderOn");
        if (!keyboard_installed) t.remove ("OnScreenKeyboardAuto");
        t.insert ("WallpaperPath", settings.get_optional ("WallpaperPath") ?? "");
        t.insert ("CollectionFolder", Paths.wallpapers_dir ());
        t.insert ("ScreenReaderInstalled", screen_reader_installed ? "true" : "false");
        t.insert ("KeyboardUnavailable", keyboard_installed ? ""
                  : "Install Squeekboard for an on-screen keyboard (Arch/CachyOS: pacman -S squeekboard · Debian/Ubuntu: apt install squeekboard).");
        t.insert ("OnScreenKeyboardAvailable", keyboard_installed ? "true" : "false");
        t.insert ("OnScreenKeyboardSupported", "true");
        t.insert ("SystemAuthAvailable", system_auth_available ? "true" : "false");
        t.insert ("HasLockPassword", LockPassword.is_set (settings) ? "true" : "false");
        t.insert ("InRedStarComp", in_redstar_comp ? "true" : "false");
        t.insert ("Qt6ctInstalled", Environment.find_program_in_path ("qt6ct") != null ? "true" : "false");
        t.insert ("SessionManagesIdle", is_session () ? "true" : "false");
        t.insert ("IdleInhibitors", "");
        bool charging;
        int battery = Status.battery (out charging);
        t.insert ("BatteryStatus", battery >= 0 ? "%d%%%s".printf (battery, charging ? ", charging" : "") : "");
        if (battery >= 0) {
            t.insert ("BatteryPercent", battery.to_string ());
            t.insert ("BatteryCharging", charging ? "true" : "false");
        }
        foreach (var s in sound_themes) {
            var p = s.split ("\t", 2);
            t.insert ("SoundThemeLabel." + p[0], p[1]);
        }
        if (apps != null) {
            var pinned = settings.pinned_apps;
            foreach (var a in apps.all ()) {
                if (a.builtin == "") continue;
                t.insert (PIN + a.builtin, a.builtin in pinned ? "true" : "false");
                t.insert ("TaskbarPinLabel." + a.builtin, a.name);
            }
        }
        return t;
    }

    /// What else Settings' pages show (the C# shell's ShellSettings.Overview); version is this desktop's.
    public HashTable<string, string> overview (string version) {
        var t = new HashTable<string, string> (str_hash, str_equal);
        t.insert ("NightLightFrom", settings.get_string ("NightLightFrom", "21:00"));
        t.insert ("NightLightTo", settings.get_string ("NightLightTo", "07:00"));
        t.insert ("TabletActive", tablet != null && tablet.on ? "true" : "false");
        t.insert ("TabletTouchscreen", tablet != null && tablet.touchscreen ? "true" : "false");
        t.insert ("TabletReports", tablet != null && tablet.reports ? "true" : "false");
        t.insert ("TabletFolded", tablet != null && tablet.folded ? "true" : "false");
        t.insert ("NightLightSupported", night_light_supported != 0 ? "true" : "false");
        t.insert ("CanScheduleSunset", NightLight.can_schedule_sunset () ? "true" : "false");
        t.insert ("BrowserSearchEngines", string.joinv ("\n", BrowserData.ENGINES));
        t.insert ("AccountName", Environment.get_user_name ());
        t.insert ("ComputerName", Environment.get_host_name ());
        t.insert ("AccountType", get ("AccountType"));
        t.insert ("AvatarPath", settings.get_optional ("AvatarPath") ?? "");
        t.insert ("AvatarChoices", Paths.avatars_dir ());
        t.insert ("InstalledVersion", version);
        t.insert ("InstallKind", "System package");
        t.insert ("SelfUpdating", "false");
        t.insert ("HasUpdateFeed", "false");
        t.insert ("LastUpdateCheck", "");
        return t;
    }

    /// Settings' choices of font, pointer, GTK and icon theme, and (with sounds) of sound theme: "Key\tvalue[\tlabel]".
    public string[] appearance (bool with_sounds) {
        string[] list = {};
        foreach (var f in fonts) list += "UiFont\t" + f;
        foreach (var c in cursor_themes) list += "CursorTheme\t" + c;
        foreach (var g in gtk_themes) list += "GtkTheme\t" + g;
        foreach (var i in icon_themes) list += "IconTheme\t" + i;
        if (with_sounds) foreach (var s in sound_themes) list += "SoundTheme\t" + s;
        return list;
    }

    /// Null when the change may be made, else why not.
    public string? check (string name, string value) {
        if (name.has_prefix (PIN)) {
            if (apps == null || apps.find (name.substring (PIN.length)) == null) return "no such setting";
            return is_bool (value) ? null : "expected true or false";
        }
        if (name in BrowserData.keys ()) return BrowserData.takes (name, value) ? null : "not a value " + name + " takes";
        if (name == "Sounds" || name == "StyleOtherApps")
            return is_bool (value) ? null : "expected true or false";
        var k = key_of (name);
        if (k == null) return "no such setting";
        bool ok;
        switch (name) {
            case "Accent":
                // one of the list, or one a theme pack may have (readable white text on it, visible on dark)
                string? why;
                ok = Crimson.ThemePack.accent_usable (value.up (), out why);
                foreach (var a in ACCENTS) if (a.split ("\t")[1].down () == value.down ()) ok = true;
                break;
            case "UiFont": ok = value == "" || in_list (value, fonts); break;
            case "CursorTheme": ok = value == "" || in_list (value, cursor_themes); break;
            case "GtkTheme": ok = value == "" || in_list (value, gtk_themes); break;
            case "IconTheme": ok = value == "" || in_list (value, icon_themes); break;
            case "SoundTheme":
                ok = false;
                foreach (var s in sound_themes) if (s.split ("\t")[0] == value) ok = true;
                break;
            case "NightLightKelvin":
                int64 kelvin;
                ok = int64.try_parse (value, out kelvin) && kelvin >= WARMEST && kelvin <= COOLEST;
                break;
            case "TaskbarOpacity":
                int64 percent;
                ok = int64.try_parse (value, out percent) && percent >= TASKBAR_OPACITY_MIN && percent <= 100;
                break;
            case "TaskbarTint": ok = is_taskbar_tint (value); break;
            case "SlideshowMinutes":
                int64 m;
                ok = int64.try_parse (value, out m) && m >= 1 && m <= 1440;
                break;
            case "UpdateUrl": ok = value == "" || value.has_prefix ("https://"); break;
            case "SkippedVersion": ok = value == ""; break;
            case "ScreenReaderOn": ok = is_bool (value) && screen_reader_installed; break;
            case "OnScreenKeyboardAuto": ok = is_bool (value) && keyboard_installed; break;
            case "WallpaperFolder": ok = value == "" || (Path.is_absolute (value) && FileUtils.test (value, FileTest.IS_DIR)); break;
            default:
                if (k.kind == Kind.BOOL) ok = is_bool (value);
                else if (k.choices != "" || k.kind == Kind.TEXT) ok = in_list (value, k.choices.split ("|"));
                else ok = true;
                break;
        }
        if (ok && k.kind == Kind.DOUBLE) {
            double d;
            ok = double.try_parse (value, out d);
        }
        return ok ? null : "not a value " + name + " takes";
    }

    /// Makes a checked change and saves it; false (and nothing changed) when check () says no.
    public bool set (string name, string value) throws Error {
        if (check (name, value) != null) return false;
        if (name.has_prefix (PIN)) {
            var id = name.substring (PIN.length);
            var pinned = settings.pinned_apps;
            bool now = id in pinned;
            if (now != (value == "true")) {
                string[] next = {};
                foreach (var p in pinned) if (p != id) next += p;
                if (value == "true") next += id;
                settings.set_strv ("PinnedApps", next);
            }
        } else if (name == "Sounds") {
            var flag = Paths.config_file ("sounds-on");
            if (value == "true") FileUtils.set_contents (flag, "");
            else FileUtils.remove (flag);
            changed (name);
            return true;
        } else if (name in BrowserData.keys ()) {
            BrowserData.set_setting (name, value);
            changed (name);
            return true;
        } else if (name == "StyleOtherApps") {
            settings.set_bool (name, value == "true");
        } else {
            var k = key_of (name);
            switch (k.kind) {
                case Kind.BOOL: settings.set_bool (name, value == "true"); break;
                case Kind.INT: settings.set_int (name, int.parse (value)); break;
                case Kind.DOUBLE: settings.set_double (name, double.parse (value)); break;
                case Kind.TEXT: settings.set_string (name, name == "Accent" ? value.up () : value); break;
                default:
                    // a colour in capitals, as the accent (worked out first: Vala freed a nested ?:'s copy too soon)
                    string stored = name == "TaskbarTint" && value.has_prefix ("#") ? value.up () : value;
                    settings.set_string (name, stored == "" ? null : stored);
                    break;
            }
        }
        settings.save ();
        changed (name);
        return true;
    }

    /// Night light's hours ("HH:MM" each).
    public bool set_night_hours (string from, string to) throws Error {
        if (!is_time (from) || !is_time (to)) return false;
        settings.set_string ("NightLightFrom", from);
        settings.set_string ("NightLightTo", to);
        settings.save ();
        changed ("NightLightFrom");
        return true;
    }

    private static bool is_time (string t) {
        if (t.length != 5 || t[2] != ':') return false;
        for (int i = 0; i < 5; i++) if (i != 2 && !t[i].isdigit ()) return false;
        int h = int.parse (t[0:2]), m = int.parse (t[3:5]);
        return h < 24 && m < 60;
    }

    /// Whether the key exists at all (for tests and the desktop).
    public static bool known (string name) { return find_key (name) != null || name == "Sounds" || name == "StyleOtherApps" || name in BrowserData.keys (); }
}

}
