// SPDX-License-Identifier: GPL-3.0-or-later
// Settings → Diagnostics (the C# shell's Services/Diagnostics.cs): facts that help explain a problem (no personal
// files, no passwords), the logs' last lines, a zip of it all to attach to a bug report, and clearing the logs. The zip
// is written here (stored, not compressed: logs are small), so it needs no program or library besides GLib.
namespace Session.Diagnostics {

    public const string[] EXPORTED = { "crash.log", "crash.log.old", "browser.log", "browser-error.log", "pointer-trace.log",
                                       "session.log", "session-testing.log" };
    public const string[] CLEARED = { "crash.log", "crash.log.old", "browser.log", "browser.log.old", "browser-error.log" };

    private string read (string path) {
        try {
            string text;
            FileUtils.get_contents (path, out text);
            return text;
        } catch (Error e) { return ""; }
    }

    /// A file's last lines.
    public string tail (string path, int lines) {
        var all = read (path).split ("\n");
        int from = int.max (0, all.length - lines);
        return string.joinv ("\n", all[from:all.length]);
    }

    private string tool (string t) { return Environment.find_program_in_path (t) != null ? "yes" : "no"; }

    private bool render_node () {
        try {
            var d = Dir.open ("/dev/dri");
            string? n;
            while ((n = d.read_name ()) != null) if (n.has_prefix ("renderD")) return true;
        } catch (Error e) { }
        return false;
    }

    /// The facts, "Key: value" a line. version: this desktop's; connected: whether redstar-comp is.
    public string facts (string version, bool connected) {
        string os = "Linux";
        foreach (var l in read ("/etc/os-release").split ("\n"))
            if (l.has_prefix ("PRETTY_NAME=")) os = l.substring (12).strip ().replace ("\"", "");
        var u = Posix.utsname ();
        var online = Environment.find_program_in_path ("crimson-online");
        var cache = Path.build_filename (Environment.get_user_cache_dir (), "redstaros", "online");
        string[] off = {};
        if (FileUtils.test (Path.build_filename (cache, "hwdecode-off"), FileTest.EXISTS)) off += "hardware video decoding off";
        if (FileUtils.test (Path.build_filename (cache, "gpu-off"), FileTest.EXISTS)) off += "GPU drawing off";
        var wlr = FileUtils.test ("/usr/lib/xdg-desktop-portal-wlr", FileTest.EXISTS)
                  || FileUtils.test ("/usr/libexec/xdg-desktop-portal-wlr", FileTest.EXISTS);
        string memory = "?";
        foreach (var l in read ("/proc/meminfo").split ("\n")) if (l.has_prefix ("MemTotal")) memory = l.replace ("MemTotal:", "").strip ();
        var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
        var display = Environment.get_variable ("DISPLAY");
        string[,] rows = {
            { "Crimson Banner OS", version + ", the new desktop (GTK)" },
            { "System", os },
            { "Kernel", read ("/proc/sys/kernel/osrelease").strip () },
            { "Architecture", u.machine },
            { "Session", (Environment.get_variable ("XDG_SESSION_TYPE") ?? "?") + (wayland != null ? " (Wayland)" : "")
                         + (display != null ? " DISPLAY=" + display : "") },
            { "Desktop", Environment.get_variable ("XDG_CURRENT_DESKTOP") ?? "?" },
            { "Compositor", Environment.get_variable ("REDSTAR_COMPOSITOR_RUNNING") == "redstar-comp"
                            ? "redstar-comp" + (connected ? ", connected" : ", not connected") : "none" },
            { "Screenshots", "grim %s, screen sharing portal (xdg-desktop-portal-wlr) %s".printf (tool ("grim"), wlr ? "yes" : "no") },
            { "Web browser", online != null ? "Crimson Online (WebKitGTK), " + online : "Crimson Online not installed" },
            { "Graphics", render_node () ? "GPU render node present" : "no GPU render node (/dev/dri)" },
            { "Browser fallbacks", off.length == 0 ? "none" : string.joinv (", ", off) },
            { "Video and Music (GStreamer)", "crimson-video %s, crimson-music %s, gst-inspect-1.0 %s".printf (
                Environment.find_program_in_path ("crimson-video") ?? "not installed",
                Environment.find_program_in_path ("crimson-music") ?? "not installed", tool ("gst-inspect-1.0")) },
            { "Tools", "nmcli %s, pactl %s, bluetoothctl %s, cups %s, xdg-open %s, localectl %s".printf (tool ("nmcli"), tool ("pactl"),
                tool ("bluetoothctl"), tool ("lpstat"), tool ("xdg-open"), tool ("localectl")) },
            { "Memory", memory } };
        var sb = new StringBuilder ();
        for (int i = 0; i < rows.length[0]; i++) sb.append ("%s: %s\n".printf (rows[i, 0], rows[i, 1]));
        return sb.str.strip ();
    }

