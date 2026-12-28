// SPDX-License-Identifier: GPL-3.0-or-later
// One scrollable review for the suite. Details are plain text, including all words from the incoming file.
namespace Exchange {

internal async bool review (Gtk.Window parent, string title, string summary, string detail, string? action = null) {
    bool accepted = false, closing = false;
    SourceFunc done = review.callback;
    var w = new Gtk.Window ();
    w.transient_for = parent;
    w.modal = true;
    w.destroy_with_parent = true;
    w.title = title;
    w.set_default_size (650, 530);
    w.add_css_class ("crimson-ask");
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    box.margin_start = 22; box.margin_end = 22; box.margin_top = 18; box.margin_bottom = 18;
    var heading = new Gtk.Label (title);
    heading.add_css_class ("ask-heading");
    heading.xalign = 0;
    heading.wrap = true;
    box.append (heading);
    var info = Crimson.muted (summary);
    info.xalign = 0;
    info.wrap = true;
    info.wrap_mode = Pango.WrapMode.WORD_CHAR;
    info.max_width_chars = 52;
    box.append (info);
    var body = new Gtk.TextView ();
    body.editable = false;
    body.accepts_tab = false;
    body.wrap_mode = Gtk.WrapMode.WORD_CHAR;
    body.top_margin = 12; body.bottom_margin = 12; body.left_margin = 14; body.right_margin = 14;
    body.pixels_below_lines = 3;
    body.buffer.text = detail;
    body.update_property (Gtk.AccessibleProperty.LABEL, title + " details", -1);
    var scroll = new Gtk.ScrolledWindow ();
    scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
    scroll.overlay_scrolling = false;
    scroll.has_frame = true;
    scroll.vexpand = true;
    scroll.child = body;
    box.append (scroll);
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    row.halign = Gtk.Align.END;
    var cancel = Crimson.pill (action == null ? "Close" : "Cancel");
    cancel.clicked.connect (() => w.close ());
    row.append (cancel);
    if (action != null) {
        var apply = Crimson.pill (action, true);
        apply.clicked.connect (() => { accepted = true; w.close (); });
        row.append (apply);
    }
    box.append (row);
    var keys = new Gtk.EventControllerKey ();
    keys.key_pressed.connect ((k, c, m) => {
        if (k != Gdk.Key.Escape) return false;
        accepted = false;
        w.close ();
        return true;
    });
    box.add_controller (keys);
    w.close_request.connect (() => {
        if (!closing) Idle.add (() => { done (); return Source.REMOVE; });
        closing = true;
        return false;
    });
    w.child = Crimson.glass_page (w, box, null, row);
    w.present ();
    cancel.grab_focus ();
    yield;
    return accepted;
}

internal async bool review_import (Gtk.Window parent, ImportReview preview, string? destination, string action = "Apply changes") throws Error {
    if (destination != null && preview.applicable) preview.watch (destination);
    return yield review (parent, "Review import", preview.summary (), preview.body (), preview.applicable ? action : null);
}

internal async void show_history (Gtk.Window parent, ImportHistory history) {
    var records = history.describe ();
    if (records == "") records = "There are no saved imports yet.";
    yield review (parent, "Import history", "Most recent first. Earlier files may have no import history.", records);
}

}
