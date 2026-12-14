// SPDX-License-Identifier: GPL-3.0-or-later
// What crimson-install-system says on its standard output, one line at a time: "step N NAME", "progress P",
// "error TEXT", "done". No GTK here: test/unit.vala checks it.
namespace Installer {

public enum Said { NOTHING, STEP, PROGRESS, ERROR, DONE }

namespace Progress {
    /// The steps as the person sees them, in crimson-install-system's order (its STEPS).
    public const string[,] STEPS = {
        { "checks", "Checking the disk" },
        { "partition", "Dividing the disk" },
        { "format", "Preparing the file systems" },
        { "mount", "Opening the new system" },
        { "copy", "Copying the system" },
        { "system", "Giving it its own identity" },
        { "fstab", "Writing down its disks" },
        { "region", "Setting the language, keyboard and clock" },
        { "account", "Making your account" },
        { "services", "Turning on its services" },
        { "cleanup", "Leaving the live system behind" },
        { "initramfs", "Preparing it to start" },
        { "bootloader", "Installing the boot menu" },
        { "finish", "Finishing" }
    };

    public int count () { return STEPS.length[0]; }

    public string label (string name) {
        for (int i = 0; i < STEPS.length[0]; i++) if (STEPS[i, 0] == name) return STEPS[i, 1];
        return name;
    }

    public int index (string name) {
        for (int i = 0; i < STEPS.length[0]; i++) if (STEPS[i, 0] == name) return i;
        return -1;
    }

    /// One line read: what it is, and its text (the step's name, the percent, the error).
    public Said parse (string line, out string text) {
        text = "";
        var l = line.strip ();
        if (l == "done") return Said.DONE;
        if (l.has_prefix ("progress ")) { text = l.substring (9).strip (); return Said.PROGRESS; }
        if (l.has_prefix ("error ")) { text = l.substring (6).strip (); return Said.ERROR; }
        if (l.has_prefix ("step ")) {
            var parts = l.split (" ", 3);
            if (parts.length == 3) { text = parts[2]; return Said.STEP; }
        }
        return Said.NOTHING;
    }

    /// "About 4 minutes left", from how long the install has taken to reach this percent.
    public string time_left (int64 elapsed_seconds, int percent) {
        if (percent < 12 || elapsed_seconds < 20) return "Working out how long it will take.";
        double left = elapsed_seconds * (100.0 - percent) / percent;
        int minutes = (int) Math.ceil (left / 60.0);
        if (minutes <= 1) return "About a minute left.";
        return "About %d minutes left.".printf (minutes);
    }
}

}
