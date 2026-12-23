// SPDX-License-Identifier: GPL-3.0-or-later
// The installed programs: the freedesktop .desktop files (the C# shell's DesktopEntries.cs and AppRegistry.cs).
// Our own apps are .desktop files too (utilities/, X-CrimsonBanner-Builtin=<id>), so one list holds everything the
// taskbar pins and Start shows, and a pin keeps the id the C# shell wrote: "files" for one of ours, "linux:<file>"
// for any other program, "rs:<id>" in Start's pins.
namespace Session {

public class App : Object {
    public string name { get; construct; }
    public string exec { get; construct; }
    public string path { get; construct; }
    public bool terminal { get; set; }
    public string categories { get; set; default = ""; }
    public string? icon { get; set; }
    public string? wm_class { get; set; }
    public string mime_types { get; set; default = ""; }
    public string keywords { get; set; default = ""; }
    public string generic_name { get; set; default = ""; }
    public string comment { get; set; default = ""; }
    /// One of ours (crimson-*.desktop, or marked X-CrimsonBanner-App).
    public bool ours { get; set; }
    /// The C# shell's id for one of its own apps ("files", "online"…), or "".
    public string builtin { get; set; default = ""; }

    public App (string name, string exec, string path) {
        Object (name: name, exec: exec, path: path);
    }

    /// The taskbar's id: the built-in app's own, else "linux:" and the .desktop file.
    public string id { owned get { return builtin != "" ? builtin : "linux:" + path; } }

    /// The file's name without ".desktop" (org.gnome.Nautilus, firefox).
    public string file_id { owned get { var b = Path.get_basename (path); return b.has_suffix (".desktop") ? b[0:b.length - 8] : b; } }
}

public class Apps : Object {
    private string[] dirs;
    private App[] cache = {};
    private string? signature = null;
    private HashTable<string, App?> by_class = new HashTable<string, App?> (str_hash, str_equal);

    /// The built-in apps whose .desktop file carries no X-CrimsonBanner-Builtin key: by file name.
    private const string[] ALIASES = { "org.redstaros.Online", "online", "redstar-online", "online" };

    /// The program folders (XDG_DATA_DIRS and the usual places), or the given ones (the tests).
    public Apps (string[]? dirs = null) {
        if (dirs != null) { this.dirs = dirs; return; }
        string[] d = { Path.build_filename (Environment.get_user_data_dir (), "applications") };
        foreach (var x in Environment.get_system_data_dirs ()) d += Path.build_filename (x, "applications");
        foreach (var x in new string[] { "/usr/share/applications", "/usr/local/share/applications",
                                          "/var/lib/flatpak/exports/share/applications",
                                          Path.build_filename (Environment.get_user_data_dir (), "flatpak/exports/share/applications"),
                                          "/var/lib/snapd/desktop/applications" })
            if (!(x in d)) d += x;
        this.dirs = d;
    }

    /// Raised when the list was read again (a program was installed or removed).
    public signal void changed ();

    private string current_signature () {
        var sb = new StringBuilder ();
        foreach (var d in dirs) {
            try {
                var info = File.new_for_path (d).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
                sb.append (info.get_attribute_uint64 (FileAttribute.TIME_MODIFIED).to_string ());
            } catch (Error e) { sb.append ("-"); }
            sb.append ("|");
        }
        return sb.str;
    }

    /// The installed programs by name; read again when one of their folders changed since the last time.
    public App[] all () {
        var sig = current_signature ();
        if (signature != null && sig == signature) return cache;
        bool again = signature != null;
        signature = sig;
        by_class.remove_all ();
        var seen_files = new HashTable<string, bool> (str_hash, str_equal);
        var seen_names = new HashTable<string, bool> (str_hash, str_equal);
        var list = new GenericArray<App> ();
        foreach (var d in dirs) {
            Dir dir;
            try { dir = Dir.open (d); } catch (FileError e) { continue; }
            var names = new GenericArray<string> ();
            string? n;
            while ((n = dir.read_name ()) != null) if (n.has_suffix (".desktop")) names.add (n);
            names.sort (strcmp);
            foreach (var f in names.data) {
                // the first folder that has a file wins (the user's own copy over the system's)
                if (seen_files.contains (f)) continue;
                seen_files.insert (f, true);
                var app = parse (Path.build_filename (d, f));
                if (app == null) continue;
                var key = app.name.casefold ();
                if (seen_names.contains (key)) continue;
                seen_names.insert (key, true);
                list.add (app);
            }
        }
        list.sort ((a, b) => strcmp (a.name.casefold (), b.name.casefold ()));
        cache = list.data;
        if (again) changed ();
        return cache;
    }

    /// Forgets what was read: the next all () reads again.
    public void reload () { signature = null; }

