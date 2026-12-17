// SPDX-License-Identifier: GPL-3.0-or-later
// The system's sounds (the C# shell's Services/SystemSounds.cs): start-up, sign-in, notification, error and the
// screenshot camera, from a freedesktop sound theme (the Sound Theme Specification) chosen in Settings → Sound. The
// two that come with the system (Modern Minimal UI, the default, and Crimson Banner's chimes) are installed in
// /usr/share/sounds by the package. They play with paplay, pw-play, gst-play-1.0 or ffplay (aplay for WAV). Off until
// Settings turns them on (the file sounds-on, as the C# shell kept it). The start-up sound waits until the sound
// server has an output (play_when_ready).
namespace Session.Sounds {

    public const string DEFAULT_THEME = "modern-minimal-ui";

    /// Our events and the freedesktop names a theme may give their sound, best first.
    public string[] names_for (string event) {
        switch (event) {
            case "startup": return { "desktop-login", "service-login" };
            case "login": return { "service-login", "desktop-login" };
            case "notify": return { "message-new-instant", "dialog-information", "message", "bell" };
            case "error": return { "dialog-error", "dialog-warning", "bell" };
            case "camera": return { "screen-capture", "camera-shutter" };
            default: return {};
        }
    }

    public bool enabled () { return FileUtils.test (Paths.config_file ("sounds-on"), FileTest.EXISTS); }

    /// The theme chosen in Settings (the default when none is).
    public string theme (Settings s) { return s.get_optional ("SoundTheme") ?? DEFAULT_THEME; }

    /// The folders sound themes are in: ~/.local/share/sounds first, then each system data folder's.
    public string[] data_dirs () {
        string[] d = { Path.build_filename (Environment.get_user_data_dir (), "sounds") };
        foreach (var x in Environment.get_system_data_dirs ()) d += Path.build_filename (x, "sounds");
        return d;
    }

    /// The keys of an index.theme's [Sound Theme] group.
    public HashTable<string, string> read_index (string file) {
        var keys = new HashTable<string, string> (str_hash, str_equal);
        try {
            var k = new KeyFile ();
            k.load_from_file (file, KeyFileFlags.NONE);
            foreach (var key in k.get_keys ("Sound Theme")) keys.insert (key, k.get_value ("Sound Theme", key));
        } catch (Error e) { }
        return keys;
    }

    private string? theme_dir (string theme, string[] dirs) {
        if (theme == "" || theme.contains ("/") || theme.contains ("..")) return null;
        foreach (var d in dirs) {
            var dir = Path.build_filename (d, theme);
            if (FileUtils.test (Path.build_filename (dir, "index.theme"), FileTest.EXISTS)) return dir;
        }
        return null;
    }

    /// A freedesktop sound by name: in the theme's folders, then the themes it inherits, then "freedesktop".
    public string? lookup (string name, string theme, string[] dirs) {
        var seen = new GenericSet<string> (str_hash, str_equal);
        var queue = new Queue<string> ();
        queue.push_tail (theme);
        while (!queue.is_empty ()) {
            var t = queue.pop_head ();
            if (seen.contains (t)) continue;
            seen.add (t);
            var dir = theme_dir (t, dirs);
            if (dir != null) {
                var index = read_index (Path.build_filename (dir, "index.theme"));
                string[] subdirs = {};
                var d = index.lookup ("Directories");
                if (d != null) foreach (var x in d.split (",")) if (x.strip () != "") subdirs += x.strip ();
                subdirs += ".";
                foreach (var sub in subdirs)
                    foreach (var ext in new string[] { ".oga", ".ogg", ".wav" }) {
                        var f = Path.build_filename (dir, sub, name + ext);
                        if (FileUtils.test (f, FileTest.EXISTS)) return sub == "." ? Path.build_filename (dir, name + ext) : f;
                    }
                var inh = index.lookup ("Inherits");
                if (inh != null) foreach (var i in inh.split (",")) if (i.strip () != "") queue.push_tail (i.strip ());
            }
            if (queue.is_empty () && !seen.contains ("freedesktop")) queue.push_tail ("freedesktop");
        }
        return null;
    }

    /// The file for one of our events in a theme, or null when it (and those it inherits) has none.
    public string? file_for (string event, string theme, string[]? dirs = null) {
        foreach (var n in names_for (event)) {
            var f = lookup (n, theme, dirs ?? data_dirs ());
            if (f != null) return f;
        }
        return null;
    }

