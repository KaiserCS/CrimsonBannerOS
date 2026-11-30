// SPDX-License-Identifier: GPL-3.0-or-later
// Planner's building blocks, on Crimson Banner's GTK theme (crimson-gtk): tables with small-capital headings, cells,
// fields that keep what's typed when they lose focus, numbered steps and plain sentences.
namespace Planner.Ui {

public delegate void SetText (string v);
public delegate void SetNumber (double? v);
public delegate void Then ();

/// A table: a grid with a header row of small capitals (a trailing comma: an unlabelled last column).
public Gtk.Grid table (string headers) {
    var g = new Gtk.Grid ();
    g.column_spacing = 14;
    g.row_spacing = 6;
    var names = headers.split (",");
    for (int c = 0; c < names.length; c++) {
        if (names[c].length == 0) continue;
        var h = Crimson.kicker (names[c].up ());
        h.wrap = true;
        h.max_width_chars = 18;
        h.valign = Gtk.Align.END;
        g.attach (h, c, 0);
    }
    return g;
}

public void cells (Gtk.Grid g, int row, Gtk.Widget[] cells) {
    for (int c = 0; c < cells.length; c++) g.attach (cells[c], c, row);
}

public Gtk.Label cell (string text, bool right = false, bool bold = false) {
    var l = new Gtk.Label (text);
    l.xalign = right ? 1 : 0;
    l.halign = right ? Gtk.Align.END : Gtk.Align.START;
    l.valign = Gtk.Align.CENTER;
    l.justify = right ? Gtk.Justification.RIGHT : Gtk.Justification.LEFT;
    if (bold) l.add_css_class ("h2");
    return l;
}

public Gtk.Label mono (string text) {
    var l = cell (text);
    l.add_css_class ("monospace");
    l.add_css_class ("muted");
    return l;
}

/// A wide table in a panel of its own, scrolling sideways when the window is narrower than it.
public Gtk.Widget wide (Gtk.Widget table) {
    var s = new Gtk.ScrolledWindow ();
    s.vscrollbar_policy = Gtk.PolicyType.NEVER;
    s.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
    s.propagate_natural_height = true;
    s.child = table;
    return s;
}

public Gtk.Box labelled (string label, Gtk.Widget w) {
    var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    b.append (Crimson.kicker (label.up ()));
    b.append (w);
    b.valign = Gtk.Align.END;
    return b;
}

public Gtk.Box row (int spacing = 8) {
    return new Gtk.Box (Gtk.Orientation.HORIZONTAL, spacing);
}

/// A row that wraps onto the next line when it runs out of room.
public Gtk.FlowBox flow () {
    var f = new Gtk.FlowBox ();
    f.selection_mode = Gtk.SelectionMode.NONE;
    f.homogeneous = false;
    f.column_spacing = 8;
    f.row_spacing = 8;
    f.max_children_per_line = 12;
    f.halign = Gtk.Align.START;
    return f;
}

public Gtk.Label plain (string text, bool strong = false) {
    var l = new Gtk.Label (text);
    l.wrap = true;
    l.xalign = 0;
    l.halign = Gtk.Align.START;
    l.max_width_chars = 100;
    if (strong) l.add_css_class ("h2");
    return l;
}

/// A step: its number on the accent, its title, and what stands now.
public Gtk.Box step (string n, string title, string now) {
    var s = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    var head = row (12);
    var num = new Gtk.Label (n);
    num.add_css_class ("badge");
    num.add_css_class ("accent");
    num.valign = Gtk.Align.CENTER;
    head.append (num);
    var t = new Gtk.Label (title);
    t.add_css_class ("title-3");
    t.add_css_class ("h2");
    t.wrap = true;
    t.xalign = 0;
    head.append (t);
    s.append (head);
    s.append (plain (now));
    return s;
}

public Gtk.Box in_panel (Gtk.Widget w) {
    var p = Crimson.panel ();
    p.append (w);
    return p;
}

/// A number as typed into a field: up to six decimals, no trailing zeros.
public string raw (double? v) {
    return v == null ? "" : Engine.fixed ((double) v, 6);
}

/// A text field that keeps its value when it loses focus (or on Enter); empty puts the old value back.
public Gtk.Entry text (string value, owned SetText set, int width) {
    var e = new Gtk.Entry ();
    e.text = value;
    e.width_request = width;
    string current = value;
    Then commit = () => {
        var t = e.text.strip ();
        if (t.length == 0 || t == current) { e.text = current; return; }
        current = t;
        set (t);
    };
    e.activate.connect (() => commit ());
    var focus = new Gtk.EventControllerFocus ();
    focus.leave.connect (() => commit ());
    e.add_controller (focus);
    return e;
}

/// A number field (0 or more); empty only where allowed (then null: not known). Anything else puts it back.
public Gtk.Entry number (double? value, owned SetNumber set, int width = 90, bool allow_empty = false) {
    var e = new Gtk.Entry ();
    e.text = raw (value);
    e.width_request = width;
    e.xalign = 1;
    e.input_purpose = Gtk.InputPurpose.NUMBER;
    double? current = value;
    Then commit = () => {
        var t = e.text.strip ();
        double? v = null;
        double d = 0;
        if (t.length == 0 && allow_empty) v = null;
        else if (double.try_parse (t, out d) && d >= 0 && d.is_infinity () == 0 && !d.is_nan ()) v = d;
        else { e.text = raw (current); return; }
        if ((v == null && current == null) || (v != null && current != null && (double) v == (double) current)) return;
        current = v;
        set (v);
    };
    e.activate.connect (() => commit ());
    var focus = new Gtk.EventControllerFocus ();
    focus.leave.connect (() => commit ());
    e.add_controller (focus);
    return e;
}

public Gtk.Button flat (string text) {
    var b = new Gtk.Button.with_label (text);
    b.add_css_class ("flat");
    b.valign = Gtk.Align.CENTER;
    return b;
}

}
