// SPDX-License-Identifier: GPL-3.0-or-later
// The folded rack open for the pointer (rack.vala): the page's sheet draws back over its own left edge, and the tabs'
// names are on the window's glass where it was. What's on the sheet neither moves nor changes size, so the page isn't
// laid out again. A tab has one of these round its sheet and one inside it, set to the same.
namespace Online {

/// Holds one widget and puts it `by` to the side: to the right and that much narrower, or with `back` to the left and
/// that much wider.
public class Slide : Gtk.Widget {
    private Gtk.Widget held;
    private bool back;
    /// How far it can go, and how far it has.
    private int room;
    private int by;

    public Slide (Gtk.Widget held, bool back) {
        this.held = held;
        this.back = back;
        hexpand = vexpand = true;
        held.set_parent (this);
    }
    public override void dispose () { if (held != null) { held.unparent (); held = null; } base.dispose (); }

    public void put (int by, int room) {
        if (this.room != room) { this.room = room; queue_resize (); }
        if (this.by == by) return;
        this.by = by;
        queue_allocate ();          // each frame of the way: nothing is measured again
    }

    public override Gtk.SizeRequestMode get_request_mode () { return held.get_request_mode (); }
    /// The two cancel out, so a sheet drawn back asks for what it always does.
    public override void measure (Gtk.Orientation way, int across, out int min, out int nat, out int min_base, out int nat_base) {
        int more = back ? -room : room;
        if (way == Gtk.Orientation.HORIZONTAL) {
            held.measure (way, across, out min, out nat, null, null);
            min = int.max (0, min + more);
            nat = int.max (min, nat + more);
        } else {
            int narrowest;
            held.measure (Gtk.Orientation.HORIZONTAL, -1, out narrowest, null, null, null);
            held.measure (way, across < 0 ? -1 : int.max (narrowest, across - more), out min, out nat, null, null);
        }
        min_base = nat_base = -1;
    }
    public override void size_allocate (int width, int height, int baseline) {
        int x = back ? -by : by;
        held.allocate (width - x, height, -1, new Gsk.Transform ().translate ({ x, 0 }));
    }
}

}
