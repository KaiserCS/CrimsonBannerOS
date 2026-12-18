// SPDX-License-Identifier: GPL-3.0-or-later
// Music's parts: the disc (it spins in its case while a song plays; the deck look after Kizarov3's CDPlayer, MIT,
// the C# shell's NOTICE's text kept in utilities/NOTICE-music), covers made small on a thread of their own,
// the player (GStreamer's playbin, sound only), and MPRIS, so the shell, media keys and other programs can see and
// steer what's playing.
using Utility;

/// A CD, drawn from its playing side as one looks in life: the hole, the clear hub with its stacking ring, the bright
/// mirror band with the disc's code etched in it, the recorded area (darker, a rainbow where the light falls across
/// its spiral of pits, faint rings between the songs), the unrecorded mirror beyond it and the clear rim. The light
/// and its rainbow stay where they are while the disc turns, as they do; the etched code turns with it, which is how
/// a turning disc is seen. It turns while `spinning` (and animations are on).
class Disc : Gtk.Widget {
    private double angle;
    private uint tick;
    private int64 last_frame;
    private Gdk.Texture? face;      // the still part, drawn once for each size
    private int face_px;
    public bool spinning { get; set; }
    public int size { get; set; default = 240; }
    /// How much larger it's drawn on screen than its size (inside a DeckZoom): its picture is made for that.
    public double zoom { get; set; default = 1; }

    // the parts, as fractions of the radius (a 120 mm disc: the 15 mm hole, the stacking ring, the 46 mm data start)
    const double HOLE = 0.125;
    const double STACK = 0.285;
    const double MIRROR = 0.31;
    const double DATA = 0.40;
    const double DATA_END = 0.86;   // where the music ends; past it, mirror again
    const double RIM = 0.975;
    const double[] GAPS = { 0.47, 0.545, 0.62, 0.69, 0.765, 0.82 };   // between the songs
    const string CODE = "CRIMSON BANNER  \u00b7  CBM 0001-1  \u00b7  MADE IN COMMON  \u00b7  01  \u00b7  ";

    public Disc (int size) {
        Object (size: size);
        set_size_request (size, size);
        halign = Gtk.Align.CENTER;
        valign = Gtk.Align.CENTER;
        notify["spinning"].connect (turn);
        notify["scale-factor"].connect (() => { face = null; queue_draw (); });
        notify["zoom"].connect (() => { face = null; queue_draw (); });
        // Reduce motion: a still disc, and no drawing it again every frame
        var s = Gtk.Settings.get_default ();
        if (s != null) s.notify["gtk-enable-animations"].connect (turn);
    }

    /// Turns while it's spinning and animations are on; otherwise asks for no frames at all.
    private void turn () {
        bool on = spinning && animations ();
        if (on && tick == 0) {
            last_frame = 0;
            tick = add_tick_callback ((w, clock) => {
                var now = clock.get_frame_time ();
                if (last_frame != 0) angle = (angle + (now - last_frame) / 1000000.0 * 90.0) % 360.0;   // a turn in 4 s
                last_frame = now;
                queue_draw ();
                return GLib.Source.CONTINUE;
            });
        } else if (!on && tick != 0) { remove_tick_callback (tick); tick = 0; }
    }

    public override void dispose () {
        var s = Gtk.Settings.get_default ();
        if (s != null) SignalHandler.disconnect_by_data (s, this);
        base.dispose ();
    }

    private bool animations () {
        var s = Gtk.Settings.get_default ();
        return s == null || s.gtk_enable_animations;
    }

