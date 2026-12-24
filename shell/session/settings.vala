// SPDX-License-Identifier: GPL-3.0-or-later
// The desktop's settings: ~/.config/redstaros/settings.json, the file the C# shell wrote (its Settings class, one
// key per property, PascalCase). This reads and writes it as JSON, key by key: keys this desktop doesn't know (a
// newer or an older shell's) are kept as they are, and a key that's missing reads as the C# shell's default.
// Saving writes a new file and moves it over the old one, so a crash never leaves half a file.
namespace Session {

public class Settings : Object {
    private Json.Object root;
    public string path { get; private set; }

    /// Raised after a change (by set_*), with the key.
    public signal void changed (string key);

    public Settings (string? path = null) {
        this.path = path ?? Paths.config_file ("settings.json");
        reload ();
    }

    /// Reads the file again (an unreadable or broken file reads as no settings: every default).
    public void reload () {
        root = new Json.Object ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var n = p.get_root ();
            if (n != null && n.get_node_type () == Json.NodeType.OBJECT) root = n.get_object ();
        } catch (Error e) { }
    }

    public bool has (string key) {
        return root.has_member (key) && root.get_member (key).get_node_type () != Json.NodeType.NULL;
    }

    private Json.Node? value_of (string key) {
        return has (key) ? root.get_member (key) : null;
    }

    public string get_string (string key, string fallback = "") {
        var n = value_of (key);
        return n != null && n.get_value_type () == typeof (string) ? n.get_string () : fallback;
    }

    /// A text setting that may be unset (the wallpaper, the font…): null when it is.
    public string? get_optional (string key) {
        var n = value_of (key);
        return n != null && n.get_value_type () == typeof (string) ? n.get_string () : null;
    }

    public bool get_bool (string key, bool fallback = false) {
        var n = value_of (key);
        return n != null && n.get_value_type () == typeof (bool) ? n.get_boolean () : fallback;
    }

    public int get_int (string key, int fallback = 0) {
        var n = value_of (key);
        if (n == null || n.get_node_type () != Json.NodeType.VALUE) return fallback;
        var t = n.get_value_type ();
        if (t == typeof (int64)) return (int) n.get_int ();
        if (t == typeof (double)) return (int) n.get_double ();
        return fallback;
    }

    public double get_double (string key, double fallback = 0) {
        var n = value_of (key);
        if (n == null || n.get_node_type () != Json.NodeType.VALUE) return fallback;
        var t = n.get_value_type ();
        if (t == typeof (double)) return n.get_double ();
        if (t == typeof (int64)) return (double) n.get_int ();
        return fallback;
    }

    /// A list of texts; a missing key reads as <fallback>, an empty list as empty (the person emptied it).
    public string[] get_strv (string key, string[] fallback = {}) {
        var n = value_of (key);
        if (n == null || n.get_node_type () != Json.NodeType.ARRAY) return fallback;
        string[] list = {};
        var array = n.get_array ();
        for (uint i = 0; i < array.get_length (); i++) {
            var e = array.get_element (i);
            if (e.get_node_type () == Json.NodeType.VALUE && e.get_value_type () == typeof (string)) list += e.get_string ();
        }
        return list;
    }

    /// An object setting (Windows: each app's saved place), or null.
    public Json.Object? get_object (string key) {
        var n = value_of (key);
        return n != null && n.get_node_type () == Json.NodeType.OBJECT ? n.get_object () : null;
    }

    public void set_string (string key, string? value) {
        if (value == null) root.set_null_member (key);
        else root.set_string_member (key, value);
        changed (key);
    }

    public void set_bool (string key, bool value) { root.set_boolean_member (key, value); changed (key); }
    public void set_int (string key, int value) { root.set_int_member (key, value); changed (key); }
    public void set_double (string key, double value) { root.set_double_member (key, value); changed (key); }

    public void set_strv (string key, string[] value) {
        var a = new Json.Array ();
        foreach (var v in value) a.add_string_element (v);
        root.set_array_member (key, a);
        changed (key);
    }

