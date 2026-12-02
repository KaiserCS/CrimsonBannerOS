// SPDX-License-Identifier: GPL-3.0-or-later
// What Calculator, Clock, Notes and Voice Memos share: starting as a GTK application on Crimson Banner's theme,
// their header with the app's picture, and CI's screenshots.
//   PROGRAM [--sample] [--screenshot FILE] [--light]
//   --sample           an example state (screenshots; nothing saved where it would be kept)
//   --screenshot FILE  draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   --light            light, whatever the desktop says
namespace Utility {

public delegate Gtk.Window Build (Gtk.Application app, bool sample);

/// Runs one of the utilities: once per person (a second start brings the window forward), unless it's a sample.
public int run (string app_id, string[] args, owned Build build) {
    bool light = false, sample = false;
    string? shot = null;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--light") light = true;
        else if (args[i] == "--sample") sample = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
    }
    var app = new Gtk.Application (app_id, sample || shot != null ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.DEFAULT_FLAGS);
    app.activate.connect (() => {
        var existing = app.get_active_window ();
        if (existing != null) { existing.present (); return; }
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        add_css ();
        var win = build (app, sample);
        win.present ();
        if (shot != null) Timeout.add (2000, () => { Crimson.save_screenshot (win, shot); app.quit (); return GLib.Source.REMOVE; });
    });
    return app.run (new string[] { args[0] });
}

/// The app's picture, built in (the shell's own app pictures).
public Gdk.Paintable? picture (string id) {
    try { return Gdk.Texture.from_resource ("/org/redstaros/utilities/%s.png".printf (id)); }
    catch (Error e) { return null; }
}

/// The header at the top: picture, name, and the app's own actions on the right.
public Gtk.Box header (string id, string name, out Gtk.Box actions) {
    var h = Crimson.app_header (picture (id), name, null, out actions);
    h.margin_bottom = 14;
    return h;
}

/// The window's content, with the deck's margins.
public Gtk.Box body () {
    var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    b.margin_start = 18; b.margin_end = 18; b.margin_top = 16; b.margin_bottom = 18;
    return b;
}

private bool css_added;

private void add_css () {
    if (css_added) return;
    css_added = true;
    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
        .calc-key { min-height: 52px; border-radius: 10px; font-size: 18px; padding: 0; }
        .calc-key.fn { background-color: @hover; font-size: 15px; }
        .calc-key.op { color: @accent_text; font-size: 21px; }
        .big-time { font-size: 56px; font-weight: 300; font-feature-settings: "tnum"; }
        .notes-editor, .notes-editor text { font-size: 15px; }
        .notes-editor { border-radius: 10px; padding: 14px; }
        .undo-bar { padding: 6px 12px; border-radius: 10px; background-color: @card; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}

/// A notification, through the desktop's notification server (the shell's own, in a Crimson Banner session).
public void tell (Gtk.Application app, string title, string body) {
    var n = new Notification (title);
    n.set_body (body);
    app.send_notification (null, n);
}

}
