// SPDX-License-Identifier: GPL-3.0-or-later
// The keys and rows Folio's window and its questions are built from.
namespace Folio.Parts {

public delegate void Act ();
public delegate void Picture (Cairo.Context cr);

/// A key with a small picture of the theme's.
public Gtk.Button small (string icon, string tip, owned Act act) {
    var b = new Gtk.Button.from_icon_name (icon);
    b.add_css_class ("flat");
    b.valign = Gtk.Align.CENTER;
    b.tooltip_text = tip;
    b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
    b.focus_on_click = false;           // the keys stay with the page
    b.clicked.connect (() => act ());
    return b;
}

public Gtk.Button key (string words, string tip, owned Act act, bool accent = false) {
    var b = Crimson.pill (words, accent);
    b.valign = Gtk.Align.CENTER;
    if (tip != "") b.tooltip_text = tip;
    b.focus_on_click = false;           // the keys stay with the page
    b.clicked.connect (() => act ());
    return b;
}

/// One of a group of keys with a picture 24 across.
public Gtk.ToggleButton tool_key (string name, Gtk.ToggleButton? group, owned Picture picture) {
    var b = new Gtk.ToggleButton ();
    var d = new Gtk.DrawingArea ();
    d.content_width = d.content_height = 24;
    d.set_draw_func ((a, cr, w, h) => {
        cr.translate ((w - 24) / 2, (h - 24) / 2);
        var c = d.get_color ();
        cr.set_source_rgba (c.red, c.green, c.blue, c.alpha);
        cr.set_line_width (2);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        picture (cr);
    });
    b.child = d;
    b.valign = Gtk.Align.CENTER;
    b.add_css_class ("deck-key");
    b.tooltip_text = name;
    b.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
    b.focus_on_click = false;
    if (group != null) b.group = group;
    return b;
}

public Gtk.Button menu_row (Gtk.Popover pop, string name, owned Act act) {
    var k = Crimson.nav (name);
    k.clicked.connect (() => { pop.popdown (); act (); });
    return k;
}

public Gtk.Label plain (string text, bool strong = false) {
    var l = new Gtk.Label (text);
    l.wrap = true;
    l.wrap_mode = Pango.WrapMode.WORD_CHAR;
    l.xalign = 0;
    if (strong) l.add_css_class ("h2");
    return l;
}

/// A field with its name over it.
public Gtk.Box named (string name, Gtk.Widget field) {
    var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    b.append (Crimson.muted (name));
    field.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
    b.append (field);
    return b;
}

public Gtk.Box row (Gtk.Widget[] parts, int spacing = 6) {
    var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, spacing);
    foreach (var p in parts) b.append (p);
    return b;
}

public Gtk.Widget gap () {
    var g = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    g.hexpand = true;
    return g;
}

public Gtk.Widget rule () {
    var s = new Gtk.Separator (Gtk.Orientation.VERTICAL);
    s.margin_start = s.margin_end = 6;
    s.margin_top = s.margin_bottom = 4;
    return s;
}

/// The words in a text view.
public string words_in (Gtk.TextView v) { return v.buffer.text; }

