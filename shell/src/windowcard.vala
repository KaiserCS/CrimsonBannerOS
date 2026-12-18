// SPDX-License-Identifier: GPL-3.0-or-later
// One window as Task View, Alt+Tab and Snap Assist show it (DESIGN.md, "The desktop": the multiviewer): a monitor in
// a raised bezel, the window's picture (WindowPicture) sunk behind glass, and under it a label strip with a tally lamp,
// the program's icon and the window's title. The lamp is lit for the window that was in front. In the small size
// (Alt+Tab's row) there is no strip: the icon sits on the picture's corner and the title is the switcher's readout.
//
// The card is a button (its accessible name the title it shows); the close key is beside it in an overlay, not inside
// it, so Tab reaches it and a screen reader finds two buttons rather than one inside another.
namespace Shell {

public class WindowCard : Gtk.Box {     // a box round an overlay: Gtk.Overlay can't be subclassed
    public enum Size { WALL, SOURCE }

    public Session.Win win { get; private set; }
    /// The card itself: what takes focus, clicks, the right click and drags.
    public Gtk.Button body { get; private set; }
    public Gtk.Button? close_key { get; private set; default = null; }
    private Gtk.Widget lamp;

    /// width: the whole card's, bezel included (the picture is 16:10 inside it).
    public WindowCard (Desk desk, Session.Win w, Size size, int width, bool front, bool closable) {
        this.win = w;
        var over = new Gtk.Overlay ();
        append (over);
        add_css_class ("wcard");
        add_css_class (size == Size.WALL ? "wall" : "source");
        if (w.minimized) add_css_class ("minimized");
        string shown = w.title != "" ? w.title : w.app_id;

        int pad = size == Size.WALL ? 7 : 6;
        int pw = int.max (40, width - 2 * pad);
        int ph = pw * 10 / 16;
        var picture = new WindowPicture (desk, w, pw, ph, desk.window_icon (w, size == Size.WALL ? 56 : 40));
        picture.add_css_class ("wcard-screen");

        lamp = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        lamp.add_css_class ("tally");
        lamp.valign = Gtk.Align.CENTER;
        lamp.set_size_request (9, 9);
        set_front (front);

        var inside = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        if (size == Size.WALL) {
            inside.append (picture);
            var strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 9);
            strip.add_css_class ("wcard-strip");
            strip.append (lamp);
            var icon = desk.window_icon (w, 20);
            icon.valign = Gtk.Align.CENTER;
            strip.append (icon);
            var t = new Gtk.Label (shown);
            t.add_css_class ("wcard-title");
            t.xalign = 0;
            t.hexpand = true;
            t.ellipsize = Pango.EllipsizeMode.END;
            t.max_width_chars = 10;            // the card's width decides, not the title's length
            strip.append (t);
            if (w.minimized) {
                var m = new Gtk.Label ("minimised");
                m.add_css_class ("wcard-note");
                strip.append (m);
            }
            if (closable) {
                var room = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);   // where the close key stands
                room.set_size_request (26, 26);
                strip.append (room);
            }
            inside.append (strip);
        } else {
            var stage = new Gtk.Overlay ();
            stage.child = picture;
            var badge = desk.window_icon (w, 28);
            badge.add_css_class ("wcard-badge");
            badge.halign = Gtk.Align.START;
            badge.valign = Gtk.Align.END;
            badge.margin_start = badge.margin_bottom = 6;
            stage.add_overlay (badge);
            lamp.halign = Gtk.Align.END;
            lamp.valign = Gtk.Align.END;
            lamp.margin_end = lamp.margin_bottom = 8;
            stage.add_overlay (lamp);
            inside.append (stage);
        }

        body = new Gtk.Button ();
        body.add_css_class ("wcard-body");
        body.child = inside;
        body.update_property (Gtk.AccessibleProperty.LABEL, shown, -1);
        if (w.minimized || front)
            body.update_property (Gtk.AccessibleProperty.DESCRIPTION, w.minimized ? "Minimised" : "In front", -1);
        over.child = body;

        if (closable) {
            var x = new Gtk.Button.from_icon_name ("window-close-symbolic");
            x.add_css_class ("wcard-close");
            x.halign = Gtk.Align.END;
            x.valign = Gtk.Align.END;
            x.margin_end = pad + 6;
            x.margin_bottom = 6;
            x.tooltip_text = "Close window";
            x.update_property (Gtk.AccessibleProperty.LABEL, "Close %s".printf (shown), -1);
            var id = w.id;
            x.clicked.connect (() => desk.comp.close_window (id));
            over.add_overlay (x);
            close_key = x;
        }
    }

    /// The lamp lit: this was the window in front.
    public void set_front (bool on) {
        if (on) lamp.add_css_class ("on");
        else lamp.remove_css_class ("on");
    }

    /// Chosen in Alt+Tab: pressed in, and selected for a screen reader.
    public void set_chosen (bool on) {
        if (on) add_css_class ("chosen");
        else remove_css_class ("chosen");
        body.update_state (Gtk.AccessibleState.SELECTED, on, -1);
    }
}

}
