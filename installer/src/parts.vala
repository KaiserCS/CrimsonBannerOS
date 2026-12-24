// SPDX-License-Identifier: GPL-3.0-or-later
// The parts every page of the installer is made of: its words, fields and menus, and the figures under glass.
namespace Installer {

namespace Parts {
    public const int WIDTH = 684;      // how wide a page's work is; a larger window keeps it in the middle

    public Gtk.Box page () {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        b.add_css_class ("page");
        b.width_request = WIDTH;
        b.halign = Gtk.Align.CENTER;
        return b;
    }

    public Gtk.Widget scrolled (Gtk.Widget content) {
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = content;
        return scroll;
    }

    public Gtk.Label text (string s, string css, int max_chars = 70) {
        var l = new Gtk.Label (s);
        l.add_css_class (css);
        l.xalign = 0;
        l.wrap = true;
        l.max_width_chars = max_chars;
        return l;
    }

    /// A page's title and the line under it.
    public Gtk.Box heading (string title, string? lead = null) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        b.append (text (title, "h1"));
        if (lead != null) b.append (text (lead, "lead", 90));
        return b;
    }

    public Gtk.Box labelled (string label, Gtk.Widget field, Gtk.Label? note = null) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var l = text (label, "field-label");
        l.mnemonic_widget = field;
        field.update_relation (Gtk.AccessibleRelation.LABELLED_BY, l, null, -1);
        b.append (l);
        b.append (field);
        if (note != null) b.append (note);
        return b;
    }

    public Gtk.Entry entry () {
        var e = new Gtk.Entry ();
        e.add_css_class ("field");
        e.hexpand = true;
        return e;
    }

    public Gtk.PasswordEntry password () {
        var e = new Gtk.PasswordEntry ();
        e.add_css_class ("field");
        e.show_peek_icon = true;
        e.hexpand = true;
        return e;
    }

    public Gtk.DropDown menu (GenericArray<Choice> list) {
        var names = new Gtk.StringList (null);
        foreach (var c in list) names.append (c.label);
        var d = new Gtk.DropDown (names, new Gtk.PropertyExpression (typeof (Gtk.StringObject), null, "string"));
        d.enable_search = true;
        d.search_match_mode = Gtk.StringFilterMatchMode.SUBSTRING;
        d.add_css_class ("field");
        d.hexpand = true;
        return d;
    }

    public Gtk.Grid two_columns () {
        var g = new Gtk.Grid ();
        g.column_spacing = 20;
        g.row_spacing = 14;
        g.column_homogeneous = true;
        return g;
    }

    /// A pressed-in or raised card with a radio or tick at its side, its title and a line under it.
    public Gtk.CheckButton choice (string title, string body, Gtk.CheckButton? group, out Gtk.Label title_label, out Gtk.Label body_label) {
        var c = new Gtk.CheckButton ();
        c.add_css_class ("choice");
        if (group != null) c.group = group;
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        b.margin_start = 6;
        b.valign = Gtk.Align.CENTER;
        title_label = text (title, "choice-title");
        body_label = text (body, "choice-text", 34);
        b.hexpand = title_label.hexpand = body_label.hexpand = true;
        b.append (title_label);
        b.append (body_label);
        c.child = b;
        return c;
    }

    public Gtk.Box warning (out Gtk.Label words) {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        b.add_css_class ("warning");
        b.accessible_role = Gtk.AccessibleRole.NOTE;
        var icon = new Gtk.Image.from_icon_name ("dialog-warning-symbolic");
        icon.valign = Gtk.Align.START;
        b.append (icon);
        words = text ("", "warning-text", 70);
        words.hexpand = true;
        b.append (words);
        return b;
    }

    /// One figure on the display: its label above, its digits below.
    public Gtk.Box figure (string label, out Gtk.Label digits) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        var l = new Gtk.Label (label.up ());
        l.add_css_class ("lcd-label");
        l.xalign = 0;
        digits = new Gtk.Label ("");
        digits.add_css_class ("lcd-digits");
        digits.xalign = 0;
        b.append (l);
        b.append (digits);
        return b;
    }

    public bool high_contrast (Gtk.Widget w) {
        return w.root != null && ((Gtk.Widget) w.root).has_css_class ("high-contrast");
    }

    public void rounded (Cairo.Context cr, double x, double y, double w, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }

    public void rgb (Cairo.Context cr, uint32 c, double a = 1) {
        cr.set_source_rgba ((c >> 16 & 255) / 255.0, (c >> 8 & 255) / 255.0, (c & 255) / 255.0, a);
    }

    public void stop (Cairo.Pattern p, double at, uint32 c, double a = 1) {
        p.add_color_stop_rgba (at, (c >> 16 & 255) / 255.0, (c >> 8 & 255) / 255.0, (c & 255) / 255.0, a);
    }
}

/// The mark beside a step: a ring to come, a dot now, a tick when done.
public class StepMark : Gtk.DrawingArea {
    public enum State { TO_COME, NOW, DONE }
    private State state = State.TO_COME;

    public StepMark () {
        set_size_request (14, 14);
        valign = Gtk.Align.CENTER;
        set_draw_func ((a, cr, w, h) => draw (cr));
    }

    public void show_state (State s) { state = s; queue_draw (); }

    private void draw (Cairo.Context cr) {
        Parts.rgb (cr, 0xFFFFFF);
        if (state == State.DONE) {
            cr.set_line_width (2);
            cr.set_line_cap (Cairo.LineCap.ROUND);
            cr.set_line_join (Cairo.LineJoin.ROUND);
            cr.move_to (2.6, 7.4);
            cr.line_to (5.2, 10);
            cr.line_to (11.4, 3.9);
            cr.stroke ();
        } else if (state == State.NOW) {
            cr.arc (7, 7, 4, 0, 2 * Math.PI);
            cr.fill ();
        } else {
            Parts.rgb (cr, 0x8A8D94);
            cr.set_line_width (1);
            cr.arc (7, 7, 3, 0, 2 * Math.PI);
            cr.stroke ();
        }
    }
}

}
