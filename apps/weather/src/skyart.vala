// SPDX-License-Identifier: GPL-3.0-or-later
// A sky, painted rather than drawn as a line icon: a sun with its glow, a moon with its craters, clouds lit from
// above with a shadow under them, rain, snow, fog and lightning, rising past the pane's top right corner. Weather
// shows it in its window on the sky and Start on its Weather tile (shell/meson.build copies this file). The sky's
// colours behind it are CSS, the same in both (sky_css, "sky-…"); a glassy sheen and an inner shadow
// are painted over everything, as on a pane. Still: nothing moves. Places are shares of the tile's height, so the
// picture keeps its shape from a medium tile to a large one, smaller on the square ones beside the words.
namespace Weather {

/// The skies' colours for the places named by <selector> ("button.tile"), one rule for each of Conditions.sky_class's
/// names: darker at the top left, under the words.
public string sky_css (string selector) {
    string[] skies = {
        "clear-day", "#1C5AA6", "#3E8ED6",      "clear-night", "#0D1838", "#24305E",
        "cloudy-day", "#2C629C", "#7393B0",     "cloudy-night", "#17203D", "#39415E",
        "overcast-day", "#47505B", "#707A85",   "overcast-night", "#252A32", "#3C424C",
        "fog-day", "#50575E", "#737980",        "fog-night", "#292D32", "#464B51",
        "rain-day", "#1D3B57", "#3C6886",       "rain-night", "#0E1C2B", "#21374B",
        "snow-day", "#3A5672", "#6A86A2",       "snow-night", "#1B283A", "#384A60",
        "storm-day", "#2A1F3F", "#564066",      "storm-night", "#150E23", "#342744"
    };
    var css = new StringBuilder ();
    for (int i = 0; i + 2 < skies.length; i += 3)
        css.append_printf ("%s.sky-%s { background-image: linear-gradient(160deg, %s, %s); }\n", selector, skies[i], skies[i + 1], skies[i + 2]);
    return css.str;
}

/// A pane laid over a sky, in the manner of the desktop's own glass: a gloss <gloss> pixels deep with a hard edge, a
/// leaning reflection, a dark edge outside and a lit one inside. Its colour is glass_colour's; its corners and padding
/// are the caller's.
public string glass_css (string selector, int gloss) {
    return """%s { border: 1px solid rgba(0, 0, 0, 0.55); color: #FFFFFF;
        background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.08) %dpx, transparent %dpx),
            linear-gradient(123deg, transparent 20%%, rgba(255, 255, 255, 0.07) 38%%, transparent 38.3%%,
                transparent 66%%, rgba(255, 255, 255, 0.05) 80%%, transparent 94%%);
        box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.18), inset 0 1px rgba(255, 255, 255, 0.46), 0 3px 8px rgba(0, 0, 0, 0.30); }
    """.printf (selector, gloss, gloss + 1);
}

/// That pane's colour, from the taskbar's tint (as Crimson.Theme.taskbar_tint draws it) and opacity in per cent: never
/// under half opaque, and a coloured tint, lighter than the smoked glass, deeper and less clear, so the white words on
/// it keep 4.5:1 over the lightest sky.
public string glass_colour (int r, int g, int b, int opacity) {
    int solid = int.max (opacity, 50);
    if (Crimson.Theme.luminance (r / 255.0, g / 255.0, b / 255.0) > 0.05) {
        r = r * 5 / 8; g = g * 5 / 8; b = b * 5 / 8;
        solid = int.max (solid, 76);
    }
    var alpha = solid >= 100 ? "1" : "0.%02d".printf (solid);     // (%f would follow the locale: "0,60")
    return "rgba(%d, %d, %d, %s)".printf (r, g, b, alpha);
}

public class SkyArt : Gtk.DrawingArea {
    private Sky sky;
    private bool night;
    private bool mini;
    private bool bare;
    private int clear;