    /// Writes the file (pretty, as the C# shell did): a new file moved over the old one.
    public void save () throws Error {
        DirUtils.create_with_parents (Path.get_dirname (path), 0700);
        var g = new Json.Generator ();
        g.pretty = true;
        g.indent = 2;
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (root);
        g.set_root (n);
        var tmp = path + ".tmp";
        g.to_file (tmp);
        FileUtils.rename (tmp, path);
    }

    // ── the keys the desktop itself reads, with the C# shell's defaults (the C# shell's SettingsStore.cs) ──

    public const string[] DEFAULT_PINNED_APPS = { "files", "online", "video" };
    public const string[] DEFAULT_START_PINS = { "rs:files", "rs:online", "rs:studio", "rs:software", "rs:settings",
                                                  "rs:terminal", "rs:calculator", "rs:notes" };

    public string[] pinned_apps { owned get { return get_strv ("PinnedApps", DEFAULT_PINNED_APPS); } }
    public string[] start_pins { owned get { return get_strv ("StartPins", DEFAULT_START_PINS); } }
    public bool clock_24h { get { return get_bool ("Clock24h", false); } }
    /// Every taskbar shows every screen's windows (else each shows the windows on its own screen).
    public bool taskbar_all_screens { get { return get_bool ("TaskbarAllScreens", false); } }
    /// The screen's edge the taskbar runs along (TaskbarPosition: bottom, top, left or right).
    public TaskbarEdge taskbar_edge { get { return TaskbarEdge.parse (get_string ("TaskbarPosition", "bottom")); } }
    public bool taskbar_labels { get { return get_bool ("TaskbarLabels", true); } }
    public string cursor_theme {
        owned get {
            var name = get_string ("CursorTheme");
            return name == "" || name == "CrimsonPointer" ? "AeroGlass" : name;
        }
    }
    public string theme { owned get { return get_string ("Theme", "Dark"); } }
    public string accent { owned get { return get_string ("Accent", "#C8102E"); } }
    /// The chosen wallpaper, else Crimson Banner's default (when it's installed); null for the plain red. One chosen from
    /// the collection that a later version left out is the default again.
    public string? wallpaper { owned get {
        var p = get_optional ("WallpaperPath");
        if (p != null && p != "" && (Path.get_dirname (p) != Paths.wallpapers_dir () || FileUtils.test (p, FileTest.EXISTS))) return p;
        var d = Paths.default_wallpaper ();
        return FileUtils.test (d, FileTest.EXISTS) ? d : null;
    } }
    public bool slideshow { get { return get_bool ("SlideshowEnabled", false); } }
    public int slideshow_minutes { get { return get_int ("SlideshowMinutes", 10); } }
    public int desktop_count { get { return int.max (1, get_int ("DesktopCount", 1)); } }
    public bool reduce_motion { get { return get_bool ("ReduceMotion", false); } }
    public bool high_contrast { get { return get_bool ("HighContrast", false); } }
    public double ui_scale { get { return get_double ("UiScale", 1.0); } }
    /// Start: the banner hanging from the taskbar, or (off) the round badge.
    public bool start_banner { get { return get_bool ("StartBanner", true); } }
    /// Start's tab: "redstar" (our apps) or "linux".
    public string start_section { owned get { return get_string ("StartSection", "redstar"); } }
    /// Start's recent programs, newest first (Start's keys, as the pins).
    public string[] recent_apps { owned get { return get_strv ("RecentApps"); } }
    public string? avatar_path { owned get { return get_optional ("AvatarPath"); } }
    /// "Admin" or "Child" (a child sees only our own apps).
    public string account_type { owned get { return get_string ("AccountType", "Admin"); } }

    /// A virtual desktop's name: the one given, or "Desktop n" (n from 1).
    public string desktop_name (int index) {
        var names = get_strv ("DesktopNames");
        if (index >= 0 && index < names.length && names[index].strip () != "") return names[index];
        return "Desktop %d".printf (index + 1);
    }
}

}