    public override Gtk.SizeRequestMode get_request_mode () { return Gtk.SizeRequestMode.CONSTANT_SIZE; }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_base, out int nat_base) {
        min = size; nat = size; min_base = -1; nat_base = -1;
    }

    public override void snapshot (Gtk.Snapshot s) {
        float w = get_width (), h = get_height ();
        float d = float.min (w, h), r = d / 2;
        if (d < 1) return;
        int px = (int) Math.ceil (d * get_scale_factor () * zoom);
        if (face == null || face_px != px) { face = draw_face (px); face_px = px; }
        Graphene.Rect all = { { (w - d) / 2, (h - d) / 2 }, { d, d } };
        s.append_texture (face, all);
        if (r < 60) return;   // the code's too small to see on a small disc
        // the code etched in the mirror band, turning with the disc
        Graphene.Point centre = { w / 2, h / 2 };
        s.save ();
        s.translate (centre);
        s.rotate ((float) angle);
        float br = (float) (DATA * r);
        Graphene.Rect band = { { -br, -br }, { 2 * br, 2 * br } };
        var cr = s.append_cairo (band);
        etch (cr, r);
        s.restore ();
    }

    /// The code round the mirror band, a letter at a time, faint and grey as etching is.
    private static void etch (Cairo.Context cr, double r) {
        double mid = (MIRROR + DATA) / 2 * r, band = (DATA - MIRROR) * r;
        cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.NORMAL);
        cr.set_font_size (band * 0.62);
        Cairo.TextExtents e;
        Cairo.FontExtents fe;
        cr.font_extents (out fe);
        // spaced to go once round
        double total = 0;
        unichar c;
        for (int i = 0; CODE.get_next_char (ref i, out c);) { cr.text_extents (c.to_string (), out e); total += e.x_advance; }
        double stretch = 2 * Math.PI * mid / total;
        double a = 0;
        cr.set_source_rgba (0.22, 0.23, 0.26, 0.55);
        for (int i = 0; CODE.get_next_char (ref i, out c);) {
            var ch = c.to_string ();
            cr.text_extents (ch, out e);
            double step = e.x_advance * stretch / mid;
            cr.save ();
            cr.rotate (a + step / 2);
            cr.move_to (-e.x_advance / 2, -mid + (fe.ascent - fe.descent) / 2);
            cr.show_text (ch);
            cr.restore ();
            a += step;
        }
    }

    /// The disc as the light falls on it, px across: worked out a point at a time, four samples to each pixel.
    private static Gdk.Texture draw_face (int px) {
        var surf = new Cairo.ImageSurface (Cairo.Format.ARGB32, px, px);
        int stride = surf.get_stride ();
        unowned uint8[] data = surf.get_data ();
        double half = px / 2.0;
        for (int y = 0; y < px; y++) {
            for (int x = 0; x < px; x++) {
                double sr = 0, sg = 0, sb = 0, sa = 0;
                for (int k = 0; k < 4; k++) {
                    double fx = (x + 0.25 + 0.5 * (k % 2) - half) / half;
                    double fy = (y + 0.25 + 0.5 * (k / 2) - half) / half;
                    double cr, cg, cb, ca;
                    shade (fx, fy, 1.0 / half, out cr, out cg, out cb, out ca);
                    sr += cr * ca; sg += cg * ca; sb += cb * ca; sa += ca;
                }
                int o = y * stride + x * 4;   // ARGB32, premultiplied: B, G, R, A in memory here
                data[o] = (uint8) (sb / 4 * 255).clamp (0, 255);
                data[o + 1] = (uint8) (sg / 4 * 255).clamp (0, 255);
                data[o + 2] = (uint8) (sr / 4 * 255).clamp (0, 255);
                data[o + 3] = (uint8) (sa / 4 * 255).clamp (0, 255);
            }
        }
        surf.mark_dirty ();
        var bytes = new Bytes (data[0:stride * px]);
        return new Gdk.MemoryTexture (px, px, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, bytes, stride);
    }

    /// One point of the disc (x and y from -1 to 1, its centre 0; `pixel`, a pixel's width there): its colour and
    /// how much it covers what's behind. The light comes from the upper left.
    internal static void shade (double x, double y, double pixel, out double r, out double g, out double b, out double a) {
        double p = Math.sqrt (x * x + y * y);
        r = g = b = a = 0;
        if (p >= 1 || p <= HOLE) return;
        double phi = Math.atan2 (y, x);
        const double LIGHT = -0.75 * Math.PI;
        double towards = Math.cos (phi - LIGHT);              // 1 facing the light, -1 away
        // the room in the mirror: lighter towards the light, and a soft highlight
        double hx = x + 0.42, hy = y + 0.46;
        double glint = Math.exp (-(hx * hx + hy * hy) / 0.10);
        if (p < MIRROR) {
            // clear polycarbonate: what's behind shows through, a little greyed
            r = g = 0.90; b = 0.93; a = 0.10 + 0.08 * Math.fabs (towards);
            if (p > 0.2 && p < 0.275) a += 0.08;                     // the frosted clamping ring
            if (Math.fabs (p - STACK) < 1.2 * pixel) {                    // the stacking ring, a ridge: lit on one side
                double lit = 0.5 + 0.5 * towards;
                r = g = b = lit; a = 0.55;
            }
            if (p - HOLE < 1.2 * pixel) { r = g = b = 0.5; a = 0.4; }  // the hole's moulded edge
            return;
        }
        if (p > RIM) {
            r = g = 0.88; b = 0.91; a = 0.45;
            if (1 - p < 1.2 * pixel) { r = g = b = 0.25; a = 0.5; }    // the edge, so the disc stands off a light page
            return;
        }
        a = 1;
        bool recorded = p >= DATA && p < DATA_END;
        // bare aluminium behind the plastic: a mirror of the room, cool grey
        double v = recorded ? 0.64 + 0.07 * towards : 0.80 + 0.09 * towards;
        r = v; g = v + 0.01; b = v + 0.035;
        if (recorded) {
            // the gaps between the songs, faint rings
            foreach (double gap in GAPS)
                if (Math.fabs (p - gap) < 0.7 * pixel) { r -= 0.03; g -= 0.03; b -= 0.03; }
            // the rainbow: the spiral of pits splits the light into a bow-tie of colour along the light's line
            double off = Math.remainder (phi - LIGHT, Math.PI);       // -π/2…π/2 from the line
            double lobe = Math.exp (-off * off / (2 * 0.28 * 0.28));
            double hue = (0.10 + 2.3 * (p - DATA) + 0.9 * off) % 1.0;
            if (hue < 0) hue += 1;
            float sr, sg, sb;
            Gtk.hsv_to_rgb ((float) (0.83 * hue), 0.62f, 1.0f, out sr, out sg, out sb);
            double strength = 0.58 * lobe * (towards > 0 ? 1.0 : 0.75);
            r = r * (1 - strength) + sr * strength;
            g = g * (1 - strength) + sg * strength;
            b = b * (1 - strength) + sb * strength;
        } else if (Math.fabs (p - DATA_END) < 0.8 * pixel || Math.fabs (p - DATA) < 0.8 * pixel) {
            r -= 0.08; g -= 0.08; b -= 0.08;                           // the music's edges
        }
        r += 0.28 * glint; g += 0.28 * glint; b += 0.28 * glint;
        r = r.clamp (0, 1); g = g.clamp (0, 1); b = b.clamp (0, 1);
    }
}

