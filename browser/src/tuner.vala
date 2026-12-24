// SPDX-License-Identifier: GPL-3.0-or-later
// The address, on a tuner's dark glass: a scale under it, and a needle that crosses it while a page loads. Turned back (dial.vala), the
// scale is the day, and the address makes way for the time.
namespace Online {

/// What's behind the words. Its colours come from online.css: `color` is the needle's, and the scale's is its child's.
private class TunerFace : Gtk.Widget {
    private const int EDGE = 14;                // the scale starts and ends this far in
    private double at = 0;                      // where the needle is, and where it's going: 0–1
    private double to = 0;
    private bool tall;
    private uint tick;
    private int64 last;

    static construct { set_css_name ("tunerface"); }
    construct { can_target = false; }

    /// The needle stands over the whole glass while it loads, and rests down on the scale.
    public void point (double where, bool loading) {
        tall = loading;
        to = where.clamp (0, 1);
        if (!Gtk.Settings.get_default ().gtk_enable_animations || !get_mapped ()) at = to;
        else if (tick == 0 && at != to) {
            last = 0;
            tick = add_tick_callback ((w, clock) => {
                var now = clock.get_frame_time ();
                double dt = last == 0 ? 0.016 : (now - last) / 1000000.0;
                last = now;
                at += (to - at) * (1 - Math.exp (-dt / 0.11));
                if ((to - at).abs () < 0.002) { at = to; tick = 0; }
                queue_draw ();
                return tick != 0;
            });
        }
        queue_draw ();
    }

    protected override void snapshot (Gtk.Snapshot s) {
        int w = get_width (), h = get_height ();
        if (w <= 2 * EDGE) return;
        var needle = get_color ();
        var mark = Gdk.RGBA () { red = 1, green = 1, blue = 1, alpha = 0.26f };
        var longer = mark;
        longer.alpha = 0.55f;
        for (int i = 0, x = EDGE; x <= w - EDGE; i++, x += 10) {
            int tick_height = i % 5 == 0 ? 9 : 5;
            s.append_color (i % 5 == 0 ? longer : mark, rect (x, h - 5 - tick_height, 1, tick_height));
        }
        float x = (float) (EDGE + at * (w - 2 * EDGE) - 1);
        float top = tall ? 4 : h - 16;
        var glow = needle;
        glow.alpha *= 0.30f;
        s.append_color (glow, rect (x - 2, top, 6, h - 4 - top));
        s.append_color (needle, rect (x, top, 2, h - 4 - top));
    }

    private static Graphene.Rect rect (float x, float y, float w, float h) {
        var r = Graphene.Rect ();
        r.init (x, y, w, h);
        return r;
    }
}

public class Tuner : Gtk.Box {
    public Gtk.Entry address = new Gtk.Entry ();
    private TunerFace face = new TunerFace ();
    private Gtk.Image security = new Gtk.Image ();
    private Gtk.Label percent = new Gtk.Label (null);
    private Gtk.Button keep = new Gtk.Button ();
    private Gtk.Button star = new Gtk.Button ();
    public Gtk.MenuButton offers = new Gtk.MenuButton ();
    public Dial dial = new Dial ();
    private Gtk.Box row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Box readout = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    private Gtk.Label time = new Gtk.Label (null);
    private Gtk.Label when = new Gtk.Label (null);

    public Tuner () {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 0);
        add_css_class ("tuner");
        hexpand = true;
        address.input_purpose = Gtk.InputPurpose.URL;
        address.hexpand = true;
        address.width_request = 90;
        address.add_css_class ("online-address");
        address.update_property (Gtk.AccessibleProperty.LABEL, "Address and search", -1);
        percent.add_css_class ("tuner-percent");
        percent.width_chars = 4;
        percent.xalign = 1;
        percent.visible = false;
        star.add_css_class ("flat");
        star.add_css_class ("tuner-star");
        star.action_name = "win.bookmark";
        keep.icon_name = "folder-documents-symbolic";
        keep.add_css_class ("flat");
        keep.add_css_class ("tuner-star");
        keep.action_name = "win.keep";
        row.add_css_class ("tuner-row");
        row.valign = Gtk.Align.START;
        row.append (security);
        row.append (address);
        row.append (percent);
        offers.icon_name = "send-to-symbolic";
        offers.add_css_class ("flat");
        offers.add_css_class ("tuner-offers");
        offers.valign = Gtk.Align.CENTER;
        row.append (offers);
        row.append (keep);
        row.append (star);
        var over = new Gtk.Overlay ();
        over.hexpand = true;
        over.child = face;
        over.add_overlay (row);
        over.set_measure_overlay (row, true);
        readout.add_css_class ("tuner-readout");
        readout.valign = Gtk.Align.START;
        readout.can_target = false;         // the dial is under all of it
        readout.visible = false;
        time.add_css_class ("tuner-time");
        when.ellipsize = Pango.EllipsizeMode.END;
        readout.append (time);
        readout.append (when);
        over.add_overlay (dial);
        over.add_overlay (readout);
        append (over);
    }

    public void show_load (bool loading, double fraction, bool at_start) {
        percent.visible = loading;
        percent.label = "%d%%".printf ((int) (fraction * 100));
        face.point (loading ? fraction : at_start ? 0 : 1, loading);
    }

    /// The day in place of the address, or the address again.
    public void show_dial (bool on) {
        row.visible = !on;
        readout.visible = on;
        face.opacity = on ? 0 : 1;
        if (on) add_css_class ("dialled"); else remove_css_class ("dialled");
    }
    public void show_time () {
        time.label = dial.time ();
        time.visible = time.label != "";
        when.label = dial.chosen < 0 ? "Nothing to turn back to yet" : dial.when () + " · " + dial.count ();
    }

    public void show_star (bool on) {
        star.icon_name = on ? "starred-symbolic" : "non-starred-symbolic";
        star.tooltip_text = on ? "Remove bookmark (Ctrl+D)" : "Bookmark this page (Ctrl+D)";
        star.update_property (Gtk.AccessibleProperty.LABEL, on ? "Remove bookmark" : "Bookmark this page", -1);
    }

    /// The key for the other apps: lit when the page has a feed to follow.
    public void show_offers (bool can, bool feed) {
        offers.visible = can;
        if (feed) offers.add_css_class ("lit"); else offers.remove_css_class ("lit");
        var say = feed ? "Pass on to another app. This page has a feed to follow" : "Pass on to another app";
        offers.tooltip_text = say + " (Ctrl+Shift+O)";
        offers.update_property (Gtk.AccessibleProperty.LABEL, say, -1);
    }

    /// The key that keeps the page: lit when there's a copy, from `day`.
    public void show_kept (string? day, bool can, bool busy) {
        keep.visible = can || busy || day != null;
        if (day != null && !busy) keep.add_css_class ("lit"); else keep.remove_css_class ("lit");
        string say = "Keep in the Library";
        if (busy) say = "Keeping this page…";
        else if (day != null) say = @"Kept on $day" + (can ? ". Keep it again" : "");
        string tip = say;
        if (can && !busy) tip += " (Ctrl+Shift+S)";
        keep.tooltip_text = tip;
        keep.update_property (Gtk.AccessibleProperty.LABEL, say, -1);
    }

    /// An icon and what it means, which screen readers hear with the address.
    public void show_security (string icon, string? tip) {
        security.icon_name = icon;
        security.tooltip_text = tip;
        address.update_property (Gtk.AccessibleProperty.DESCRIPTION, tip ?? "", -1);
    }
}

}
