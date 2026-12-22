// SPDX-License-Identifier: GPL-3.0-or-later
// The parts every Settings page is made of: a row with a setting's name, a line about it and its control, and a line
// of keys. data/settings.css puts the hairlines between rows.

/// A setting's row. The name takes what width there is; the line under it says what the setting does, when the name
/// doesn't already.
private Gtk.Box settings_labelled_row (string title, Gtk.Widget control, string detail = "") {
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
    row.add_css_class ("settings-row");
    var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    words.hexpand = true;
    words.valign = Gtk.Align.CENTER;
    var name = new Gtk.Label (title);
    name.xalign = 0;
    name.wrap = true;
    words.append (name);
    if (detail != "") {
        var line = Crimson.muted (detail);
        line.add_css_class ("caption");
        words.append (line);
        control.update_property (Gtk.AccessibleProperty.DESCRIPTION, detail, -1);
    }
    row.append (words);
    control.valign = Gtk.Align.CENTER;
    row.append (control);
    return row;
}

/// A key at the end of a panel, beside the ones already there.
private void settings_key (Gtk.Box panel, Gtk.Widget key) {
    var line = panel.get_last_child () as Gtk.Box;
    if (line == null || !line.has_css_class ("settings-keys")) {
        line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        line.add_css_class ("settings-keys");
        panel.append (line);
    }
    line.append (key);
}

private delegate void SettingsPicked (string id);

/// Two or three choices as keys in a sunk tray, the chosen one pressed in.
private Gtk.Box settings_tray (string title, string[] names, string[] ids, string current, owned SettingsPicked picked) {
    var tray = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    tray.add_css_class ("deck-seg");
    tray.homogeneous = true;
    tray.update_property (Gtk.AccessibleProperty.LABEL, title, -1);
    Gtk.ToggleButton? first = null;
    for (int i = 0; i < names.length; i++) {
        string id = ids[i];
        var key = new Gtk.ToggleButton.with_label (names[i]);
        if (first == null) first = key;
        else key.set_group (first);
        key.active = id == current;
        key.toggled.connect (() => { if (key.active) picked (id); });
        tray.append (key);
    }
    return tray;
}