/// One child laid out at the size it was designed for and drawn larger as the window grows: past base_width ×
/// base_height it's laid out at the room divided by the zoom and scaled up by it (up to max_zoom), so in a large or
/// maximised window the deck's case, faceplate, keys and booklet grow together rather than the faceplate stretching
/// into an empty panel. At the base size or smaller, the child is given the room as it is. `zoomed` tells the parts
/// drawn as pictures (the disc) to draw them for the larger size, so they stay sharp.
class DeckZoom : Gtk.Widget {
    private Gtk.Widget child;
    private int base_width;
    private int base_height;
    private double max_zoom;
    public double zoom { get; private set; default = 1; }

    public DeckZoom (Gtk.Widget child, int base_width, int base_height, double max_zoom) {
        this.child = child;
        this.base_width = base_width;
        this.base_height = base_height;
        this.max_zoom = max_zoom;
        child.set_parent (this);
    }

    public override Gtk.SizeRequestMode get_request_mode () { return child.get_request_mode (); }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_base, out int nat_base) {
        child.measure (o, for_size, out min, out nat, out min_base, out nat_base);
        min_base = nat_base = -1;
    }

    public override void size_allocate (int width, int height, int baseline) {
        double z = double.min ((double) width / base_width, (double) height / base_height).clamp (1, max_zoom);
        int w = (int) (width / z), h = (int) (height / z);
        // never below what the child needs (rounding)
        int mw, nw, mh, nh, b1, b2;
        child.measure (Gtk.Orientation.HORIZONTAL, -1, out mw, out nw, out b1, out b2);
        w = int.max (w, mw);
        child.measure (Gtk.Orientation.VERTICAL, w, out mh, out nh, out b1, out b2);
        h = int.max (h, mh);
        if (z != zoom) zoom = z;
        var t = new Gsk.Transform ().translate ({ (float) ((width - w * z) / 2), (float) ((height - h * z) / 2) }).scale ((float) z, (float) z);
        child.allocate (w, h, -1, t);
    }

    public override void dispose () {
        if (child.get_parent () == this) child.unparent ();
        base.dispose ();
    }
}