    // ── a zip without compression (APPNOTE.TXT, "stored") ──

    private uint32[]? crc_table = null;

    public uint32 crc32 (uint8[] data) {
        if (crc_table == null) {
            crc_table = new uint32[256];
            for (uint32 n = 0; n < 256; n++) {
                uint32 c = n;
                for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? (uint32) 0xEDB88320 ^ (c >> 1) : c >> 1;
                crc_table[n] = c;
            }
        }
        uint32 c = (uint32) 0xFFFFFFFF;
        foreach (var b in data) c = crc_table[(c ^ b) & 0xFF] ^ (c >> 8);
        return c ^ (uint32) 0xFFFFFFFF;
    }

    private void le16 (ByteArray a, uint v) { a.append ({ (uint8) v, (uint8) (v >> 8) }); }
    private void le32 (ByteArray a, uint32 v) { a.append ({ (uint8) v, (uint8) (v >> 8), (uint8) (v >> 16), (uint8) (v >> 24) }); }

    /// A zip of the files given ("name", contents, …), stored.
    public uint8[] zip (string[] names, string[] contents, DateTime when) {
        var zipped = new ByteArray ();
        var central = new ByteArray ();
        uint dos_time = (when.get_hour () << 11) | (when.get_minute () << 5) | (when.get_second () / 2);
        uint dos_date = ((when.get_year () - 1980) << 9) | (when.get_month () << 5) | when.get_day_of_month ();
        for (int i = 0; i < names.length; i++) {
            uint8[] data = contents[i].data;
            var crc = crc32 (data);
            uint32 offset = zipped.len;
            uint8[] name = names[i].data;
            // the local header
            le32 (zipped, 0x04034b50); le16 (zipped, 20); le16 (zipped, 0x0800); le16 (zipped, 0);    // UTF-8 names, stored
            le16 (zipped, dos_time); le16 (zipped, dos_date);
            le32 (zipped, crc); le32 (zipped, data.length); le32 (zipped, data.length);
            le16 (zipped, name.length); le16 (zipped, 0);
            zipped.append (name);
            zipped.append (data);
            // its entry in the directory at the end
            le32 (central, 0x02014b50); le16 (central, 0x031e); le16 (central, 20); le16 (central, 0x0800); le16 (central, 0);
            le16 (central, dos_time); le16 (central, dos_date);
            le32 (central, crc); le32 (central, data.length); le32 (central, data.length);
            le16 (central, name.length); le16 (central, 0); le16 (central, 0); le16 (central, 0); le16 (central, 0);
            le32 (central, (uint32) 0x81a40000);        // a plain file, rw-r--r--
            le32 (central, offset);
            central.append (name);
        }
        uint32 start = zipped.len;
        zipped.append (central.data);
        le32 (zipped, 0x06054b50); le16 (zipped, 0); le16 (zipped, 0);
        le16 (zipped, names.length); le16 (zipped, names.length);
        le32 (zipped, central.len); le32 (zipped, start); le16 (zipped, 0);
        return zipped.steal ();
    }

    /// Writes redstar-diagnostics-<time>.zip in a folder: the facts and the logs. Its path.
    public string export (string folder, string facts_text, string? config = null) throws Error {
        DirUtils.create_with_parents (folder, 0755);
        var now = new DateTime.now_local ();
        var path = Path.build_filename (folder, "redstar-diagnostics-%s.zip".printf (now.format ("%Y%m%d-%H%M%S")));
        string[] names = { "system.txt" };
        string[] contents = { facts_text + "\n" };
        foreach (var f in EXPORTED) {
            var p = config != null ? Path.build_filename (config, f) : Paths.config_file (f);
            if (!FileUtils.test (p, FileTest.EXISTS)) continue;
            names += f;
            contents += f.has_prefix ("session") ? tail (p, 4000) : read (p);
        }
        FileUtils.set_data (path, zip (names, contents, now));
        return path;
    }

    public void clear_logs () {
        foreach (var f in CLEARED) FileUtils.unlink (Paths.config_file (f));
    }
}