    /// The whole tile's sky; or, <mini>, a small picture of one hour's (the large tile's coming hours): the same
    /// things, centred in <size> pixels, without the glows, stars and pane, which want room.
    public SkyArt (int code, bool night, int mini = 0) {
        this.sky = Conditions.sky (code);
        this.night = night;
        this.mini = mini > 0;
        bare = Crimson.Theme.high_contrast_from_settings ();       // no gloss in high contrast
        if (this.mini) {
            set_content_width (mini);
            set_content_height (mini);
            halign = Gtk.Align.CENTER;
        } else {
            hexpand = vexpand = true;
        }
        can_target = false;
        set_draw_func (draw);
    }

    /// A sky with no pane of its own: the sheen and shadow are left to the glass it's shown behind.
    /// <clear> pixels at the right have something laid over them, so the sun and clouds stay to their left.
    public SkyArt.open (int code, bool night, int clear = 0) {
        this (code, night);
        bare = true;
        this.clear = clear;
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        if (!mini && !bare) words_shade (cr, w);
        // the unit: the tile's height on a wide tile; less on a square one, so the words keep their room; a large
        // tile's sky is bigger, above its coming hours
        double u = w >= 1.8 * h ? h : h > 120 ? h * 0.64 : h * 0.78;
        double cx = w - clear - 0.30 * u, cy = 0.28 * u;     // where the sky's main thing sits
        if (mini) {
            // the things span about 0.6 of the unit: fit them to the square
            u = double.min (w, h) / 0.62;
            cx = w / 2.0 + 0.03 * u;
            cy = h / 2.0 - 0.07 * u;
        }
        switch (sky) {
        case Sky.CLEAR:
            if (night) { stars (cr, w - clear, h); moon (cr, cx, cy + (mini ? 0.07 * u : 0), mini ? 0.26 * u : 0.20 * u); }
            else sun (cr, cx, cy + (mini ? 0.07 * u : 0), mini ? 0.25 * u : 0.19 * u);
            break;
        case Sky.FEW_CLOUDS:
        case Sky.PARTLY_CLOUDY:
            if (night) { stars (cr, w - clear, h); moon (cr, cx + 0.06 * u, cy - 0.06 * u, 0.15 * u); }
            else sun (cr, cx + 0.06 * u, cy - 0.06 * u, 0.15 * u);
            cloud (cr, cx - 0.10 * u, cy + 0.12 * u, 0.50 * u, Shade.WHITE);
            break;
        case Sky.OVERCAST:
            cloud (cr, cx + 0.12 * u, cy - 0.04 * u, 0.42 * u, Shade.GREY);
            cloud (cr, cx - 0.08 * u, cy + 0.10 * u, 0.56 * u, Shade.WHITE);
            break;
        case Sky.FOG:
            cloud (cr, cx, cy - 0.02 * u, 0.48 * u, Shade.GREY);
            fog (cr, w, h);
            break;
        case Sky.DRIZZLE:
        case Sky.RAIN:
        case Sky.SHOWERS:
            rain (cr, cx - 0.06 * u, cy + 0.20 * u, 0.40 * u, (sky == Sky.DRIZZLE ? 4 : 6) - (mini ? 2 : 0));
            cloud (cr, cx - 0.06 * u, cy + 0.02 * u, 0.56 * u, Shade.DARK);
            break;
        case Sky.FREEZING:
        case Sky.SNOW:
        case Sky.SNOW_SHOWERS:
            snow (cr, cx - 0.06 * u, cy + 0.22 * u, 0.40 * u);
            cloud (cr, cx - 0.06 * u, cy + 0.02 * u, 0.56 * u, Shade.WHITE);
            break;
        case Sky.STORM:
            bolt (cr, cx - 0.02 * u, cy + 0.18 * u, 0.30 * u);
            cloud (cr, cx - 0.06 * u, cy + 0.02 * u, 0.56 * u, Shade.STORM);
            break;
        default:
            break;
        }
        if (!mini && !bare) pane (cr, w, h);
    }