/// Three columns side by side, the middle one taking the room left; when the window is too narrow for all three,
/// a side column is put away (`end_first`: the end one first), so the window can be made as narrow as the middle.
/// The side columns are given their minimum widths. Used by the deck (the case, the faceplate, the booklet) and
/// the faceplate along the bottom (the song, the keys, the display and volume).
class SideColumns : Gtk.Widget {
    private Gtk.Widget start;
    private Gtk.Widget middle;
    private Gtk.Widget end;
    private int spacing;
    private bool end_first;

    public SideColumns (Gtk.Widget start, Gtk.Widget middle, Gtk.Widget end, int spacing, bool end_first) {
        this.start = start; this.middle = middle; this.end = end;
        this.spacing = spacing;
        this.end_first = end_first;
        start.set_parent (this);
        middle.set_parent (this);
        end.set_parent (this);
    }

    private int min_width (Gtk.Widget w) {
        if (!w.visible) return 0;
        int min, nat, mb, nb;
        w.measure (Gtk.Orientation.HORIZONTAL, -1, out min, out nat, out mb, out nb);
        return min;
    }

    public override Gtk.SizeRequestMode get_request_mode () { return Gtk.SizeRequestMode.CONSTANT_SIZE; }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_base, out int nat_base) {
        min = 0; nat = 0; min_base = -1; nat_base = -1;
        if (o == Gtk.Orientation.HORIZONTAL) {
            // as narrow as the middle; as wide as all three would like
            int m, n, mb, nb;
            middle.measure (o, -1, out m, out n, out mb, out nb);
            min = m;
            nat = n;
            foreach (var w in new Gtk.Widget[] { start, end }) {
                if (!w.visible) continue;
                w.measure (o, -1, out m, out n, out mb, out nb);
                nat += n + spacing;
            }
            return;
        }
        foreach (var w in new Gtk.Widget[] { start, middle, end }) {
            if (!w.visible) continue;
            int m, n, mb, nb;
            w.measure (o, -1, out m, out n, out mb, out nb);
            min = int.max (min, m);
            nat = int.max (nat, n);
        }
    }

    public override void size_allocate (int width, int height, int baseline) {
        int sw = min_width (start), mw = min_width (middle), ew = min_width (end);
        // which side columns fit beside the middle, the one that goes first put away first
        bool all = width >= sw + mw + ew + (sw > 0 ? spacing : 0) + (ew > 0 ? spacing : 0);
        bool show_start = all || (!end_first ? false : width >= sw + mw + spacing);
        bool show_end = all || (end_first ? false : width >= mw + ew + spacing);
        if (sw == 0) show_start = false;
        if (ew == 0) show_end = false;
        start.set_child_visible (show_start);
        end.set_child_visible (show_end);
        int x = 0;
        int mid = width - (show_start ? sw + spacing : 0) - (show_end ? ew + spacing : 0);
        if (show_start) { start.allocate (sw, height, -1, new Gsk.Transform ()); x = sw + spacing; }
        middle.allocate (int.max (mw, mid), height, -1, new Gsk.Transform ().translate ({ x, 0 }));
        if (show_end) end.allocate (ew, height, -1, new Gsk.Transform ().translate ({ width - ew, 0 }));
    }

    public override void dispose () {
        if (start.get_parent () == this) start.unparent ();
        if (middle.get_parent () == this) middle.unparent ();
        if (end.get_parent () == this) end.unparent ();
        base.dispose ();
    }
}

