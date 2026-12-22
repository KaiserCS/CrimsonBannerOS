// SPDX-License-Identifier: GPL-3.0-or-later
// The room round the marquee, lit by whatever is chosen, and the frosted glass that lists and the keyboard are made of.
// The compositor can't blur, so both blur a small picture of their own.
namespace Theater {

/// What lights the room for a tile: a picture, a video's still, or a colour.
public class Lamp : Object {
    public string? file;
    public string? video;
    public Gdk.RGBA colour;
    public Lamp.from_file (string file) { this.file = file; }
    /// A video's still, or until there is one, the colour of its lettered card.
    public Lamp.from_video (string video, string enamel) {
        this.video = video;
        var c = of_enamel (enamel);
        if (c != null) colour = c.colour;
    }
    public Lamp.from_colour (string colour) { this.colour.parse (colour); }
    /// One of the enamels' (theater.css), or none.
    public static Lamp? of_enamel (string name) {
        switch (name) {
        case "blue": return new Lamp.from_colour ("#4F86E8");
        case "teal": return new Lamp.from_colour ("#3AA6B9");
        case "green": return new Lamp.from_colour ("#2FA56A");
        case "amber": return new Lamp.from_colour ("#D99A1E");
        case "orange": return new Lamp.from_colour ("#D9613A");
        case "rose": return new Lamp.from_colour ("#D65DB1");
        case "violet": return new Lamp.from_colour ("#9A62E0");
        default: return null;
        }
    }
    public string key () { return file ?? video ?? colour.to_string (); }
}

private bool contrast (Gtk.Widget w) { return w.get_root () is Gtk.Widget && ((Gtk.Widget) w.get_root ()).has_css_class ("high-contrast"); }

/// The wall behind everything. The light changes slowly from one picture's to the next, once the ring has settled.
public class Room : Gtk.Widget {
    private Gtk.Widget? front;
    private HashTable<string, Gdk.Texture> kept = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
    private Gdk.Texture? now;
    private Gdk.Texture? was;
    private double share = 1;       // of now, over was
    private string wanted = "";
    private uint settling;
    private uint tick;
    private const int SETTLE = 110;
    private const double FADE = 420000;

    class construct { set_layout_manager_type (typeof (Gtk.BinLayout)); }

    public Room (Gtk.Widget front) {
        this.front = front;
        front.set_parent (this);
    }
    public override void dispose () {
        if (settling != 0) { Source.remove (settling); settling = 0; }
        if (front != null) { front.unparent (); front = null; }
        base.dispose ();
    }

    public void light (Lamp lamp) {
        var key = lamp.key ();
        if (key == wanted) return;
        wanted = key;
        if (settling != 0) { Source.remove (settling); settling = 0; }
        var had = kept.lookup (key);
        if (had != null) { change (had); return; }
        settling = Timeout.add (now == null ? 0 : SETTLE, () => {
            settling = 0;
            var pool = lamp.file != null ? null : new Bytes (pool_of (lamp.colour.red, lamp.colour.green, lamp.colour.blue));
            if (lamp.video == null) { make.begin (key, pool, lamp.file); return Source.REMOVE; }
            var still = Utility.video_thumb_file (lamp.video);
            if (FileUtils.test (still, FileTest.EXISTS)) { make.begin (key, null, still); return Source.REMOVE; }
            make.begin (key, pool, null, false);
            Stills.of (lamp.video, LAMP_W, LAMP_H, (t) => { if (wanted == key && t != null) make.begin (key, null, still); });
            return Source.REMOVE;
        });
    }

    /// The light, worked out on a thread: from a colour's pool or a picture. (Not kept while something better is coming.)
    private async void make (string key, Bytes? pool, string? file, bool keep = true) {
        uint8[]? lit = null;
        new Thread<void> ("room", () => {
            lit = pool != null ? wall_lit_by (pool.get_data ()) : wall_for (file);
            Idle.add (make.callback);
        });
        yield;
        if (lit == null) return;        // no such picture: the light stays as it is
        var t = new Gdk.MemoryTexture (WALL_W, WALL_H, Gdk.MemoryFormat.R8G8B8, new Bytes (lit), WALL_W * 3);
        if (kept.size () > 80) kept.remove_all ();
        if (keep) kept.insert (key, t);
        if (key == wanted) change (t);
    }