    // ── the sky's things ──

    /// The sun's glow, across the whole tile.
    private void paint_glow (Cairo.Context cr, double x, double y, double r) {
        var glow = new Cairo.Pattern.radial (x, y, r * 0.6, x, y, r * 3.4);
        glow.add_color_stop_rgba (0, 1.0, 0.86, 0.50, 0.55);
        glow.add_color_stop_rgba (0.35, 1.0, 0.78, 0.40, 0.18);
        glow.add_color_stop_rgba (1, 1.0, 0.78, 0.40, 0);
        cr.set_source (glow);
        cr.paint ();
    }

    /// A sun: a wide warm glow, a soft halo, then the disc, lit from the top left.
    private void sun (Cairo.Context cr, double x, double y, double r) {
        if (!mini) paint_glow (cr, x, y, r);
        var disc = new Cairo.Pattern.radial (x - r * 0.35, y - r * 0.35, r * 0.1, x, y, r);
        disc.add_color_stop_rgb (0, 1.0, 0.98, 0.86);
        disc.add_color_stop_rgb (0.55, 1.0, 0.82, 0.32);
        disc.add_color_stop_rgb (1, 0.96, 0.58, 0.12);
        cr.arc (x, y, r, 0, 2 * Math.PI);
        cr.set_source (disc);
        cr.fill ();
        // a rim of light where the disc meets the sky
        cr.arc (x, y, r - 0.5, 0, 2 * Math.PI);
        cr.set_source_rgba (1, 0.95, 0.75, 0.6);
        cr.set_line_width (1);
        cr.stroke ();
    }

    /// A moon: pale, shaded away from the light, with a few craters and a cool halo.
    private void moon (Cairo.Context cr, double x, double y, double r) {
        var halo = new Cairo.Pattern.radial (x, y, r, x, y, r * 2.6);
        halo.add_color_stop_rgba (0, 0.80, 0.86, 1.0, 0.28);
        halo.add_color_stop_rgba (1, 0.80, 0.86, 1.0, 0);
        cr.set_source (halo);
        if (!mini) cr.paint ();
        var disc = new Cairo.Pattern.radial (x - r * 0.4, y - r * 0.4, r * 0.1, x, y, r * 1.05);
        disc.add_color_stop_rgb (0, 0.99, 0.98, 0.93);
        disc.add_color_stop_rgb (0.7, 0.86, 0.85, 0.80);
        disc.add_color_stop_rgb (1, 0.66, 0.66, 0.66);
        cr.arc (x, y, r, 0, 2 * Math.PI);
        cr.set_source (disc);
        cr.fill ();
        double[] craters = { -0.30, 0.10, 0.22,   0.28, -0.25, 0.14,   0.18, 0.38, 0.10,   -0.05, -0.42, 0.08 };
        for (int i = 0; i + 2 < craters.length; i += 3) {
            double kx = x + craters[i] * r, ky = y + craters[i + 1] * r, kr = craters[i + 2] * r;
            var c = new Cairo.Pattern.radial (kx + kr * 0.3, ky + kr * 0.3, 0, kx, ky, kr);
            c.add_color_stop_rgba (0, 0.55, 0.55, 0.55, 0.15);
            c.add_color_stop_rgba (0.8, 0.50, 0.50, 0.50, 0.40);
            c.add_color_stop_rgba (1, 1, 1, 1, 0.25);
            cr.arc (kx, ky, kr, 0, 2 * Math.PI);
            cr.set_source (c);
            cr.fill ();
        }
    }