/// What a tool does, drawn.
public void tool_picture (Cairo.Context cr, Tool t) {
    switch (t) {
    case Tool.CHOOSE:
        cr.move_to (7, 4); cr.line_to (7, 18); cr.line_to (10.5, 14.5); cr.line_to (13, 20); cr.line_to (15.5, 19); cr.line_to (13, 13.5); cr.line_to (18, 13.5); cr.close_path ();
        cr.fill ();
        return;
    case Tool.HAND:
        cr.move_to (12, 3); cr.line_to (12, 21); cr.move_to (3, 12); cr.line_to (21, 12);
        cr.move_to (9.5, 5.5); cr.line_to (12, 3); cr.line_to (14.5, 5.5); cr.move_to (9.5, 18.5); cr.line_to (12, 21); cr.line_to (14.5, 18.5);
        cr.move_to (5.5, 9.5); cr.line_to (3, 12); cr.line_to (5.5, 14.5); cr.move_to (18.5, 9.5); cr.line_to (21, 12); cr.line_to (18.5, 14.5);
        break;
    case Tool.HIGHLIGHT:                // a broad felt pen and what it leaves
        cr.move_to (9, 14); cr.line_to (17, 4.5); cr.line_to (20.5, 7.5); cr.line_to (12.5, 17); cr.line_to (8, 17.5); cr.close_path ();
        cr.stroke ();
        cr.set_line_width (3.5);
        cr.move_to (4, 21); cr.line_to (20, 21);
        break;
    case Tool.UNDERLINE:
        cr.move_to (7, 4); cr.line_to (7, 11); cr.arc_negative (12, 11, 5, Math.PI, 0); cr.line_to (17, 4);
        cr.move_to (5, 20.5); cr.line_to (19, 20.5);
        break;
    case Tool.STRIKE:
        cr.move_to (7, 19); cr.line_to (12, 5); cr.line_to (17, 19);
        cr.move_to (4, 12.5); cr.line_to (20, 12.5);
        break;
    case Tool.NOTE:                     // a leaf with a turned corner
        cr.move_to (4, 4); cr.line_to (20, 4); cr.line_to (20, 14); cr.line_to (14, 20); cr.line_to (4, 20); cr.close_path ();
        cr.move_to (20, 14); cr.line_to (14, 14); cr.line_to (14, 20);
        cr.move_to (8, 9); cr.line_to (16, 9);
        break;
    case Tool.TEXT: cr.move_to (5, 5); cr.line_to (19, 5); cr.move_to (12, 5); cr.line_to (12, 20); break;
    case Tool.PEN: cr.move_to (4, 20); cr.line_to (5.5, 15); cr.line_to (16, 4.5); cr.line_to (19.5, 8); cr.line_to (9, 18.5); cr.close_path (); break;
    case Tool.LINE: cr.move_to (5, 19); cr.line_to (19, 5); break;
    case Tool.ARROW: cr.move_to (5, 19); cr.line_to (19, 5); cr.move_to (11, 5); cr.line_to (19, 5); cr.line_to (19, 13); break;
    case Tool.BOX: cr.rectangle (4, 6, 16, 12); break;
    case Tool.OVAL: cr.save (); cr.translate (12, 12); cr.scale (9, 6.5); cr.arc (0, 0, 1, 0, 2 * Math.PI); cr.restore (); break;
    case Tool.STAMP:                    // a handstamp
        cr.arc (12, 6, 3, 0.75 * Math.PI, 2.25 * Math.PI); cr.line_to (14.5, 13); cr.line_to (19, 13); cr.line_to (19, 17); cr.line_to (5, 17); cr.line_to (5, 13); cr.line_to (9.5, 13); cr.close_path ();
        cr.move_to (5, 21); cr.line_to (19, 21);
        break;
    case Tool.RUBBER:
        cr.move_to (4, 14); cr.line_to (13, 5); cr.line_to (20, 12); cr.line_to (13, 19); cr.line_to (9, 19); cr.close_path ();
        cr.move_to (8.5, 9.5); cr.line_to (15.5, 16.5);
        break;
    case Tool.TICK: cr.set_line_width (2.6); cr.move_to (4.5, 13); cr.line_to (9.5, 18); cr.line_to (19.5, 6); break;
    case Tool.CROSS: cr.set_line_width (2.6); cr.move_to (6, 6); cr.line_to (18, 18); cr.move_to (18, 6); cr.line_to (6, 18); break;
    case Tool.SIGNATURE:
        cr.move_to (3, 15); cr.curve_to (8, 2, 12, 4, 8, 13); cr.curve_to (6, 18, 11, 12, 13, 11); cr.curve_to (14, 14, 14, 15, 20, 11);
        cr.move_to (4, 20.5); cr.line_to (20, 20.5);
        break;
    case Tool.REDACT:
        cr.move_to (4, 5); cr.line_to (20, 5); cr.move_to (4, 19.5); cr.line_to (14, 19.5);
        cr.stroke ();
        cr.rectangle (3, 9, 18, 6.5);
        cr.fill ();
        return;
    }
    cr.stroke ();
}

}
