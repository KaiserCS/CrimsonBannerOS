// SPDX-License-Identifier: GPL-3.0-or-later
// Programs that start at sign-in, the freedesktop.org way (the Desktop Application Autostart Specification), as the C#
// shell's Autostart did: .desktop files in ~/.config/autostart and in each $XDG_CONFIG_DIRS/autostart
// (/etc/xdg/autostart), the person's file of a name replacing the system's. Turning one off writes the person's copy
// with Hidden=true, as the specification says, so the system's file isn't touched. Settings lists and changes them
// (StartupEntries, SetStartupEntry); the desktop starts them when it is the session.
namespace Session {

public class StartupEntry : Object {
    public string file_name { get; set; default = ""; }
    public string name { get; set; default = ""; }
    public string exec { get; set; default = ""; }
    public string try_exec { get; set; default = ""; }
    public string comment { get; set; default = ""; }
    public bool hidden { get; set; }
    public bool terminal { get; set; }
    public string[] only_show_in = {};
    public string[] not_show_in = {};
    public string path { get; set; default = ""; }
    public bool user_file { get; set; }
    public bool has_system_file { get; set; }

    /// Whether it runs on this desktop: not hidden or switched off, and meant for it.
    public bool runs_here (string[] desktops) {
        if (hidden) return false;
        if (only_show_in.length > 0) {
            bool any = false;
            foreach (var d in only_show_in) if (Autostart.named (d, desktops)) any = true;
            if (!any) return false;
        }
        foreach (var d in not_show_in) if (Autostart.named (d, desktops)) return false;
        return true;
    }
}

public class Autostart : Object {
    public string user_dir;
    public string[] system_dirs;

    public Autostart (string? user_dir = null, string[]? system_dirs = null) {
        this.user_dir = user_dir ?? Path.build_filename (Environment.get_user_config_dir (), "autostart");
        if (system_dirs != null) this.system_dirs = system_dirs;
        else {
            string[] d = {};
            foreach (var c in Environment.get_system_config_dirs ()) d += Path.build_filename (c, "autostart");
            this.system_dirs = d;
        }
    }

    /// The desktop names OnlyShowIn and NotShowIn are compared with.
    public static string[] desktops () {
        string[] names = {};
        foreach (var n in (Environment.get_variable ("XDG_CURRENT_DESKTOP") ?? "").split (":")) if (n != "") names += n;
        foreach (var n in new string[] { "CrimsonBanner", "RedStar" }) if (!named (n, names)) names += n;
        return names;
    }

    public static bool named (string d, string[] desktops) {
        foreach (var x in desktops) if (x.down () == d.down ()) return true;
        return false;
    }

    private static string[] files (string dir) {
        string[] list = {};
        try {
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null) if (n.has_suffix (".desktop")) list += Path.build_filename (dir, n);
        } catch (Error e) { }
        return list;
    }

    /// Everything in the autostart folders, the person's file of a name winning over the system's, by name.
    public StartupEntry[] all () {
        var system = new HashTable<string, string> (str_hash, str_equal);
        for (int i = system_dirs.length - 1; i >= 0; i--)          // earlier XDG_CONFIG_DIRS win
            foreach (var f in files (system_dirs[i])) system.insert (Path.get_basename (f), f);
        var user = new HashTable<string, string> (str_hash, str_equal);
        foreach (var f in files (user_dir)) user.insert (Path.get_basename (f), f);
        var names = new GenericArray<string> ();
        system.foreach ((k, v) => names.add (k));
        user.foreach ((k, v) => { if (!system.contains (k)) names.add (k); });
        var list = new GenericArray<StartupEntry> ();
        foreach (var name in names.data) {
            bool is_user = user.contains (name);
            var e = parse (is_user ? user.lookup (name) : system.lookup (name), name, is_user, system.contains (name));
            // a person's file that only says Hidden=true: the system's entry, switched off
            if (e != null && is_user && e.exec == "" && system.contains (name)) {
                var s = parse (system.lookup (name), name, false, true);
                if (s != null) { s.hidden = e.hidden; s.path = e.path; s.user_file = true; e = s; }
            }
            if (e != null && e.exec != "") list.add (e);
        }
        list.sort ((a, b) => a.name.down ().collate (b.name.down ()));
        return list.data;
    }