    /// A few stars, each a small point with a soft glow, below the moon and clear of the words.
    private void stars (Cairo.Context cr, int w, int h) {
        if (mini) return;
        double[] at = { 0.70, 0.92, 0.80, 0.78, 0.76, 0.58, 0.88, 0.64, 0.95, 0.46, 0.60, 0.12 };     // x, y as shares
        for (int i = 0; i + 1 < at.length; i += 2) {
            // on a large tile, only in its top half: the coming hours are below
            double x = at[i] * w, y = (h > 120 ? 0.04 + at[i + 1] * 0.5 : at[i + 1]) * h, r = i % 4 == 0 ? 3.0 : 2.2;
            var s = new Cairo.Pattern.radial (x, y, 0, x, y, r);
            s.add_color_stop_rgba (0, 1, 1, 1, 0.95);
            s.add_color_stop_rgba (0.3, 0.92, 0.95, 1, 0.6);
            s.add_color_stop_rgba (1, 0.92, 0.95, 1, 0);
            cr.arc (x, y, r, 0, 2 * Math.PI);
            cr.set_source (s);
            cr.fill ();
        }
    }

    private enum Shade { WHITE, GREY, DARK, STORM }

    /// A cloud <width> wide, its middle at x, y: puffs lit from above, a darker belly, a soft shadow beneath.
    private void cloud (Cairo.Context cr, double x, double y, double width, Shade shade) {
        double s = width / 2;
        // puffs: x, y, r as shares of half the width; flat along the bottom
        double[] puffs = { -0.62, 0.18, 0.34,   -0.22, -0.10, 0.52,   0.30, -0.02, 0.44,   0.68, 0.20, 0.30 };
        // the shadow, a little below
        cr.save ();
        cr.translate (0, s * 0.14);
        cloud_path (cr, x, y, s, puffs);
        cr.set_source_rgba (0, 0, 0.08, shade == Shade.WHITE ? 0.16 : 0.24);
        cr.fill ();
        cr.restore ();
        double top_r, top_g, top_b, bot_r, bot_g, bot_b;
        switch (shade) {
        case Shade.GREY:  top_r = 0.90; top_g = 0.92; top_b = 0.95; bot_r = 0.64; bot_g = 0.68; bot_b = 0.74; break;
        case Shade.DARK:  top_r = 0.74; top_g = 0.78; top_b = 0.84; bot_r = 0.40; bot_g = 0.45; bot_b = 0.53; break;
        case Shade.STORM: top_r = 0.62; top_g = 0.60; top_b = 0.70; bot_r = 0.28; bot_g = 0.25; bot_b = 0.36; break;
        default:          top_r = 1.00; top_g = 1.00; top_b = 1.00; bot_r = 0.80; bot_g = 0.85; bot_b = 0.92; break;
        }
        cloud_path (cr, x, y, s, puffs);
        var body = new Cairo.Pattern.linear (0, y - s * 0.62, 0, y + s * 0.54);
        body.add_color_stop_rgb (0, top_r, top_g, top_b);
        body.add_color_stop_rgb (1, bot_r, bot_g, bot_b);
        cr.set_source (body);
        cr.fill ();
        // light on each puff's top left
        for (int i = 0; i + 2 < puffs.length; i += 3) {
            double px = x + puffs[i] * s, py = y + puffs[i + 1] * s, pr = puffs[i + 2] * s;
            var hl = new Cairo.Pattern.radial (px - pr * 0.3, py - pr * 0.45, 0, px - pr * 0.3, py - pr * 0.45, pr * 0.9);
            hl.add_color_stop_rgba (0, 1, 1, 1, shade == Shade.STORM ? 0.22 : 0.45);
            hl.add_color_stop_rgba (1, 1, 1, 1, 0);
            cr.save ();
            cloud_path (cr, x, y, s, puffs);
            cr.clip ();
            cr.arc (px, py, pr, 0, 2 * Math.PI);
            cr.set_source (hl);
            cr.fill ();
            cr.restore ();
        }
    }

