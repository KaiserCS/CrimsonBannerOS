// SPDX-License-Identifier: GPL-3.0-or-later
// The world as dots under display glass, with a lamp on the chosen time zone's city and the time there now. Pressing it
// picks the nearest city; the menu below it does the same from the keyboard. The land is in the installer
// (data/land.txt, tools/land-dots.py): no map is asked for, and there are no borders on it.
namespace Installer {

public class WorldMap : Gtk.Widget {
    const double NORTH = 80;
    const double SOUTH = -57.5;
    const double STEP = 2.5;             // degrees a dot, as in land.txt
    private string[] land = {};
    private Zone? zone = null;
    private Gtk.Box readout;
    private Gtk.Label city;
    private Gtk.Label clock;
    private uint tick = 0;

    /// A place on the map was pressed.
    public signal void pressed (double latitude, double longitude);

    static construct { set_css_name ("worldmap"); set_accessible_role (Gtk.AccessibleRole.IMG); }

    public WorldMap () {
        overflow = Gtk.Overflow.HIDDEN;
        try {
            var bytes = resources_lookup_data ("/org/redstaros/installer/land.txt", ResourceLookupFlags.NONE);
            var text = new StringBuilder ();
            text.append_len ((string) bytes.get_data (), bytes.length);
            foreach (var line in text.str.split ("\n")) if (line != "") land += line;
        } catch (Error e) { warning ("no land.txt: %s", e.message); }
        readout = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        city = new Gtk.Label ("");
        city.add_css_class ("lcd-label");
        city.xalign = 0;
        clock = new Gtk.Label ("");
        clock.add_css_class ("lcd-digits");
        clock.xalign = 0;
        readout.append (city);
        readout.append (clock);
        readout.set_parent (this);
        var click = new Gtk.GestureClick ();
        click.released.connect ((n, x, y) => {
            double left, top, pitch;
            place_dots (out left, out top, out pitch);
            double lat = NORTH - (y - top) / pitch * STEP, lon = (x - left) / pitch * STEP - 180;
            if (lat <= NORTH && lat >= SOUTH && lon >= -180 && lon <= 180) pressed (lat, lon);
        });
        add_controller (click);
        map.connect (() => { if (tick == 0) tick = Timeout.add_seconds (1, () => { tell_time (); return Source.CONTINUE; }); });
        unmap.connect (() => { if (tick != 0) Source.remove (tick); tick = 0; });
    }

    public override void dispose () {
        if (tick != 0) { Source.remove (tick); tick = 0; }
        if (readout != null) { readout.unparent (); readout = null; }
        base.dispose ();
    }

    public void show_zone (Zone z) {
        zone = z;
        city.label = z.city.up ();
        tell_time ();
        update_property (Gtk.AccessibleProperty.LABEL, "Map of the world, %s marked".printf (z.city), -1);
        queue_draw ();
    }

    private void tell_time () {
        if (zone == null) return;
        try {
            var said = new DateTime.now (new TimeZone.identifier (zone.id)).format ("%H:%M");
            if (clock.label != said) clock.label = said;
        } catch (Error e) { clock.label = "--:--"; }
    }

    public override void measure (Gtk.Orientation o, int for_size, out int minimum, out int natural, out int min_base, out int nat_base) {
        min_base = nat_base = -1;
        minimum = natural = o == Gtk.Orientation.HORIZONTAL ? 480 : 264;
    }

    public override void size_allocate (int w, int h, int baseline) {
        Gtk.Requisition least, size;
        readout.get_preferred_size (out least, out size);
        var at = new Gsk.Transform ().translate ({ 16, h - size.height - 10 });
        readout.allocate (size.width, size.height, -1, at);
    }

    private void place_dots (out double left, out double top, out double pitch) {
        double rows = land.length, columns = 360 / STEP;
        pitch = double.min ((get_width () - 20) / columns, (get_height () - 12) / rows);
        left = (get_width () - columns * pitch) / 2;
        top = (get_height () - rows * pitch) / 2;
    }

    public override void snapshot (Gtk.Snapshot s) {
        int w = get_width (), h = get_height ();
        var all = Graphene.Rect ();
        all.init (0, 0, w, h);
        var cr = s.append_cairo (all);
        bool plain = Parts.high_contrast (this);
        double left, top, pitch;
        place_dots (out left, out top, out pitch);
        Parts.rgb (cr, plain ? 0xFFFFFF : 0x6B6D75);
        for (int r = 0; r < land.length; r++)
            for (int c = 0; c < land[r].length; c++)
                if (land[r][c] == '#') {
                    cr.new_sub_path ();
                    cr.arc (left + (c + 0.5) * pitch, top + (r + 0.5) * pitch, pitch * 0.33, 0, 2 * Math.PI);
                }
        cr.fill ();
        if (zone != null && zone.placed) {
            double x = left + (zone.longitude + 180) / STEP * pitch, y = top + (NORTH - zone.latitude) / STEP * pitch;
            cr.set_line_width (1);                       // the lines that cross on it
            Parts.rgb (cr, plain ? 0xFFD700 : 0xF02028, plain ? 1 : 0.35);
            cr.move_to (Math.floor (x) + 0.5, 0); cr.rel_line_to (0, h);
            cr.move_to (0, Math.floor (y) + 0.5); cr.rel_line_to (w, 0);
            cr.stroke ();
            if (!plain) {
                var glow = new Cairo.Pattern.radial (x, y, 0, x, y, 22);
                Parts.stop (glow, 0, 0xF02028, 0.75);
                Parts.stop (glow, 1, 0xF02028, 0);
                cr.set_source (glow);
                cr.arc (x, y, 22, 0, 2 * Math.PI);
                cr.fill ();
            }
            Parts.rgb (cr, plain ? 0xFFD700 : 0xFF5A60);
            cr.arc (x, y, 4, 0, 2 * Math.PI);
            cr.fill ();
            Parts.rgb (cr, 0xFFFFFF, 0.9);
            cr.arc (x, y - 0.5, 1.6, 0, 2 * Math.PI);
            cr.fill ();
        }
        if (!plain) {                                    // the cover's sheen
            var sheen = new Cairo.Pattern.linear (0, 0, 0, h * 0.5);
            Parts.stop (sheen, 0, 0xFFFFFF, 0.09);
            Parts.stop (sheen, 1, 0xFFFFFF, 0.01);
            cr.set_source (sheen);
            cr.rectangle (0, 0, w, h * 0.5);
            cr.fill ();
        }
        snapshot_child (readout, s);
    }
}

}