    public static StartupEntry? parse (string path, string file_name, bool user_file, bool has_system) {
        string text;
        try { FileUtils.get_contents (path, out text); } catch (Error e) { return null; }
        var e = new StartupEntry ();
        e.file_name = file_name;
        e.name = file_name.has_suffix (".desktop") ? file_name[0:file_name.length - 8] : file_name;
        e.path = path;
        e.user_file = user_file;
        e.has_system_file = has_system;
        bool in_entry = false;
        string[] only = {}, not = {};
        foreach (var raw in text.split ("\n")) {
            var line = raw.strip ();
            if (line.has_prefix ("[")) { in_entry = line == "[Desktop Entry]"; continue; }
            if (!in_entry || line.has_prefix ("#")) continue;
            int eq = line.index_of ("=");
            if (eq <= 0) continue;
            var key = line[0:eq].strip ();
            var val = line.substring (eq + 1).strip ();
            switch (key) {
                case "Name": e.name = val; break;
                case "Exec": e.exec = val; break;
                case "TryExec": e.try_exec = val; break;
                case "Comment": e.comment = val; break;
                case "Terminal": e.terminal = val.down () == "true"; break;
                case "Hidden": e.hidden |= val.down () == "true"; break;
                case "X-GNOME-Autostart-enabled": e.hidden |= val.down () == "false"; break;
                case "OnlyShowIn": foreach (var d in val.split (";")) if (d != "") only += d; break;
                case "NotShowIn": foreach (var d in val.split (";")) if (d != "") not += d; break;
            }
        }
        e.only_show_in = only;
        e.not_show_in = not;
        return e;
    }

    /// What should start here (TryExec missing, or Crimson Banner itself, left out).
    public GenericArray<StartupEntry> to_run () {
        var list = new GenericArray<StartupEntry> ();
        var here = desktops ();
        foreach (var e in all ()) {
            if (!e.runs_here (here)) continue;
            if (e.try_exec != "" && (e.try_exec.contains ("/") ? !FileUtils.test (e.try_exec, FileTest.EXISTS)
                                                              : Environment.find_program_in_path (e.try_exec) == null)) continue;
            var t = Apps.tokenize (e.exec);
            if (t.length == 0) continue;
            var exe = Path.get_basename (t[0]).down ();
            if (exe.has_prefix ("redstar") || exe.has_prefix ("crimson-shell")) continue;
            list.add (e);
        }
        return list;
    }

    /// Turns an entry on or off for this person.
    public void set_enabled (StartupEntry e, bool on) throws Error {
        DirUtils.create_with_parents (user_dir, 0700);
        var mine = Path.build_filename (user_dir, e.file_name);
        if (on && e.has_system_file && e.user_file && only_an_override (mine)) { FileUtils.remove (mine); return; }
        string text;
        FileUtils.get_contents (e.user_file ? mine : e.path, out text);
        var lines = new GenericArray<string> ();
        foreach (var l in text.split ("\n"))
            if (!l.has_prefix ("Hidden=") && !l.has_prefix ("X-GNOME-Autostart-enabled=")) lines.add (l);
        while (lines.length > 0 && lines[lines.length - 1].strip () == "") lines.remove_index (lines.length - 1);
        int at = -1;
        for (int i = 0; i < lines.length; i++) if (lines[i].strip () == "[Desktop Entry]") { at = i; break; }
        if (at < 0) { lines.insert (0, "[Desktop Entry]"); at = 0; }
        lines.insert (at + 1, on ? "Hidden=false" : "Hidden=true");
        FileUtils.set_contents (mine, string.joinv ("\n", lines.data) + "\n");
    }

    // a person's copy made only to switch a system entry off
    private static bool only_an_override (string path) {
        string text;
        try { FileUtils.get_contents (path, out text); } catch (Error e) { return false; }
        foreach (var l in text.split ("\n")) if (l.strip () == "Hidden=true") return true;
        return false;
    }

    /// Adds an installed program (its .desktop file) to start at sign-in.
    public void add (string desktop_file) throws Error {
        DirUtils.create_with_parents (user_dir, 0700);
        string text;
        FileUtils.get_contents (desktop_file, out text);
        FileUtils.set_contents (Path.build_filename (user_dir, Path.get_basename (desktop_file)), text);
    }

    /// Removes the person's own entry (one with no system file behind it).
    public void remove (StartupEntry e) {
        if (e.user_file && !e.has_system_file) FileUtils.remove (e.path);
    }
}

}