/// Pictures made small on a thread of their own; each asked for once.
class CoverLoader : Object {
    private AsyncQueue<string> queue = new AsyncQueue<string> ();
    private HashTable<string, Gdk.Texture> made = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
    private HashTable<string, bool> asked = new HashTable<string, bool> (str_hash, str_equal);
    private bool started;
    public signal void ready (string file, Gdk.Texture t);

    public Gdk.Texture? get (string file) { return made.lookup (file); }

    public void want (string file) {
        if (made.lookup (file) != null || asked.lookup (file)) return;
        asked.insert (file, true);
        if (!started) { started = true; new Thread<void*> ("covers", work); }
        queue.push (file);
    }

    private void* work () {
        while (true) {
            var file = queue.pop ();
            Gdk.Pixbuf? pb = null;
            try { pb = new Gdk.Pixbuf.from_file_at_scale (file, 400, 400, true); } catch (Error e) { pb = null; }
            var done = pb;
            var f = file;
            Idle.add (() => {
                if (done != null) { var t = Gdk.Texture.for_pixbuf (done); made.insert (f, t); ready (f, t); }
                return GLib.Source.REMOVE;
            });
        }
    }
}

/// A cover for an album that has none: two colours of its own, from its name.
Gdk.Texture made_cover (string key) {
    var surf = new Cairo.ImageSurface (Cairo.Format.ARGB32, 200, 200);
    var cr = new Cairo.Context (surf);
    uint hsh = str_hash (key);
    float r1, g1, b1, r2, g2, b2;
    Gtk.hsv_to_rgb ((float) ((hsh % 360) / 360.0), 0.55f, 0.42f, out r1, out g1, out b1);
    Gtk.hsv_to_rgb ((float) (((hsh / 360) % 360) / 360.0), 0.45f, 0.78f, out r2, out g2, out b2);
    cr.set_source_rgb (r1, g1, b1);
    cr.paint ();
    cr.set_source_rgb (r2, g2, b2);
    switch (hsh % 3) {
    case 0: cr.move_to (200, 0); cr.line_to (200, 200); cr.line_to (0, 200); cr.close_path (); cr.fill (); break;
    case 1: cr.arc (130, 70, 46, 0, 2 * Math.PI); cr.fill (); break;
    default: for (int i = 0; i < 200; i += 28) { cr.rectangle (i, 0, 14, 200); } cr.fill (); break;
    }
    surf.flush ();
    unowned uint8[] data = surf.get_data ();
    var bytes = new Bytes (data[0:surf.get_stride () * 200]);
    return new Gdk.MemoryTexture (200, 200, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, bytes, surf.get_stride ());
}

/// GStreamer's playbin, for sound: files, the web (podcasts) and audio CDs (cdda://).
class MusicPlayer : Object {
    public Gst.Element? bin;
    public string? problem;
    public int64 length_ms;
    private bool started;
    private int64 start_ms;
    public signal void ended ();
    public signal void failed (string why);
    public signal void changed ();
    public signal void tags (Gst.TagList list);

    public MusicPlayer () {
        bin = Gst.ElementFactory.make ("playbin", "music");
        if (bin == null) { problem = "GStreamer's playbin isn't installed: install gst-plugins-base."; return; }
        var none = Gst.ElementFactory.make ("fakesink", "no-video");
        if (none != null) bin.set ("video-sink", none);
        bin.get_bus ().add_watch (Priority.DEFAULT, on_bus);
    }

