// SPDX-License-Identifier: GPL-3.0-or-later
// What the desktop does in the background when it is the session, the parts without GTK or a bus (for the tests):
// the system's updates (the C# shell's SystemUpdates) and the portal's set-up (its PortalSetup).
namespace Session {

namespace Updates {
    /// What the notification says: "3 updates are ready, 1 for security."
    public string ready_text (Crimson.Core.PackageUpdate[] list) {
        int sec = 0;
        foreach (var u in list) if (u.security) sec++;
        return "%d update%s ready".printf (list.length, list.length == 1 ? " is" : "s are") + (sec > 0 ? ", %d for security.".printf (sec) : ".");
    }

    /// Once a day: not again within 20 hours of the last look (LastSystemUpdateCheck, as the C# shell writes it).
    public bool due (string? last, DateTime now) {
        if (last == null || last == "") return true;
        var t = new DateTime.from_iso8601 (last, new TimeZone.local ());
        return t == null || now.difference (t) >= 20 * TimeSpan.HOUR;
    }

    /// Whether a look counts as the day's. One that failed or found no network is made again at the next sign-in.
    public bool settled (Crimson.Core.UpdateState state) {
        return state != Crimson.Core.UpdateState.FAILED && state != Crimson.Core.UpdateState.OFFLINE;
    }

    /// The time to keep as LastSystemUpdateCheck: local, without a zone, as .NET writes a local DateTime.
    public string stamp (DateTime now) { return now.format ("%Y-%m-%dT%H:%M:%S"); }
}

namespace Portal {
    public const string OLD_CONFIG = "# written by Crimson Banner OS: screenshots and screen sharing through xdg-desktop-portal-wlr (redstar-comp)\n" +
        "[preferred]\n" +
        "default=gtk\n" +
        "org.freedesktop.impl.portal.Screenshot=wlr\n" +
        "org.freedesktop.impl.portal.ScreenCast=wlr\n";
    // Until 27.1 uploads, Open and Save were the GTK portal's own picker.
    public const string GTK_CONFIG = OLD_CONFIG + "org.freedesktop.impl.portal.FileChooser=gtk\n";
    // Our own file chooser (utilities/src/filechooser.vala); GTK's only where ours isn't installed.
    public const string CHOOSER_CONFIG = OLD_CONFIG + "org.freedesktop.impl.portal.FileChooser=crimson;gtk\n";
    // And our own print prompt (utilities/src/print.vala), the same way.
    public const string CONFIG = CHOOSER_CONFIG + "org.freedesktop.impl.portal.Print=crimson-print;gtk\n";
    // Match the exact previous generated file when upgrading. Leave personal configs alone.
    public const string OLD_WLR_CONFIG = "# written by Crimson Banner OS: share the screen without a picker (slurp/wofi need layer-shell, which redstar-comp lacks)\n" +
        "[screencast]\nchooser_type=none\nmax_fps=60\n";

    // xdpw supplies the available sources on stdin and accepts only an exact line back.
    // Never return stdout on cancellation or status 127 (missing picker can trigger fallback).
    public const string MONITOR_CONFIG = "# Crimson Banner OS screen sharing\n" +
        "[screencast]\nchooser_type=dmenu\n" +
        "chooser_cmd=pick=$(/usr/bin/zenity --list --title='Share your screen?' " +
        "--column='Choose a screen to share' --ok-label='Share') || exit 1; printf '%s\\n' \"$pick\"\n" +
        "max_fps=60\n";

    public const string WLR_CONFIG = "# Crimson Banner OS screen sharing\n" +
        "[screencast]\nchooser_type=dmenu\n" +
        "chooser_cmd=pick=$(/usr/bin/zenity --list --title='Share a window or monitor?' " +
        "--column='Choose what to share' --width=650 --ok-label='Share') || exit 1; printf '%s\\n' \"$pick\"\n" +
        "max_fps=60\n";

    // Only replace an exact copy of a previous generated file. Never follow personal links.
    private int write_config (string path, string config, string[] old, bool create = true) {
        if (FileUtils.test (path, FileTest.IS_SYMLINK)) return 0;
        try {
            if (FileUtils.test (path, FileTest.EXISTS)) {
                if (!FileUtils.test (path, FileTest.IS_REGULAR)) return 0;
                string previous;
                size_t length;
                FileUtils.get_contents (path, out previous, out length);
                if (length != previous.length || !(previous in old)) return 0;
            } else if (!create) return 0;
            FileUtils.set_contents (path, config);
            return 1;
        } catch (FileError e) { return 0; }
    }

    /// Prefer a desktop-specific picker. Other desktops keep their own portal settings.
    public int write_configs (string config_dir) {
        int wrote = 0;
        var dir = Path.build_filename (config_dir, "xdg-desktop-portal");
        var wlr = Path.build_filename (config_dir, "xdg-desktop-portal-wlr");
        DirUtils.create_with_parents (dir, 0755);
        DirUtils.create_with_parents (wlr, 0755);
        foreach (var name in new string[] { "redstar-portals.conf", "redstaros-portals.conf" })
            wrote += write_config (Path.build_filename (dir, name), CONFIG, { OLD_CONFIG, GTK_CONFIG, CHOOSER_CONFIG });
        string[] old = { OLD_WLR_CONFIG, MONITOR_CONFIG };
        wrote += write_config (Path.build_filename (wlr, "RedStar"), WLR_CONFIG, old);
        wrote += write_config (Path.build_filename (wlr, "config"), WLR_CONFIG, old, false);
        return wrote;
    }
}

}
