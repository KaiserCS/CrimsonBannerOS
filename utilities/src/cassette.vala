// SPDX-License-Identifier: GPL-3.0-or-later
// Voice Memos' cassette: the tape in the deck under the Record key, drawn with Cairo. Skeuomorphic on purpose
// (DESIGN.md, "Deck keys"): the label is the memo list's cassette label (cream card, an accent band and a blue rule)
// and keeps its colours in both themes, as the LCD's glass does; the deck it sits in is CSS (.cassette-well).
// While recording the REC lamp lights in the LCD's red, the tape winds from the left reel to the right and the hubs
// turn; while playing the hubs turn too. Reduce motion stops the hubs. It is a picture only: the time, the Record
// key and the list say the same in words, and high contrast leaves it out.

/// A cassette in a deck: its label names the memo; the reels show how much of the tape has run.
public class Cassette : Gtk.DrawingArea {
    /// The label's first line (the memo's name) and second (when it was made, or "recording").
    public string title { get; set; default = ""; }
    public string subtitle { get; set; default = ""; }
    /// Recording: the REC lamp is lit.
    public bool live { get; set; }
    /// The hubs turn (recording or playing).
    public bool turning { get; set; }
    /// How much of the tape has run from the left reel to the right, 0 to 1.
    public double run { get; set; }

    private double angle;
    private Gdk.RGBA accent;
    private uint tick;
    private int64 last_frame;

    // the paper's and the plastic's own colours, fixed like the LCD's glass
    private const double[] PAPER_TOP = { 0.984, 0.969, 0.918 };
    private const double[] PAPER_FOOT = { 0.941, 0.914, 0.831 };
    private const double[] INK = { 0.165, 0.157, 0.137 };
    private const double[] INK_MUTED = { 0.404, 0.373, 0.302 };
    private const double[] RULE = { 0.235, 0.392, 0.667, 0.45 };
    private const double[] TAPE = { 0.231, 0.165, 0.125 };
    private const double[] LCD_RED = { 0.941, 0.125, 0.157 };

    public Cassette () {
        Object (accessible_role: Gtk.AccessibleRole.PRESENTATION);
        add_css_class ("cassette-well");
        accent = accent_colour ();
        content_width = 216;
        content_height = 172;
        hexpand = true;
        set_draw_func (draw);
        foreach (var p in new string[] { "title", "subtitle", "live", "run" }) notify[p].connect (() => queue_draw ());
        notify["turning"].connect (turn);
        var s = Gtk.Settings.get_default ();
        if (s != null) s.notify["gtk-enable-animations"].connect (turn);
    }

    private static bool animations () {
        var s = Gtk.Settings.get_default ();
        return s == null || s.gtk_enable_animations;
    }

    /// The hubs turn while turning and animations are on; otherwise no frames are asked for.
    private void turn () {
        bool on = turning && animations ();
        if (on && tick == 0) {
            last_frame = 0;
            tick = add_tick_callback ((w, clock) => {
                var now = clock.get_frame_time ();
                // a turn in 1.6 s, anticlockwise as the take-up reel winds
                if (last_frame != 0) angle = (angle - (now - last_frame) / 1000000.0 * 2 * Math.PI / 1.6) % (2 * Math.PI);
                last_frame = now;
                queue_draw ();
                return GLib.Source.CONTINUE;
            });
        } else if (!on && tick != 0) { remove_tick_callback (tick); tick = 0; }
    }

    public override void dispose () {
        if (tick != 0) { remove_tick_callback (tick); tick = 0; }
        var s = Gtk.Settings.get_default ();
        if (s != null) SignalHandler.disconnect_by_data (s, this);
        base.dispose ();
    }

    private static void rgb (Cairo.Context cr, double[] c, double a = 1) {
        cr.set_source_rgba (c[0], c[1], c[2], c.length > 3 ? c[3] : a);
    }

    private static void rounded (Cairo.Context cr, double x, double y, double w, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }

    private void text (Cairo.Context cr, string s, string font, double x, double y, double width, Pango.Alignment align) {
        var layout = Pango.cairo_create_layout (cr);
        layout.set_font_description (Pango.FontDescription.from_string (font));
        layout.set_text (s, -1);
        layout.set_width ((int) (width * Pango.SCALE));
        layout.set_ellipsize (Pango.EllipsizeMode.END);
        layout.set_alignment (align);
        cr.move_to (x, y);
        Pango.cairo_show_layout (cr, layout);
    }

