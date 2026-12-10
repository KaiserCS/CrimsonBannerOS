// SPDX-License-Identifier: GPL-3.0-or-later
// What the taskbar's status button shows (RedStarOS/Services/SystemInfo.cs): the network (Wi-Fi, wired or none,
// from /sys/class/net), the battery (/sys/class/power_supply) and the volume (pactl, PipeWire's or PulseAudio's).
// The folders can be another root, for the tests.
namespace Session.Status {

    /// "wifi", "wired" or "offline": a Wi-Fi interface that's up wins, then any other that's up (not loopback,
    /// not a bridge or a virtual one).
    public string network_kind (string root = "/sys/class/net") {
        bool wired = false;
        Dir d;
        try { d = Dir.open (root); } catch (FileError e) { return "offline"; }
        string? n;
        while ((n = d.read_name ()) != null) {
            if (n == "lo") continue;
            var dir = Path.build_filename (root, n);
            string state = read (Path.build_filename (dir, "operstate"));
            if (state != "up") continue;
            if (FileUtils.test (Path.build_filename (dir, "wireless"), FileTest.IS_DIR)) return "wifi";
            // bridges, tunnels and virtual machines' interfaces don't count as a cable
            if (FileUtils.test (Path.build_filename (dir, "bridge"), FileTest.IS_DIR)) continue;
            if (n.has_prefix ("veth") || n.has_prefix ("virbr") || n.has_prefix ("docker") || n.has_prefix ("tun")
                || n.has_prefix ("tap") || n.has_prefix ("wg")) continue;
            wired = true;
        }
        return wired ? "wired" : "offline";
    }

    /// The battery's charge in percent (-1: no battery), and whether it's charging.
    public int battery (out bool charging, string root = "/sys/class/power_supply") {
        charging = false;
        Dir d;
        try { d = Dir.open (root); } catch (FileError e) { return -1; }
        string? n;
        while ((n = d.read_name ()) != null) {
            var dir = Path.build_filename (root, n);
            if (read (Path.build_filename (dir, "type")) != "Battery") continue;
            if (read (Path.build_filename (dir, "scope")) == "Device") continue;      // a mouse's or a pad's
            var cap = read (Path.build_filename (dir, "capacity"));
            if (cap == "") continue;
            var status = read (Path.build_filename (dir, "status"));
            charging = status == "Charging" || status == "Full";
            return int.parse (cap).clamp (0, 100);
        }
        return -1;
    }

    /// The volume from `pactl get-sink-volume @DEFAULT_SINK@` ("Volume: front-left: 32768 /  50% / …"): the first
    /// channel's percent, or -1.
    public int parse_volume (string text) {
        int i = text.index_of ("%");
        if (i <= 0) return -1;
        int s = i;
        while (s > 0 && text[s - 1].isdigit ()) s--;
        return s < i ? int.parse (text.substring (s, i - s)) : -1;
    }

    /// `pactl get-sink-mute @DEFAULT_SINK@`: "Mute: yes".
    public bool parse_mute (string text) { return text.strip ().has_suffix ("yes"); }

    /// The volume icon's name for a level.
    public string volume_icon (int volume, bool muted) {
        if (muted || volume <= 0) return "audio-volume-muted-symbolic";
        if (volume < 40) return "audio-volume-low-symbolic";
        if (volume < 75) return "audio-volume-medium-symbolic";
        return "audio-volume-high-symbolic";
    }

    /// The battery icon's name (the freedesktop names GTK's own icons carry).
    public string battery_icon (int percent, bool charging) {
        int step = (percent + 5) / 10 * 10;
        return "battery-level-%d%s-symbolic".printf (step.clamp (0, 100), charging ? "-charging" : "");
    }

    private string read (string file) {
        try { string t; FileUtils.get_contents (file, out t); return t.strip (); }
        catch (FileError e) { return ""; }
    }
}
