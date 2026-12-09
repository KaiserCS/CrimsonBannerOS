// SPDX-License-Identifier: GPL-3.0-or-later
// Writer's chrome, shared by Slides and Sheets so the three office apps read as one set: a header with the
// document's name and state, one quiet row of tools, contextual strips under it, a side list with a kicker, and a
// status line with zoom as − % +.
namespace Utility.Office {
    bool office_css_added = false;

    public void install_css () {
        if (office_css_added) return;
        office_css_added = true;
        var p = new Gtk.CssProvider ();
        p.load_from_string ("""
            .office-tools { background-color: alpha(@fg, 0.03); border-top: 1px solid @rule; border-bottom: 1px solid @rule; padding: 5px 10px; }
            .office-strip { background-color: alpha(@fg, 0.02); border-bottom: 1px solid @rule; padding: 4px 14px; }
            .office-tools button.tool, .office-strip button.tool, .office-tools menubutton.tool > button, .office-strip menubutton.tool > button { min-width: 30px; min-height: 30px; padding: 0 4px; border-radius: 7px; }
            .office-tools togglebutton.tool, .office-strip togglebutton.tool { min-width: 30px; min-height: 30px; padding: 0; border-radius: 7px; border: 1px solid transparent; background: none; }
            .office-tools togglebutton.tool:checked, .office-strip togglebutton.tool:checked, .office-tools button.toggle.tool:checked, .office-strip button.toggle.tool:checked { border-color: @accent; background: none; box-shadow: none; }
            .office-tools menubutton.tool arrow, .office-strip menubutton.tool arrow { -gtk-icon-size: 0; min-width: 0; margin: 0; }
            .office-tools dropdown > button, .office-strip dropdown > button, .office-strip entry, .office-strip spinbutton { min-height: 30px; border-radius: 7px; }
            .office-strip spinbutton button { min-height: 26px; min-width: 20px; padding: 0; }
            .office-sep { min-width: 1px; min-height: 20px; background-color: @rule; margin: 0 6px; }
            .office-side { border-right: 1px solid @rule; }
            .office-side list, .office-side viewport, .office-side scrolledwindow { background: none; }
            .office-side row { border-radius: 6px; padding: 6px 8px; margin: 0 6px; }
            .office-side row:selected { background-color: alpha(@fg, 0.08); box-shadow: inset 3px 0 @accent; color: @fg; }
            .office-status { border-top: 1px solid @rule; padding: 4px 14px; }
            .office-status button { min-height: 26px; min-width: 26px; padding: 0; }
            .office-swatch { min-width: 22px; min-height: 22px; padding: 0; border-radius: 5px; border: 1px solid alpha(@fg, 0.25); }
            .office-colour-line { min-width: 16px; min-height: 3px; border-radius: 1px; }
            .office-tabs { border-bottom: 1px solid @rule; padding: 4px 10px 0; }
            .office-tab { border-bottom: 2px solid transparent; padding: 0 2px 0 6px; }
            .office-tab.active { border-bottom-color: @accent; }
            .office-tab.active label { color: @fg; }
            .office-tab button.tab-select { background: none; border: none; padding: 2px 4px; min-height: 26px; }
            .office-tab button.tab-close { min-height: 22px; min-width: 22px; padding: 0; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), p, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
    }

    /// Writer's header: the name in heading type, its state under it, the pills, then ⋯ with everything else.
    public Gtk.Box header (Gtk.Label name, Gtk.Label state, Gtk.Widget[] pills, GLib.MenuModel menu, string tip) {
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        head.margin_start = 16; head.margin_end = 12; head.margin_top = 10; head.margin_bottom = 8;
        var names = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        names.hexpand = true;
        names.valign = Gtk.Align.CENTER;
        name.xalign = 0;
        name.add_css_class ("heading");
        name.ellipsize = Pango.EllipsizeMode.END;
        names.append (name);
        state.xalign = 0;
        state.add_css_class ("caption");
        state.add_css_class ("dim-label");
        state.ellipsize = Pango.EllipsizeMode.MIDDLE;
        names.append (state);
        head.append (names);
        foreach (var p in pills) { p.valign = Gtk.Align.CENTER; head.append (p); }
        var more = new Gtk.MenuButton ();
        more.icon_name = "view-more-symbolic";
        more.add_css_class ("flat");
        more.valign = Gtk.Align.CENTER;
        more.tooltip_text = tip;
        more.update_property (Gtk.AccessibleProperty.LABEL, "More", -1);
        more.menu_model = menu;
        head.append (more);
        return head;
    }

    public Gtk.Box tools_row () {
        var t = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        t.add_css_class ("office-tools");
        return t;
    }

    /// A contextual strip, opened by a kicker that names what it acts on (TABLE, PICTURE, SHAPE, FILTER).
    public Gtk.Box strip (string kicker_text) {
        var s = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        s.add_css_class ("office-strip");
        var k = kicker (kicker_text);
        k.margin_end = 8;
        k.valign = Gtk.Align.CENTER;
        s.append (k);
        return s;
    }

    public Gtk.Label kicker (string text) {
        var l = new Gtk.Label (text);
        l.xalign = 0;
        l.add_css_class ("caption-heading");
        l.add_css_class ("dim-label");
        return l;
    }

    public Gtk.Label dim (string text) {
        var l = new Gtk.Label (text);
        l.xalign = 0;
        l.add_css_class ("caption");
        l.add_css_class ("dim-label");
        return l;
    }

    public Gtk.Widget sep () {
        var s = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        s.add_css_class ("office-sep");
        s.valign = Gtk.Align.CENTER;
        return s;
    }

    public Gtk.Widget gap () {
        var g = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        g.hexpand = true;
        return g;
    }

    /// A toggle with Writer's look: a label (bold B, italic I, underlined U) or an icon, outlined in the accent when on.
    public void toggle_face (Gtk.ToggleButton b, string? markup, string? icon, string tip) {
        b.remove_css_class ("flat");
        b.add_css_class ("tool");
        if (markup != null) {
            var l = new Gtk.Label (null);
            l.set_markup (markup);
            b.child = l;
        } else if (icon != null) {
            b.child = new Gtk.Image.from_icon_name (icon);
        }
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
    }

    /// The status line's zoom: − 100% +, as flat buttons around the figure.
    public void zoom_controls (Gtk.Box status, Gtk.Label figure, owned Utility.OfficeStep step) {
        var zo = new Gtk.Button.from_icon_name ("zoom-out-symbolic");
        zo.add_css_class ("flat");
        zo.tooltip_text = "Zoom out (Ctrl+−)";
        zo.clicked.connect (() => step (-1));
        status.append (zo);
        figure.add_css_class ("caption");
        figure.width_chars = 5;
        status.append (figure);
        var zi = new Gtk.Button.from_icon_name ("zoom-in-symbolic");
        zi.add_css_class ("flat");
        zi.tooltip_text = "Zoom in (Ctrl++)";
        zi.clicked.connect (() => step (1));
        status.append (zi);
    }

    public Gtk.Box status_row () {
        var st = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        st.add_css_class ("office-status");
        return st;
    }
}

namespace Utility {
    public delegate void OfficeStep (int direction);
}
