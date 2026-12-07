// SPDX-License-Identifier: GPL-3.0-or-later
// First native Settings slice. The shell remains the authority for persisted settings.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Settings", args,
        (app, sample) => new SettingsWindow (app, sample));
}

class SettingsWindow : Gtk.ApplicationWindow {
    private bool sample;
    private bool busy = false;
    private Gtk.Box controls = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.Label status = new Gtk.Label ("");
    private HashTable<string, string> values = new HashTable<string, string> (str_hash, str_equal);

    public SettingsWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "System Settings");
        this.sample = sample;
        set_default_size (780, 560);
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        root.margin_start = root.margin_end = root.margin_top = root.margin_bottom = 24;
        var title = new Gtk.Label ("System Settings");
        title.xalign = 0;
        title.add_css_class ("display");
        root.append (title);
        var refresh = new Gtk.Button.with_label ("Refresh settings");
        refresh.halign = Gtk.Align.START;
        refresh.clicked.connect (() => reload.begin ());
        root.append (refresh);
        status.xalign = 0;
        status.wrap = true;
        root.append (status);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.vexpand = true;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = controls;
        root.append (scroll);
        child = root;
        if (sample) {
            values.insert ("Theme", "Dark");
            values.insert ("HighContrast", "false");
            values.insert ("ReduceMotion", "false");
            values.insert ("Sounds", "true");
            render ();
            status.label = "Preview — changes are not saved.";
        } else reload.begin ();
    }

    private async void read_settings () throws Error {
        var bus = yield Bus.get (BusType.SESSION);
        var reply = yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell",
            "org.redstaros.Shell", "GetSettings", null, new VariantType ("(a{ss})"),
            DBusCallFlags.NO_AUTO_START, 3000);
        var next = new HashTable<string, string> (str_hash, str_equal);
        var iter = reply.get_child_value (0).iterator ();
        string key, value;
        while (iter.next ("{ss}", out key, out value)) next.insert (key, value);
        values = next;
    }

    private async void reload () {
        if (busy || sample) return;
        busy = true;
        controls.sensitive = false;
        try {
            yield read_settings ();
            render ();
            status.label = "";
            controls.sensitive = true;
        } catch (Error e) {
            status.label = "Could not read settings. Refresh to try again.";
        }
        busy = false;
    }

    private async void change (string key, string value) {
        if (busy) return;
        if (sample) {
            values.insert (key, value);
            render ();
            return;
        }
        busy = true;
        controls.sensitive = false;
        status.label = "Applying change…";
        bool verified = false;
        try {
            var bus = yield Bus.get (BusType.SESSION);
            yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell",
                "org.redstaros.Shell", "SetSetting", new Variant ("(ss)", key, value),
                null, DBusCallFlags.NO_AUTO_START, 3000);
            yield read_settings ();
            verified = true;
            status.label = values.lookup (key) == value ? "Change confirmed by the shell." :
                "The shell did not accept the requested value.";
        } catch (Error e) {
            status.label = "Could not confirm the change. Refresh before trying again.";
        }
        render ();
        controls.sensitive = verified;
        busy = false;
    }

    private void render () {
        Gtk.Widget? child;
        while ((child = controls.get_first_child ()) != null) controls.remove (child);
        controls.append (Crimson.kicker ("Appearance"));
        var theme = values.lookup ("Theme");
        if (theme != null) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            row.add_css_class ("panel");
            var label = new Gtk.Label ("Theme");
            label.xalign = 0; label.hexpand = true;
            row.append (label);
            var choices = new Gtk.DropDown.from_strings ({"Dark", "Light", "System"});
            choices.selected = theme == "Dark" ? 0 : theme == "Light" ? 1 : theme == "System" ? 2 : Gtk.INVALID_LIST_POSITION;
            choices.update_property (Gtk.AccessibleProperty.LABEL, "Theme", -1);
            choices.notify["selected"].connect (() => {
                if (choices.selected < 3) {
                    string[] names = {"Dark", "Light", "System"};
                    change.begin ("Theme", names[choices.selected]);
                }
            });
            row.append (choices);
            controls.append (row);
        }
        controls.append (Crimson.kicker ("Accessibility"));
        add_toggle ("High contrast", "HighContrast");
        add_toggle ("Reduce motion", "ReduceMotion");
        controls.append (Crimson.kicker ("Sound"));
        add_toggle ("System sounds", "Sounds");
    }

    private void add_toggle (string name, string key) {
        var value = values.lookup (key);
        if (value != "true" && value != "false") return;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        row.add_css_class ("panel");
        var label = new Gtk.Label (name);
        label.xalign = 0; label.hexpand = true; label.wrap = true;
        row.append (label);
        var toggle = new Gtk.Switch ();
        toggle.valign = Gtk.Align.CENTER;
        toggle.active = value == "true";
        toggle.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        toggle.notify["active"].connect (() => change.begin (key, toggle.active ? "true" : "false"));
        row.append (toggle);
        controls.append (row);
    }
}