    private bool on_bus (Gst.Bus bus, Gst.Message m) {
        switch (m.type) {
        case Gst.MessageType.EOS: ended (); break;
        case Gst.MessageType.ERROR:
            Error err;
            string? dbg;
            m.parse_error (out err, out dbg);
            bin.set_state (Gst.State.NULL);
            failed (err.message);
            break;
        case Gst.MessageType.ASYNC_DONE:
            if (!started) {
                started = true;
                int64 d = 0;
                if (bin.query_duration (Gst.Format.TIME, out d)) length_ms = d / 1000000;
                if (start_ms > 0) seek_to (start_ms);
                bin.set_state (Gst.State.PLAYING);
            }
            changed ();
            break;
        case Gst.MessageType.DURATION_CHANGED:
            int64 d = 0;
            if (bin.query_duration (Gst.Format.TIME, out d)) length_ms = d / 1000000;
            changed ();
            break;
        case Gst.MessageType.TAG:
            Gst.TagList list;
            m.parse_tag (out list);
            tags (list);
            break;
        case Gst.MessageType.STATE_CHANGED:
            if (m.src == bin) changed ();
            break;
        default: break;
        }
        return true;
    }

    public void open (string uri, int64 start_at = 0) {
        if (bin == null) return;
        forget_seek ();
        bin.set_state (Gst.State.NULL);
        started = false;
        start_ms = start_at;
        length_ms = 0;
        bin.set ("uri", uri);
        bin.set_state (Gst.State.PAUSED);
    }

    public void stop () { forget_seek (); if (bin != null) { bin.set_state (Gst.State.NULL); started = false; } }

    public bool playing {
        get {
            if (bin == null) return false;
            Gst.State s = Gst.State.NULL, p = Gst.State.VOID_PENDING;
            bin.get_state (out s, out p, 0);
            return (p != Gst.State.VOID_PENDING ? p : s) == Gst.State.PLAYING;
        }
    }

    public bool loaded {
        get {
            if (bin == null) return false;
            Gst.State s = Gst.State.NULL, p = Gst.State.VOID_PENDING;
            bin.get_state (out s, out p, 0);
            return s >= Gst.State.PAUSED || p >= Gst.State.PAUSED;
        }
    }

    public void play () { if (bin != null) bin.set_state (Gst.State.PLAYING); }
    public void pause () { if (bin != null) bin.set_state (Gst.State.PAUSED); }

    public int64 position_ms () {
        int64 p = 0;
        if (bin == null || !bin.query_position (Gst.Format.TIME, out p)) return 0;
        return p / 1000000;
    }

    /// Never onto the song's very end: dragging along the bar to its right edge seeked to the end, the song ended
    /// there (EOS) and the next began under the drag, or on the last song Music stopped altogether.
    public const int64 END_GUARD_MS = 750;
    /// A drag along the bar asks for a seek at every step of the pointer; one is made at once, then at most one
    /// every SEEK_EVERY_MS, to the latest place asked for, so playbin isn't flushed dozens of times a second.
    public const uint SEEK_EVERY_MS = 60;
    private int64 seek_target = -1;
    private uint seek_later = 0;

    public void seek_to (int64 ms) {
        if (bin == null) return;
        int64 len = length_ms;
        if (len <= 0) {
            int64 d = 0;
            if (bin.query_duration (Gst.Format.TIME, out d) && d > 0) len = d / 1000000;
        }
        if (len > 0) ms = clamp_int64 (ms, 0, int64.max (0, len - END_GUARD_MS));
        if (ms < 0) ms = 0;
        seek_target = ms;
        if (seek_later != 0) return;
        seek_now ();
        seek_later = Timeout.add (SEEK_EVERY_MS, () => {
            if (seek_target >= 0) { seek_now (); return Source.CONTINUE; }
            seek_later = 0;
            return Source.REMOVE;
        });
    }

    private void seek_now () {
        bin.seek_simple (Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.KEY_UNIT, seek_target * 1000000);
        seek_target = -1;
    }