    private static void screw (Cairo.Context cr, double x, double y) {
        var g = new Cairo.Pattern.radial (x - 1, y - 1, 0.3, x, y, 3.5);
        g.add_color_stop_rgb (0, 0.87, 0.87, 0.87);
        g.add_color_stop_rgb (0.5, 0.47, 0.47, 0.47);
        g.add_color_stop_rgb (1, 0.13, 0.13, 0.13);
        cr.set_source (g);
        cr.arc (x, y, 3.5, 0, 2 * Math.PI);
        cr.fill ();
        cr.set_source_rgb (0.07, 0.07, 0.07);
        cr.set_line_width (1);
        cr.move_to (x - 2.2, y - 1.4); cr.line_to (x + 2.2, y + 1.4);
        cr.stroke ();
    }

    // a reel: the wound tape, then a white hub with six teeth, turned by angle
    private void reel (Cairo.Context cr, double cx, double cy, double r) {
        rgb (cr, TAPE);
        cr.arc (cx, cy, r, 0, 2 * Math.PI);
        cr.fill ();
        cr.save ();
        cr.translate (cx, cy);
        cr.rotate (angle);
        var hub = new Cairo.Pattern.radial (-2, -2, 1, 0, 0, 11);
        hub.add_color_stop_rgb (0, 1, 1, 1);
        hub.add_color_stop_rgb (1, 0.80, 0.80, 0.84);
        cr.set_source (hub);
        cr.arc (0, 0, 11, 0, 2 * Math.PI);
        cr.fill ();
        cr.set_source_rgba (0, 0, 0, 0.45);
        cr.set_line_width (1);
        cr.arc (0, 0, 10.5, 0, 2 * Math.PI);
        cr.stroke ();
        cr.set_source_rgb (0.10, 0.10, 0.12);
        cr.arc (0, 0, 4.2, 0, 2 * Math.PI);
        cr.fill ();
        for (int i = 0; i < 6; i++) {
            cr.save ();
            cr.rotate (i * Math.PI / 3);
            cr.rectangle (-1, 3.6, 2, 2.6);
            cr.fill ();
            cr.restore ();
        }
        cr.restore ();
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
        var root = get_root () as Gtk.Widget;
        if (root != null && root.has_css_class ("high-contrast")) return;
        // drawn on a 216 × 172 grid, scaled to fit and centred
        double s = double.min (width / 216.0, height / 172.0);
        cr.translate ((width - 216 * s) / 2, (height - 172 * s) / 2);
        cr.scale (s, s);

        // the deck's own words above the tape: the REC lamp and the side, in the text's colour, dimmed
        var fg = get_color ();
        double lx = 10, ly = 13;
        if (live) {
            var glow = new Cairo.Pattern.radial (lx, ly, 0, lx, ly, 9);
            glow.add_color_stop_rgba (0, LCD_RED[0], LCD_RED[1], LCD_RED[2], 0.6);
            glow.add_color_stop_rgba (1, LCD_RED[0], LCD_RED[1], LCD_RED[2], 0);
            cr.set_source (glow);
            cr.arc (lx, ly, 9, 0, 2 * Math.PI);
            cr.fill ();
            rgb (cr, LCD_RED);
        } else cr.set_source_rgb (0.23, 0.10, 0.12);
        cr.arc (lx, ly, 4, 0, 2 * Math.PI);
        cr.fill ();
        if (live) rgb (cr, LCD_RED); else cr.set_source_rgba (fg.red, fg.green, fg.blue, 0.6);
        text (cr, "REC", "DejaVu Sans Mono Bold 7.5", 19, ly - 6, 60, Pango.Alignment.LEFT);
        cr.set_source_rgba (fg.red, fg.green, fg.blue, 0.6);
        text (cr, "SIDE A", "DejaVu Sans Mono Bold 7.5", 120, ly - 6, 90, Pango.Alignment.RIGHT);

        // the shell: smoky plastic, a rim and four screws
        double x = 0, y = 26, w = 216, h = 140;
        cr.set_source_rgba (0, 0, 0, 0.45);
        rounded (cr, x + 1, y + 3, w - 2, h, 7);
        cr.fill ();
        var shell = new Cairo.Pattern.linear (0, y, 0, y + h);
        shell.add_color_stop_rgb (0, 0.204, 0.204, 0.227);
        shell.add_color_stop_rgb (1, 0.102, 0.102, 0.118);
        cr.set_source (shell);
        rounded (cr, x, y, w, h, 7);
        cr.fill ();
        cr.set_source_rgba (1, 1, 1, 0.16);
        cr.set_line_width (1);
        rounded (cr, x + 0.5, y + 0.5, w - 1, h - 1, 6.5);
        cr.stroke ();
        screw (cr, x + 7.5, y + 7.5); screw (cr, x + w - 7.5, y + 7.5);
        screw (cr, x + 7.5, y + h - 7.5); screw (cr, x + w - 7.5, y + h - 7.5);

        // the label: cream paper with the accent band and a blue rule across the top, as in the memo list
        double px = x + 9, py = y + 8, pw = w - 18, ph = 92;
        var paper = new Cairo.Pattern.linear (0, py, 0, py + ph);
        paper.add_color_stop_rgb (0, PAPER_TOP[0], PAPER_TOP[1], PAPER_TOP[2]);
        paper.add_color_stop_rgb (1, PAPER_FOOT[0], PAPER_FOOT[1], PAPER_FOOT[2]);
        cr.set_source (paper);
        rounded (cr, px, py, pw, ph, 3);
        cr.fill ();
        cr.set_source_rgba (accent.red, accent.green, accent.blue, 0.85);
        cr.rectangle (px, py, pw, 3);
        cr.fill ();
        rgb (cr, RULE);
        cr.rectangle (px, py + 6, pw, 1);
        cr.fill ();
        cr.set_source_rgb (accent.red, accent.green, accent.blue);
        text (cr, "A", "DejaVu Sans Mono Bold 10", px + 6, py + 9, 14, Pango.Alignment.LEFT);
        rgb (cr, INK);
        text (cr, title, "DejaVu Sans Mono Bold 8.5", px + 22, py + 10, pw - 30, Pango.Alignment.LEFT);
        rgb (cr, RULE);
        cr.rectangle (px + 22, py + 25, pw - 30, 1);
        cr.fill ();
        rgb (cr, INK_MUTED);
        text (cr, subtitle, "DejaVu Sans Mono 7.5", px + 22, py + ph - 16, pw - 70, Pango.Alignment.LEFT);
        text (cr, "C-60", "DejaVu Sans Mono 7.5", px + pw - 50, py + ph - 16, 42, Pango.Alignment.RIGHT);

        // the window onto the reels, with the tape between them
        double wx = x + 42, wy = y + 42, ww = w - 84, wh = 34;
        cr.save ();
        rounded (cr, wx, wy, ww, wh, wh / 2);
        cr.clip ();
        var smoke = new Cairo.Pattern.linear (0, wy, 0, wy + wh);
        smoke.add_color_stop_rgba (0, 0.157, 0.118, 0.102, 0.9);
        smoke.add_color_stop_rgba (1, 0.078, 0.063, 0.055, 0.95);
        cr.set_source (smoke);
        cr.paint ();
        rgb (cr, TAPE);
        cr.rectangle (wx + 20, wy + 23, ww - 40, 3);
        cr.fill ();
        double done = run.clamp (0, 1);
        reel (cr, wx + 22, wy + wh / 2, 30 - done * 14);
        reel (cr, wx + ww - 22, wy + wh / 2, 16 + done * 14);
        // the window's glass
        var glass = new Cairo.Pattern.linear (wx, wy, wx + ww * 0.35, wy + wh);
        glass.add_color_stop_rgba (0, 1, 1, 1, 0.22);
        glass.add_color_stop_rgba (1, 1, 1, 1, 0);
        cr.set_source (glass);
        cr.paint ();
        cr.restore ();
        cr.set_source_rgb (0.79, 0.76, 0.66);
        cr.set_line_width (2);
        rounded (cr, wx - 1, wy - 1, ww + 2, wh + 2, wh / 2 + 1);
        cr.stroke ();

        // the foot, where the tape meets the head: a trapezoid with two holes and the tape showing
        double fx = x + 40, fw = w - 80, fy = y + h - 30;
        cr.move_to (fx + fw * 0.1, fy);
        cr.line_to (fx + fw * 0.9, fy);
        cr.line_to (fx + fw, y + h);
        cr.line_to (fx, y + h);
        cr.close_path ();
        var foot = new Cairo.Pattern.linear (0, fy, 0, y + h);
        foot.add_color_stop_rgb (0, 0.149, 0.149, 0.169);
        foot.add_color_stop_rgb (1, 0.078, 0.078, 0.090);
        cr.set_source (foot);
        cr.fill ();
        cr.set_source_rgb (0.024, 0.024, 0.027);
        cr.arc (fx + fw * 0.22 + 4, y + h - 12, 4, 0, 2 * Math.PI);
        cr.fill ();
        cr.arc (fx + fw * 0.78 - 4, y + h - 12, 4, 0, 2 * Math.PI);
        cr.fill ();
        rgb (cr, TAPE);
        cr.rectangle (fx + fw * 0.3, y + h - 5, fw * 0.4, 5);
        cr.fill ();
    }

    // the person's accent, as the theme takes it from their settings (the label's band and the side's letter)
    private static Gdk.RGBA accent_colour () {
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        var c = Gdk.RGBA ();
        if (!c.parse (accent)) c.parse (Crimson.Theme.DEFAULT_ACCENT);
        return c;
    }
}