    /// One .desktop file, or null when it isn't a program to show (hidden, not an application, broken).
    public static App? parse (string file) {
        var k = new KeyFile ();
        try {
            k.load_from_file (file, KeyFileFlags.NONE);
            const string G = "Desktop Entry";
            if (k.has_key (G, "Type") && k.get_string (G, "Type") != "Application") return null;
            if (flag (k, "NoDisplay") || flag (k, "Hidden")) return null;
            if (!k.has_key (G, "Name") || !k.has_key (G, "Exec")) return null;
            var app = new App (k.get_locale_string (G, "Name"), k.get_string (G, "Exec"), file);
            app.terminal = flag (k, "Terminal");
            app.categories = text (k, "Categories");
            app.icon = k.has_key (G, "Icon") ? k.get_string (G, "Icon") : null;
            app.wm_class = k.has_key (G, "StartupWMClass") ? k.get_string (G, "StartupWMClass") : null;
            app.mime_types = text (k, "MimeType");
            app.keywords = k.has_key (G, "Keywords") ? k.get_locale_string (G, "Keywords") : "";
            app.generic_name = k.has_key (G, "GenericName") ? k.get_locale_string (G, "GenericName") : "";
            app.comment = k.has_key (G, "Comment") ? k.get_locale_string (G, "Comment") : "";
            app.builtin = text (k, "X-CrimsonBanner-Builtin");
            for (int i = 0; app.builtin == "" && i + 1 < ALIASES.length; i += 2)
                if (app.file_id == ALIASES[i]) app.builtin = ALIASES[i + 1];
            app.ours = flag (k, "X-CrimsonBanner-App") || app.builtin != "" || Path.get_basename (file).down ().has_prefix ("crimson-");
            return app;
        } catch (Error e) {
            return null;
        }
    }

    private static bool flag (KeyFile k, string key) {
        try { return k.has_key ("Desktop Entry", key) && k.get_string ("Desktop Entry", key).down () == "true"; }
        catch (Error e) { return false; }
    }

    private static string text (KeyFile k, string key) {
        try { return k.has_key ("Desktop Entry", key) ? k.get_string ("Desktop Entry", key) : ""; }
        catch (Error e) { return ""; }
    }

    /// The app behind a pin: "files" (ours), "rs:files" (Start's), "linux:/…/x.desktop".
    public App? find (string id) {
        var want = id.has_prefix ("rs:") ? id.substring (3) : id;
        if (want.has_prefix ("linux:")) {
            var file = want.substring (6);
            if (!file.has_suffix (".desktop")) {
                // the C# shell's Start kept a Linux program by its name ("linux:Inkscape")
                foreach (var a in all ()) if (a.name == file) return a;
                return null;
            }
            foreach (var a in all ()) if (a.path == file) return a;
            return FileUtils.test (file, FileTest.EXISTS) ? parse (file) : null;
        }
        if (want.has_prefix ("app:")) {
            // one of ours from Software, by its file name ("rs:app:crimson-atlas")
            var fid = want.substring (4);
            foreach (var a in all ()) if (a.file_id == fid) return a;
            return null;
        }
        foreach (var a in all ()) if (a.builtin == want) return a;
        return null;
    }

    /// The app a window belongs to, from its app id (Wayland) or WM_CLASS (X11): StartupWMClass, the .desktop
    /// file's name (org.gnome.Nautilus), its last part (Nautilus), the program, then the name.
    public App? for_window (string instance, string cls = "") {
        if (instance == "" && cls == "") return null;
        var key = (instance + "|" + cls).down ();
        if (by_class.contains (key)) return by_class.lookup (key);
        var apps = all ();
        App? found = null;
        foreach (var a in apps) if (eq (a.wm_class, cls) || eq (a.wm_class, instance)) { found = a; break; }
        if (found == null)
            foreach (var a in apps) if (eq (a.file_id, cls) || eq (a.file_id, instance)) { found = a; break; }
        if (found == null)
            foreach (var a in apps) {
                var parts = a.file_id.split (".");
                var last = parts[parts.length - 1];
                if (eq (last, cls) || eq (last, instance)) { found = a; break; }
            }
        if (found == null)
            foreach (var a in apps) {
                var t = tokenize (a.exec);
                if (t.length == 0) continue;
                var exe = Path.get_basename (t[0]);
                if (eq (exe, instance) || eq (exe, cls)) { found = a; break; }
            }
        if (found == null)
            foreach (var a in apps) if (eq (a.name, cls) || eq (a.name, instance)) { found = a; break; }
        by_class.insert (key, found);
        return found;
    }

    private static bool eq (string? a, string b) {
        return a != null && a != "" && b != "" && a.down () == b.down ();
    }

    /// Crimson Banner's own: built in, or one of ours installed from Software.
    public static bool is_ours (App a) { return a.builtin != "" || a.ours; }