    private void forget_seek () {
        seek_target = -1;
        if (seek_later != 0) { Source.remove (seek_later); seek_later = 0; }
    }

    public void set_volume (int pct, bool muted) {
        if (bin == null) return;
        double v = pct / 100.0;
        bin.set ("volume", v * v * v);
        bin.set ("mute", muted);
    }
}

/// The tracks on the audio CD in the drive (cdda://), counted on a thread: 0 when there's no disc.
async int cd_track_count (string device) {
    int count = 0;
    SourceFunc back = cd_track_count.callback;
    new Thread<void*> ("cd", () => {
        Gst.Element? src = null;
        try { src = Gst.Element.make_from_uri (Gst.URIType.SRC, "cdda://1", null); } catch (Error e) { src = null; }
        if (src != null) {
            src.set ("device", device);
            var sink = Gst.ElementFactory.make ("fakesink", null);
            var pipe = new Gst.Pipeline (null);
            pipe.add (src);
            pipe.add (sink);
            src.link (sink);
            pipe.set_state (Gst.State.PAUSED);
            Gst.State s = Gst.State.NULL, p = Gst.State.VOID_PENDING;
            pipe.get_state (out s, out p, 8 * Gst.SECOND);
            int64 n = 0;
            var fmt = Gst.Format.get_by_nick ("track");
            if (fmt != Gst.Format.UNDEFINED && src.query_duration (fmt, out n)) count = (int) n;
            pipe.set_state (Gst.State.NULL);
        }
        Idle.add ((owned) back);
        return null;
    });
    yield;
    return count;
}

// ── MPRIS (org.mpris.MediaPlayer2): what's playing, for the shell, media keys and others ──

/// What the window gives MPRIS.
interface Deck : Object {
    public abstract bool deck_playing ();
    public abstract bool deck_loaded ();
    public abstract Track? deck_track ();
    public abstract string? deck_art ();
    public abstract int64 deck_position ();
    public abstract int64 deck_length ();
    public abstract int deck_volume ();
    public abstract void deck_set_volume (int pct);
    public abstract void deck_play_pause ();
    public abstract void deck_play ();
    public abstract void deck_pause ();
    public abstract void deck_stop ();
    public abstract void deck_next ();
    public abstract void deck_previous ();
    public abstract void deck_seek (int64 ms);
    public abstract void deck_open (string path);
    public abstract void deck_raise ();
    public abstract void deck_quit ();
}

[DBus (name = "org.mpris.MediaPlayer2")]
class MprisRoot : Object {
    private weak Deck deck;
    public MprisRoot (Deck deck) { this.deck = deck; }
    public bool can_quit { get { return true; } }
    public bool can_raise { get { return true; } }
    public bool has_track_list { get { return false; } }
    public string identity { owned get { return "Music"; } }
    public string desktop_entry { owned get { return "crimson-music"; } }
    public string[] supported_uri_schemes { owned get { return { "file", "cdda", "https", "http" }; } }
    public string[] supported_mime_types { owned get { return { "audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav", "audio/mp4", "audio/opus" }; } }
    public void raise () throws DBusError, IOError { deck.deck_raise (); }
    public void quit () throws DBusError, IOError { deck.deck_quit (); }
}

[DBus (name = "org.mpris.MediaPlayer2.Player")]
class MprisPlayer : Object {
    private weak Deck deck;
    public MprisPlayer (Deck deck) { this.deck = deck; }

