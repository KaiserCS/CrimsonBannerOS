// SPDX-License-Identifier: GPL-3.0-or-later
private class DiagnosticsControls : Gtk.Box {
    private DBusConnection? bus;
    private bool sample;
    private Gtk.Label status = Utility.status_line ();
    private Gtk.TextBuffer facts = new Gtk.TextBuffer (null);
    private Gtk.TextBuffer crashes = new Gtk.TextBuffer (null);
    private Gtk.TextBuffer browser = new Gtk.TextBuffer (null);
    private Gtk.Button copy = new Gtk.Button.with_label ("Copy system facts");
    private Gtk.Button export_button = new Gtk.Button.with_label ("Export diagnostics…");
    private Gtk.Button clear = new Gtk.Button.with_label ("Clear logs…");

    public DiagnosticsControls (DBusConnection? bus, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.bus = bus;
        this.sample = sample;
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        export_button.add_css_class ("primary");
        actions.append (export_button);
        actions.append (copy);
        var open = new Gtk.Button.with_label ("Open logs folder");
        var log_actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        log_actions.append (open);
        log_actions.append (clear);
        append (actions);
        append (log_actions);
        append (status);
        add_output ("System facts", facts, 190);
        add_output ("Crash log", crashes, 110);
        add_output ("Browser log", browser, 110);

        copy.clicked.connect (() => {
            get_clipboard ().set_text (facts.text);
            status.label = "System facts copied.";
        });
        export_button.clicked.connect (choose_export_folder);
        open.clicked.connect (() => open_logs.begin ());
        clear.clicked.connect (confirm_clear);
        copy.sensitive = false;
        export_button.sensitive = bus != null && !sample;
        open.sensitive = bus != null && !sample;
        clear.sensitive = bus != null && !sample;
        if (sample) {
            facts.text = "System: Linux\nArchitecture: X64\nSession: Wayland";
            crashes.text = "No errors recorded.";
            browser.text = "No errors recorded.";
            copy.sensitive = true;
        } else load.begin ();
    }

    private void add_output (string title, Gtk.TextBuffer buffer, int height) {
        var label = new Gtk.Label (title);
        label.add_css_class ("h2");
        label.xalign = 0;
        append (label);
        var view = new Gtk.TextView.with_buffer (buffer);
        view.editable = false;
        view.monospace = true;
        view.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        view.top_margin = 6;
        view.bottom_margin = 6;
        view.left_margin = 8;
        view.right_margin = 8;
        view.update_property (Gtk.AccessibleProperty.LABEL, title, -1);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        scroll.min_content_height = height;
        scroll.child = view;
        append (scroll);
    }

    private async Variant call (string method, string signature, int timeout = 15000, Variant? args = null) throws Error {
        if (bus == null) throw new IOError.NOT_CONNECTED ("The desktop is unavailable.");
        return yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
            method, args, new VariantType (signature), DBusCallFlags.NO_AUTO_START, timeout);
    }

    private async void load (string success = "") {
        status.label = "Reading diagnostics…";
        try {
            var result = yield call ("DiagnosticsData", "(sss)");
            string system, crash_text, browser_text;
            result.get ("(sss)", out system, out crash_text, out browser_text);
            facts.text = system;
            crashes.text = crash_text == "" ? "No errors recorded." : crash_text;
            browser.text = browser_text == "" ? "No errors recorded." : browser_text;
            copy.sensitive = true;
            status.label = success;
        } catch (Error error) {
            status.label = "Could not read diagnostics. Refresh settings and try again.";
        }
    }

    private void choose_export_folder () {
        var chooser = new Gtk.FileDialog ();
        chooser.title = "Choose a folder for diagnostics";
        chooser.accept_label = "Export here";
        var desktop = Environment.get_user_special_dir (UserDirectory.DESKTOP);
        if (desktop != null && FileUtils.test (desktop, FileTest.IS_DIR))
            chooser.initial_folder = File.new_for_path (desktop);
        chooser.select_folder.begin (get_root () as Gtk.Window, null, (obj, result) => {
            try {
                var file = chooser.select_folder.end (result);
                var path = file.get_path ();
                if (path != null) export_logs.begin (path);
                else status.label = "Choose a folder on this computer.";
            } catch (Error error) {
                if (!(error is Gtk.DialogError.DISMISSED || error is Gtk.DialogError.CANCELLED))
                    status.label = "Could not open the folder picker.";
            }
        });
    }

    private async void export_logs (string path) {
        export_button.sensitive = false;
        status.label = "Exporting diagnostics…";
        try {
            var result = yield call ("ExportDiagnostics", "(s)", 60000, new Variant ("(s)", path));
            status.label = "Saved " + result.get_child_value (0).get_string ();
        } catch (Error error) {
            status.label = "Could not export diagnostics. Check that you can save files in this folder and try again.";
        }
        export_button.sensitive = true;
    }

    private async void open_logs () {
        try { yield call ("OpenLogsFolder", "()"); }
        catch (Error error) { status.label = "Could not open the logs folder."; }
    }

    private void confirm_clear () {
        var dialog = new Gtk.AlertDialog ("Clear stored error logs?");
        dialog.buttons = { "Clear logs", "Cancel" };
        dialog.cancel_button = 1;
        dialog.default_button = 1;
        dialog.choose.begin (get_root () as Gtk.Window, null, (obj, result) => {
            try { if (dialog.choose.end (result) == 0) clear_logs.begin (); }
            catch (Error error) { }
        });
    }

    private async void clear_logs () {
        try {
            yield call ("ClearDiagnosticLogs", "()");
            yield load ("Error logs cleared.");
        } catch (Error error) {
            status.label = "Could not clear the logs.";
        }
    }
}
