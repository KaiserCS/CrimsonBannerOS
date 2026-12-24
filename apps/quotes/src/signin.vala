// SPDX-License-Identifier: GPL-3.0-or-later
// Opening at sign-in, the freedesktop.org way: the package puts crimson-quotes.desktop in /etc/xdg/autostart, and a
// person turns it off with a copy of their own in ~/.config/autostart that says Hidden=true. Settings → Apps → Startup
// reads and writes the same file the same way (shell/session/autostart.vala), so the two always agree. No GTK here.
namespace Quotes {

public class SignIn : Object {
    private const string FILE = "crimson-quotes.desktop";
    private string mine;
    private string[] system = {};
    private string settings;

    public SignIn (string? config = null, string[]? system_config = null) {
        var home = config ?? Environment.get_user_config_dir ();
        mine = Path.build_filename (home, "autostart", FILE);
        settings = Path.build_filename (home, "redstaros", "settings.json");
        string[] dirs = Environment.get_system_config_dirs ();
        if (system_config != null) dirs = system_config;
        foreach (var dir in dirs) system += Path.build_filename (dir, "autostart", FILE);
    }

    /// Whether Daily Quotes opens when the person signs in.
    public bool on {
        get {
            var text = read (mine) ?? system_text ();
            return text != null && !hidden (text);
        }
    }

    /// Whether the desktop starts anything at all at sign-in (Settings → Apps → Startup, "Start these programs when I sign in").
    public bool desktop_starts_programs () {
        try {
            var p = new Json.Parser ();
            p.load_from_file (settings);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return true;
            var n = root.get_object ().get_member ("RunAutostart");
            if (n == null || n.get_node_type () != Json.NodeType.VALUE) return true;
            return n.get_value_type () == typeof (string) ? n.get_string ().down () != "false" : n.get_boolean ();
        } catch (Error e) { return true; }          // no settings yet: it does
    }

    public void set_on (bool yes) throws Error {
        if (yes == on) return;
        var base_text = system_text ();
        var plain = without_marks (read (mine) ?? base_text ?? built_in ());
        // the system's file says it already: the person's copy was only there to turn it off
        if (yes && base_text != null && plain == without_marks (base_text) && !hidden (base_text)) {
            if (FileUtils.remove (mine) != 0) throw new FileError.FAILED ("%s: %s", mine, strerror (errno));
            return;
        }
        DirUtils.create_with_parents (Path.get_dirname (mine), 0700);
        FileUtils.set_contents (mine, plain.replace ("[Desktop Entry]\n", "[Desktop Entry]\nHidden=%s\n".printf (yes ? "false" : "true")));
    }

    private static string? read (string path) {
        string text;
        try { FileUtils.get_contents (path, out text); } catch (Error e) { return null; }
        return text;
    }

    private string? system_text () {
        foreach (var path in system) {
            var text = read (path);
            if (text != null) return text;
        }
        return null;
    }

    // the package's own file, for a copy run without being installed
    private static string built_in () throws Error {
        return (string) resources_lookup_data ("/org/redstaros/Quotes/autostart.desktop", ResourceLookupFlags.NONE).get_data ();
    }

    private static bool hidden (string text) {
        foreach (var line in text.split ("\n")) {
            var l = line.replace (" ", "").down ();
            if (l == "hidden=true" || l == "x-gnome-autostart-enabled=false") return true;
        }
        return false;
    }

    private static string without_marks (string text) {
        string[] kept = {};
        foreach (var line in text.strip ().split ("\n"))
            if (!line.has_prefix ("Hidden") && !line.has_prefix ("X-GNOME-Autostart-enabled")) kept += line;
        var plain = string.joinv ("\n", kept) + "\n";
        return plain.contains ("[Desktop Entry]\n") ? plain : "[Desktop Entry]\n" + plain;
    }
}

}