    /// Plays a sound file in the first player there is; false when there's none.
    public bool play_file (string file) {
        bool wav = file.down ().has_suffix (".wav");
        string[,] players = {
            { "paplay", "", "", "" }, { "pw-play", "", "", "" }, { "gst-play-1.0", "-q", "--no-interactive", "" },
            { "ffplay", "-nodisp", "-autoexit", "-loglevel quiet" }, { "aplay", "-q", "", "" } };
        for (int i = 0; i < players.length[0]; i++) {
            var p = players[i, 0];
            if (p == "aplay" && !wav) continue;
            if (Environment.find_program_in_path (p) == null) continue;
            string[] argv = { p };
            for (int j = 1; j < 4; j++) if (players[i, j] != "") foreach (var a in players[i, j].split (" ")) argv += a;
            argv += file;
            try {
                Process.spawn_async (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL
                                     | SpawnFlags.STDERR_TO_DEV_NULL, null, null);
                return true;
            } catch (Error e) { return false; }
        }
        return false;
    }

    /// Plays one of our events when sounds are on (or always, with force); false when nothing played.
    public bool play (Settings s, string event, bool force = false) {
        if (!force && !enabled ()) return false;
        var f = file_for (event, theme (s));
        return f != null && play_file (f);
    }

    /// Whether `pactl list short sinks` lists somewhere to play: any sink but PulseAudio's stand-in, auto_null.
    public bool has_output (string sinks) {
        foreach (var line in sinks.split ("\n")) {
            var f = line.split ("\t");
            if (f.length >= 2 && f[1].strip () != "" && f[1].strip () != "auto_null") return true;
        }
        return false;
    }

    /// Whether the sound server has an output yet; true when there's no pactl to ask.
    private async bool output_ready () {
        if (Environment.find_program_in_path ("pactl") == null) return true;
        var cancel = new Cancellable ();
        var guard = Timeout.add_seconds (3, () => { cancel.cancel (); return Source.REMOVE; });
        try {
            var p = new Subprocess (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE,
                                    "pactl", "list", "short", "sinks");
            string? text;
            yield p.communicate_utf8_async (null, cancel, out text, null);
            Source.remove (guard);
            return p.get_successful () && has_output (text ?? "");
        } catch (Error e) {
            if (!cancel.is_cancelled ()) Source.remove (guard);
            return false;
        }
    }

    /// The start-up sound. The desktop is up before the sound server has found the sound card (PipeWire and
    /// WirePlumber start with the session), and a sound played then goes nowhere, so this waits until there's an
    /// output, for up to wait_ms, then plays. Says in the session log when nothing could play.
    public async bool play_when_ready (Settings s, string event, int wait_ms = 15000) {
        if (!enabled ()) return false;
        var f = file_for (event, theme (s));
        if (f == null) {
            message ("sounds: the sound theme %s has no %s sound", theme (s), event);
            return false;
        }
        var until = get_monotonic_time () + (int64) wait_ms * 1000;
        while (!(yield output_ready ())) {
            if (get_monotonic_time () >= until) {
                message ("sounds: no sound output after %d s; playing the %s sound anyway", wait_ms / 1000, event);
                break;
            }
            Timeout.add (500, play_when_ready.callback);
            yield;
        }
        if (!play_file (f)) {
            message ("sounds: no player for %s (paplay, pw-play, gst-play-1.0 or ffplay)", f);
            return false;
        }
        return true;
    }

    /// GTK's and GNOME's sound settings follow ours, so other programs' sounds (through libcanberra) match.
    public void apply_to_other_programs (Settings s) {
        if (!LookAndFeel.styles_other_programs (s)) return;
        var t = theme (s);
        bool on = enabled ();
        foreach (var v in new string[] { "gtk-3.0", "gtk-4.0" }) {
            try {
                LookAndFeel.write_ini (Path.build_filename (Environment.get_user_config_dir (), v, "settings.ini"), "Settings",
                                       { "gtk-sound-theme-name=" + t, "gtk-enable-event-sounds=" + (on ? "1" : "0") });
            } catch (Error e) { warning ("sounds: %s: %s", v, e.message); }
        }
        if (Environment.find_program_in_path ("gsettings") == null) return;
        try {
            Process.spawn_async (null, { "gsettings", "set", "org.gnome.desktop.sound", "theme-name", t }, null,
                                 SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL, null, null);
            Process.spawn_async (null, { "gsettings", "set", "org.gnome.desktop.sound", "event-sounds", on ? "true" : "false" }, null,
                                 SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL, null, null);
        } catch (Error e) { warning ("sounds: gsettings: %s", e.message); }
    }
}
