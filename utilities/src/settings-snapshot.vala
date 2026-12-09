// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

internal class SystemSnapshot : Gtk.Box {
    private Gtk.Grid facts = new Gtk.Grid ();
    private string report;
    private Gtk.Label feedback = status_line ();

    public SystemSnapshot () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 8);
        append (Crimson.kicker ("System snapshot"));
        var panel = Crimson.panel ();
        facts.column_spacing = 18;
        facts.row_spacing = 8;
        panel.append (facts);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var refresh = new Gtk.Button.with_label ("Refresh");
        refresh.clicked.connect (read_snapshot);
        actions.append (refresh);
        var copy = new Gtk.Button.with_label ("Copy summary");
        copy.clicked.connect (() => {
            get_clipboard ().set_text (report);
            feedback.label = "Summary copied.";
        });
        actions.append (copy);
        var save = new Gtk.Button.with_label ("Save summary…");
        save.clicked.connect (() => save_summary.begin ());
        actions.append (save);
        panel.append (actions);
        panel.append (feedback);
        append (panel);
        read_snapshot ();
    }

    private async void save_summary () {
        var dialog = new Gtk.FileDialog ();
        dialog.title = "Save system summary";
        dialog.initial_name = "system-summary.txt";
        string snapshot = report;
        try {
            var file = yield dialog.save (get_root () as Gtk.Window, null);
            yield file.replace_contents_async (snapshot.data, null, false, FileCreateFlags.NONE, null, null);
            feedback.label = "Summary saved.";
        } catch (Gtk.DialogError.DISMISSED e) {
        } catch (Error e) {
            feedback.label = "Couldn’t save the summary. " + e.message;
        }
    }

    private static string proc_text (string path) {
        try {
            string contents;
            FileUtils.get_contents (path, out contents);
            return contents.strip ();
        } catch (FileError e) { return ""; }
    }

    private void read_snapshot () {
        Gtk.Widget? child;
        while ((child = facts.get_first_child ()) != null) facts.remove (child);
        string kernel = proc_text ("/proc/sys/kernel/osrelease");
        double seconds;
        string uptime = double.try_parse (proc_text ("/proc/uptime").split (" ")[0], out seconds)
            ? uptime_text (seconds) : "Unavailable";
        int64 used, total;
        string memory = parse_meminfo (proc_text ("/proc/meminfo"), out used, out total)
            ? memory_text (used, total) : "Unavailable";
        string[] names = {"Operating system", "Kernel", "Memory in use", "Uptime"};
        string[] values = {Environment.get_os_info ("PRETTY_NAME") ?? "Linux",
                           kernel == "" ? "Unavailable" : kernel, memory, uptime};
        var summary = new StringBuilder ();
        for (int i = 0; i < names.length; i++) {
            facts.attach (Crimson.muted (names[i]), 0, i);
            var value = new Gtk.Label (values[i]);
            value.xalign = 0;
            value.selectable = true;
            value.wrap = true;
            facts.attach (value, 1, i);
            summary.append_printf ("%s: %s\n", names[i], values[i]);
        }
        report = summary.str;
        feedback.label = "";
    }
}
}