    /// How Start keeps a program in its pins and its recent list (the C# shell's keys): "rs:files" for a built-in
    /// app, "rs:app:<file name>" for one of ours from Software, "linux:<.desktop file>" for any other.
    public static string start_key (App a) {
        if (a.builtin != "") return "rs:" + a.builtin;
        if (a.ours) return "rs:app:" + a.file_id;
        return "linux:" + a.path;
    }

    /// <key> first in a recent list, once, keeping at most <max>.
    public static string[] push_front (string[] list, string key, int max) {
        string[] r = { key };
        foreach (var k in list) if (k != key && r.length < max) r += k;
        return r;
    }

    /// The kind of program a Linux program is, for Start's Linux tab (finer than our own apps' groups).
    public static string linux_group (string categories) {
        var c = new HashTable<string, bool> (str_hash, str_equal);
        foreach (var x in categories.split (";")) if (x.strip () != "") c.insert (x.strip (), true);
        const string[] MAP = { "Network", "Internet", "WebBrowser", "Internet", "AudioVideo", "Multimedia", "Audio", "Multimedia",
                               "Video", "Multimedia", "Graphics", "Graphics", "Economy", "Economics",
                               "Finance", "Economics", "Office", "Office", "Development", "Development",
                               "Game", "Games", "Education", "Education", "Science", "Education", "Settings", "Settings",
                               "System", "System Tools", "Utility", "Utilities" };
        for (int i = 0; i < MAP.length; i += 2) if (c.contains (MAP[i])) return MAP[i + 1];
        return "Other";
    }

    /// Our own apps' group (Office, Economics, Education, Media, Games, Online, Utilities, System). A subject comes
    /// before Office, so an app can name both (Planner: Office;Science;Economy).
    public static string group_of (string categories) {
        var c = new HashTable<string, bool> (str_hash, str_equal);
        foreach (var x in categories.split (";")) if (x.strip () != "") c.insert (x.strip ().down (), true);
        if (c.contains ("game")) return "Games";
        foreach (var x in new string[] { "economy", "finance" })
            if (c.contains (x)) return "Economics";
        if (c.contains ("maps")) return "Online";          // Atlas, though maps are Education by the menu spec
        foreach (var x in new string[] { "education", "science", "literature" })
            if (c.contains (x)) return "Education";
        if (c.contains ("office")) return "Office";
        foreach (var x in new string[] { "audiovideo", "audio", "video", "graphics", "photography" })
            if (c.contains (x)) return "Media";
        foreach (var x in new string[] { "network", "webbrowser", "email", "chat" })
            if (c.contains (x)) return "Online";
        foreach (var x in new string[] { "system", "settings" })
            if (c.contains (x)) return "System";
        return "Utilities";
    }

    /// An Exec line split into words, its quoting undone (the Desktop Entry spec's rules).
    public static string[] tokenize (string exec) {
        string[] tokens = {};
        var sb = new StringBuilder ();
        bool quoted = false, have = false;
        for (int i = 0; i < exec.length; i++) {
            char c = exec[i];
            if (c == '\\' && quoted && i + 1 < exec.length) { sb.append_c (exec[++i]); have = true; continue; }
            if (c == '"') { quoted = !quoted; have = true; continue; }
            if ((c == ' ' || c == '\t') && !quoted) {
                if (have) { tokens += sb.str; sb.truncate (); have = false; }
                continue;
            }
            sb.append_c (c);
            have = true;
        }
        if (have) tokens += sb.str;
        return tokens;
    }

    /// The command that starts the app with the files given (%f %F %u %U filled, other field codes dropped; the
    /// files appended when the line has no place for them). A terminal program runs in Terminal.
    public static string[] command (App app, string[] files = {}) {
        var t = tokenize (app.exec);
        if (t.length == 0) return {};
        string[] argv = { t[0] };
        bool placed = false;
        for (int i = 1; i < t.length; i++) {
            var w = t[i];
            if (w == "%f" || w == "%u") { if (files.length > 0) argv += files[0]; placed = true; }
            else if (w == "%F" || w == "%U") { foreach (var f in files) argv += f; placed = true; }
            else if (w.length == 2 && w[0] == '%' && w[1] != '%') continue;
            else argv += w.replace ("%%", "%");
        }
        if (!placed) foreach (var f in files) argv += f;
        if (!app.terminal) return argv;
        string[] term = { "crimson-terminal", "--dir", Environment.get_home_dir (), "--" };
        foreach (var a in argv) term += a;
        return term;
    }

    /// Starts it, detached, in the home folder (false when it couldn't start).
    public static bool launch (App app, string[] files = {}) {
        var argv = command (app, files);
        if (argv.length == 0) return false;
        try {
            Process.spawn_async (Environment.get_home_dir (), argv, null, SpawnFlags.SEARCH_PATH, null, null);
            return true;
        } catch (SpawnError e) {
            warning ("could not start %s: %s", app.name, e.message);
            return false;
        }
    }
}

}