    private void cloud_path (Cairo.Context cr, double x, double y, double s, double[] puffs) {
        cr.new_path ();
        for (int i = 0; i + 2 < puffs.length; i += 3) {
            cr.new_sub_path ();
            cr.arc (x + puffs[i] * s, y + puffs[i + 1] * s, puffs[i + 2] * s, 0, 2 * Math.PI);
        }
        // a flat base joining the puffs
        cr.new_sub_path ();
        double l = x - 0.62 * s, r = x + 0.68 * s, top = y + 0.05 * s, bottom = y + 0.50 * s;
        cr.move_to (l, top);
        cr.line_to (r, top);
        cr.line_to (r, bottom);
        cr.line_to (l, bottom);
        cr.close_path ();
    }

    /// Rain: slanted drops, glassy, clearer at their tails.
    private void rain (Cairo.Context cr, double x, double y, double width, int drops) {
        for (int i = 0; i < drops; i++) {
            double dx = x - width / 2 + width * (i + 0.5) / drops;
            double dy = y + (i % 2 == 0 ? 0.0 : width * 0.16);
            double len = width * 0.30;
            var g = new Cairo.Pattern.linear (dx, dy, dx - len * 0.35, dy + len);
            g.add_color_stop_rgba (0, 0.78, 0.90, 1.0, 0);
            g.add_color_stop_rgba (1, 0.86, 0.95, 1.0, 0.95);
            cr.move_to (dx, dy);
            cr.line_to (dx - len * 0.35, dy + len);
            cr.set_line_width (mini ? 1.3 : 2.2);
            cr.set_line_cap (Cairo.LineCap.ROUND);
            cr.set_source (g);
            cr.stroke ();
        }
    }

    /// Snow: soft round flakes, bright in the middle.
    private void snow (Cairo.Context cr, double x, double y, double width) {
        double[] at = { -0.40, 0.05, 2.6,   -0.12, 0.30, 3.0,   0.15, 0.08, 2.4,   0.40, 0.32, 2.8,   -0.28, 0.52, 2.2,   0.05, 0.58, 2.6 };
        for (int i = 0; i + 2 < at.length; i += 3) {
            double fx = x + at[i] * width, fy = y + at[i + 1] * width, r = at[i + 2] * width / 40;
            var f = new Cairo.Pattern.radial (fx, fy, 0, fx, fy, r);
            f.add_color_stop_rgba (0, 1, 1, 1, 1);
            f.add_color_stop_rgba (0.6, 0.95, 0.98, 1, 0.85);
            f.add_color_stop_rgba (1, 0.90, 0.95, 1, 0);
            cr.arc (fx, fy, r, 0, 2 * Math.PI);
            cr.set_source (f);
            cr.fill ();
        }
    }

    /// Fog: soft bands of mist across the bottom of the tile.
    private void fog (Cairo.Context cr, int w, int h) {
        for (int i = 0; i < 3; i++) {
            double y = h * (0.52 + i * 0.16), band = h * 0.10;
            var g = new Cairo.Pattern.linear (0, y - band, 0, y + band);
            g.add_color_stop_rgba (0, 1, 1, 1, 0);
            g.add_color_stop_rgba (0.5, 1, 1, 1, 0.20 - i * 0.04);
            g.add_color_stop_rgba (1, 1, 1, 1, 0);
            // faded in from the left, so a band has no edge
            double from = w * (0.30 - i * 0.08);
            var fade = new Cairo.Pattern.linear (from, 0, from + w * 0.35, 0);
            fade.add_color_stop_rgba (0, 0, 0, 0, 0);
            fade.add_color_stop_rgba (1, 0, 0, 0, 1);
            cr.save ();
            cr.rectangle (from, y - band, w - from, band * 2);
            cr.clip ();
            cr.set_source (g);
            cr.mask (fade);
            cr.restore ();
        }
    }