    private static uint8[]? wall_for (string file) {
        try {
            // small already, so a poster of any size costs little
            int w = 0, h = 0;
            Gdk.Pixbuf.get_file_info (file, out w, out h);
            if (w < 1 || h < 1) return null;
            double s = double.min (1, double.max (4.0 * LAMP_W / w, 4.0 * LAMP_H / h));
            var p = new Gdk.Pixbuf.from_file_at_scale (file, int.max (1, (int) (w * s)), int.max (1, (int) (h * s)), false).apply_embedded_orientation ();
            // the middle of it, in the wall's shape
            double k = double.max ((double) LAMP_W / p.width, (double) LAMP_H / p.height);
            var c = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, LAMP_W, LAMP_H);
            c.fill (0x000000ff);
            p.composite (c, 0, 0, LAMP_W, LAMP_H, (LAMP_W - p.width * k) / 2, (LAMP_H - p.height * k) / 2, k, k, Gdk.InterpType.BILINEAR, 255);
            var rgb = new uint8[LAMP_W * LAMP_H * 3];
            unowned uint8[] from = c.get_pixels ();
            for (int y = 0; y < LAMP_H; y++) for (int x = 0; x < LAMP_W * 3; x++) rgb[y * LAMP_W * 3 + x] = from[y * c.rowstride + x];
            return wall_lit_by (rgb);
        } catch (Error e) { return null; }
    }

    private void change (Gdk.Texture to) {
        if (to == now) return;
        was = now;
        now = to;
        if (!Look.moves () || !get_mapped ()) { stop (); share = 1; was = null; queue_draw (); return; }
        stop ();
        share = 0;
        int64 began = 0;
        tick = add_tick_callback ((w, c) => {
            if (began == 0) began = c.get_frame_time ();
            double t = double.min (1, (c.get_frame_time () - began) / FADE);
            share = t * t * (3 - 2 * t);
            queue_draw ();
            if (t < 1) return Source.CONTINUE;
            was = null;
            tick = 0;
            return Source.REMOVE;
        });
    }
    private void stop () { if (tick != 0) { remove_tick_callback (tick); tick = 0; } }

    public override void snapshot (Gtk.Snapshot snap) {
        if (!contrast (this)) {
            var all = Graphene.Rect ().init (0, 0, get_width (), get_height ());
            if (was != null) snap.append_texture (was, all);
            if (now != null && share < 1) snap.push_opacity (share);
            if (now != null) snap.append_texture (now, all);
            if (now != null && share < 1) snap.pop ();
        }
        if (front != null) snapshot_child (front, snap);
    }
}

/// What's behind a list or the keyboard, out of focus through its glass and dimmed round it.
public class Frost : Gtk.Widget {
    private Gtk.Widget behind;
    private weak Gtk.Widget pane;
    private Gdk.Texture? seen;
    private const int SMALLER = 8;
    /// The panes' corners (.sheet).
    public const int CORNER = 30;

    public Frost (Gtk.Widget behind, Gtk.Widget pane) {
        this.behind = behind;
        this.pane = pane;
        can_target = false;
        look ();
        // (nothing to see yet when the window is only just opening)
        int tries = 0;
        if (seen == null && !contrast (behind)) Timeout.add (60, () => {
            if (get_root () == null) return tries++ < 2;
            look ();
            queue_draw ();
            return seen == null && tries++ < 20;
        });
    }

    /// Behind it as it is now, small and softened: it's still while the pane is up.
    private void look () {
        int w = behind.get_width (), h = behind.get_height ();
        var native = behind.get_native ();
        if (w < SMALLER * 4 || h < SMALLER * 4 || native == null || contrast (behind)) return;
        var snap = new Gtk.Snapshot ();
        snap.scale (1.0f / SMALLER, 1.0f / SMALLER);
        new Gtk.WidgetPaintable (behind).snapshot (snap, w, h);
        var node = snap.to_node ();
        if (node == null) return;
        int sw = w / SMALLER, sh = h / SMALLER;
        var small = native.get_renderer ().render_texture (node, Graphene.Rect ().init (0, 0, sw, sh));
        var px = new uint8[sw * sh * 4];
        small.download (px, sw * 4);        // blue, green, red, alpha, in this machine's order
        var soft = new float[sw * sh * 3];
        for (int i = 0; i < sw * sh; i++) for (int c = 0; c < 3; c++) soft[i * 3 + c] = px[i * 4 + (ByteOrder.HOST == ByteOrder.LITTLE_ENDIAN ? 2 - c : 1 + c)];
        soften (soft, sw, sh, int.max (2, u (18) / SMALLER));
        var rgb = new uint8[sw * sh * 3];
        for (int i = 0; i < rgb.length; i++) rgb[i] = (uint8) (soft[i] + 0.5f);
        seen = new Gdk.MemoryTexture (sw, sh, Gdk.MemoryFormat.R8G8B8, new Bytes (rgb), sw * 3);
    }

    public override void snapshot (Gtk.Snapshot snap) {
        if (contrast (this)) return;
        var all = Graphene.Rect ().init (0, 0, get_width (), get_height ());
        snap.append_color ({ 0, 0, 0, 0.42f }, all);
        Graphene.Rect b;
        if (pane == null || seen == null) return;
        if (!pane.compute_bounds (this, out b)) return;
        var shape = Gsk.RoundedRect ().init_from_rect (b, u (CORNER));
        snap.push_rounded_clip (shape);
        snap.append_texture (seen, all);
        snap.pop ();
    }
}

}