    public string playback_status {
        owned get { return deck.deck_playing () ? "Playing" : deck.deck_loaded () ? "Paused" : "Stopped"; }
    }
    public string loop_status { owned get { return "None"; } set { } }
    public double rate { get { return 1.0; } set { } }
    public bool shuffle { get { return false; } set { } }
    public HashTable<string, Variant> metadata {
        owned get {
            var m = new HashTable<string, Variant> (str_hash, str_equal);
            var t = deck.deck_track ();
            if (t == null) return m;
            m.insert ("mpris:trackid", new Variant.object_path ("/org/redstaros/Music/Track/%u".printf (str_hash (t.path))));
            m.insert ("xesam:title", t.title);
            m.insert ("xesam:artist", new Variant.strv ({ t.artist }));
            m.insert ("xesam:album", t.album);
            if (t.number > 0) m.insert ("xesam:trackNumber", t.number);
            var len = deck.deck_length ();
            if (len > 0) m.insert ("mpris:length", new Variant.int64 (len * 1000));
            var art = deck.deck_art ();
            if (art != null) m.insert ("mpris:artUrl", File.new_for_path (art).get_uri ());
            if (t.path.has_prefix ("/")) m.insert ("xesam:url", File.new_for_path (t.path).get_uri ());
            return m;
        }
    }
    public double volume { get { return deck.deck_volume () / 100.0; } set { deck.deck_set_volume ((int) (value * 100)); } }
    public int64 position { get { return deck.deck_position () * 1000; } }
    public double minimum_rate { get { return 1.0; } }
    public double maximum_rate { get { return 1.0; } }
    public bool can_go_next { get { return true; } }
    public bool can_go_previous { get { return true; } }
    public bool can_play { get { return true; } }
    public bool can_pause { get { return true; } }
    public bool can_seek { get { return deck.deck_length () > 0; } }
    public bool can_control { get { return true; } }

    public signal void seeked (int64 position);

    public void next () throws DBusError, IOError { deck.deck_next (); }
    public void previous () throws DBusError, IOError { deck.deck_previous (); }
    public void pause () throws DBusError, IOError { deck.deck_pause (); }
    public void play_pause () throws DBusError, IOError { deck.deck_play_pause (); }
    public void stop () throws DBusError, IOError { deck.deck_stop (); }
    public void play () throws DBusError, IOError { deck.deck_play (); }
    public void seek (int64 offset) throws DBusError, IOError { deck.deck_seek (deck.deck_position () + offset / 1000); }
    public void set_position (ObjectPath track, int64 pos) throws DBusError, IOError { deck.deck_seek (pos / 1000); }
    public void open_uri (string uri) throws DBusError, IOError {
        var p = File.new_for_uri (uri).get_path ();
        if (p != null) deck.deck_open (p);
    }
}

/// Puts Music on the session bus as an MPRIS player; `changed` tells listeners what moved.
class Mpris : Object {
    private DBusConnection? conn;
    private MprisPlayer player;
    private MprisRoot root;

    public Mpris (Deck deck) {
        root = new MprisRoot (deck);
        player = new MprisPlayer (deck);
        Bus.own_name (BusType.SESSION, "org.mpris.MediaPlayer2.crimson_music", BusNameOwnerFlags.NONE, (c, name) => {
            try {
                c.register_object ("/org/mpris/MediaPlayer2", root);
                c.register_object ("/org/mpris/MediaPlayer2", player);
                conn = c;
            } catch (IOError e) { warning ("music: MPRIS: %s", e.message); }
        }, (c, name) => { }, (c, name) => { });
    }

    private string? last_sent;

    /// Tells listeners (PropertiesChanged) what changed: playing, the track, the volume. The same again isn't sent.
    public void changed () {
        if (conn == null) return;
        Variant md = player.metadata;
        var status = player.playback_status;
        var vol = new Variant.double (player.volume);
        var seek = new Variant.boolean (player.can_seek);
        var now = "%s %s %s %s".printf (status, md.print (false), vol.print (false), seek.print (false));
        if (now == last_sent) return;
        last_sent = now;
        var b = new VariantBuilder (new VariantType ("a{sv}"));
        b.add ("{sv}", "PlaybackStatus", new Variant.string (status));
        b.add ("{sv}", "Metadata", md);
        b.add ("{sv}", "Volume", vol);
        b.add ("{sv}", "CanSeek", seek);
        try {
            conn.emit_signal (null, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                new Variant ("(sa{sv}as)", "org.mpris.MediaPlayer2.Player", b, new VariantBuilder (new VariantType ("as"))));
        } catch (Error e) { }
    }

    public void seeked (int64 ms) { player.seeked (ms * 1000); }
}