    /// Lightning: a bolt in hot yellow with a glow, under the cloud.
    private void bolt (Cairo.Context cr, double x, double y, double size) {
        var glow = new Cairo.Pattern.radial (x, y + size * 0.4, 0, x, y + size * 0.4, size * 1.2);
        glow.add_color_stop_rgba (0, 1.0, 0.90, 0.50, 0.45);
        glow.add_color_stop_rgba (1, 1.0, 0.90, 0.50, 0);
        cr.set_source (glow);
        if (!mini) cr.paint ();
        cr.move_to (x + size * 0.10, y);
        cr.line_to (x - size * 0.22, y + size * 0.52);
        cr.line_to (x + size * 0.02, y + size * 0.52);
        cr.line_to (x - size * 0.12, y + size * 1.0);
        cr.line_to (x + size * 0.30, y + size * 0.38);
        cr.line_to (x + size * 0.06, y + size * 0.38);
        cr.line_to (x + size * 0.24, y);
        cr.close_path ();
        var fill = new Cairo.Pattern.linear (x, y, x, y + size);
        fill.add_color_stop_rgb (0, 1.0, 0.97, 0.72);
        fill.add_color_stop_rgb (1, 1.0, 0.76, 0.18);
        cr.set_source (fill);
        cr.fill_preserve ();
        cr.set_source_rgba (0.85, 0.50, 0.05, 0.7);
        cr.set_line_width (1);
        cr.stroke ();
    }

    /// Shade at the left, behind the sky's things and under the words.
    private void words_shade (Cairo.Context cr, int w) {
        var shade = new Cairo.Pattern.linear (0, 0, w, 0);
        shade.add_color_stop_rgba (0, 0, 0, 0, 0.32);
        shade.add_color_stop_rgba (0.6, 0, 0, 0, 0.20);
        shade.add_color_stop_rgba (1, 0, 0, 0, 0);
        cr.set_source (shade);
        cr.paint ();
    }

    /// A reflection leaning to the right across the pane, between two shares of its width: brightest at its right edge
    /// and cut off there (<hard>), or soft on both sides.
    private void streak (Cairo.Context cr, int w, int h, double from, double to, double light, bool hard) {
        double lean = 0.65;                           // how far a line runs left for each pixel down
        double span = w + h * lean, x0 = from * span, x1 = to * span;
        // across the streak: the gradient's line stands square to it
        double nx = 1 / Math.sqrt (1 + lean * lean), ny = lean * nx;
        var g = new Cairo.Pattern.linear (x0 * nx * nx, x0 * nx * ny, x1 * nx * nx, x1 * nx * ny);
        g.add_color_stop_rgba (0, 1, 1, 1, 0);
        g.add_color_stop_rgba (hard ? 1 : 0.5, 1, 1, 1, light);
        if (!hard) g.add_color_stop_rgba (1, 1, 1, 1, 0);
        cr.move_to (x0, 0);
        cr.line_to (x1, 0);
        cr.line_to (x1 - h * lean, h);
        cr.line_to (x0 - h * lean, h);
        cr.close_path ();
        cr.set_source (g);
        cr.fill ();
    }

    /// The pane over it all: two reflections leaning across it (one with a hard
    /// edge, as on Weather's own window), a sheen across the top half and shadow along the bottom.
    private void pane (Cairo.Context cr, int w, int h) {
        streak (cr, w, h, 0.10, 0.36, 0.13, true);
        streak (cr, w, h, 0.56, 0.86, 0.08, false);
        var sheen = new Cairo.Pattern.linear (0, 0, 0, h * 0.5);
        sheen.add_color_stop_rgba (0, 1, 1, 1, 0.16);
        sheen.add_color_stop_rgba (1, 1, 1, 1, 0);
        cr.rectangle (0, 0, w, h * 0.5);
        cr.set_source (sheen);
        cr.fill ();
        var foot = new Cairo.Pattern.linear (0, h * 0.7, 0, h);
        foot.add_color_stop_rgba (0, 0, 0, 0, 0);
        foot.add_color_stop_rgba (1, 0, 0, 0, 0.22);
        cr.rectangle (0, h * 0.7, w, h * 0.3);
        cr.set_source (foot);
        cr.fill ();
    }
}

}
