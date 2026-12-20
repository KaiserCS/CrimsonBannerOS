// SPDX-License-Identifier: GPL-3.0-or-later
// Stationary Start tiles. The nameplate takes one or two lines, then the
// illustration fits the space left above it. Only the enclosing button acts.
namespace Shell {

internal class StationaryTile : TilePainter {
    private bool mini;
    private bool wide;
    private bool large;
    private const string[] DRAWN = { "settings", "terminal", "calculator", "online", "clock", "software", "unpack",
                                     "paint", "messenger", "video" };

    public static Gtk.Widget build (Session.App? app, string name, Session.TileSize size, int unit) {
        string id = app != null ? app.builtin : "";
        var column = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        column.can_target = false;
        var well = new Gtk.Overlay ();
        well.vexpand = true;
        var face = new Gtk.DrawingArea ();
        face.set_draw_func ((area, cr, width, height) => {
            if (width < 1 || height < 1) return;
            var root = area.get_root () as Gtk.Widget;
            var art = new StationaryTile (cr, size);
            art.draw (id, width, height, root != null && root.has_css_class ("high-contrast"));
        });
        well.child = face;
        if (!(id in DRAWN)) {
            // Preserve the installed artwork for other programs and disabled previews.
            int px = size == Session.TileSize.SMALL ? 36 : size == Session.TileSize.LARGE ? 120 : 54;
            var icon = Icons.glyph (app, px * unit / 44);
            icon.halign = icon.valign = Gtk.Align.CENTER;
            well.add_overlay (icon);
        }
        column.append (well);
        if (size != Session.TileSize.SMALL) {
            var plate = new Gtk.Label (name);
            plate.add_css_class ("tile-name");
            plate.wrap = true;
            plate.wrap_mode = Pango.WrapMode.WORD_CHAR;
            plate.justify = Gtk.Justification.CENTER;
            plate.lines = 2;
            plate.ellipsize = Pango.EllipsizeMode.END;
            plate.max_width_chars = 1;
            column.append (plate);
        }
        return column;
    }

    private StationaryTile (Cairo.Context cr, Session.TileSize size) {
        this.cr = cr;
        mini = size == Session.TileSize.SMALL;
        wide = size == Session.TileSize.WIDE;
        large = size == Session.TileSize.LARGE;
    }

    // A 100 by 78 drawing, extended on both sides for the wide key.
    private void draw (string id, int w, int h, bool contrast) {
        if (contrast) box (0, 0, w, h, 0);
        else {
            shade (0, 0, w, h, 0x515159, 0x121215);
            box (0, 0, w, 1, WHITE, 0.3);
            for (int i = 1; i < h; i += 2) box (0, i, w, 1, 0, 0.055);
            var light = new Cairo.Pattern.radial (w * 0.43, 0, 0, w * 0.43, 0, h * 1.1);
            light.add_color_stop_rgba (0, 1, 1, 1, 0.18);
            light.add_color_stop_rgba (1, 1, 1, 1, 0);
            cr.set_source (light);
            cr.paint ();
        }
        double scale = double.min (w / (wide ? 200.0 : 100.0), h / 78.0);
        cr.translate (w / 2.0, h / 2.0);
        cr.scale (scale, scale);
        cr.translate (-50, -39);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        switch (id) {
            case "clock": case "online": dial (id == "clock"); break;
            case "software": case "unpack": package (id == "software"); break;
            case "paint": palette (); break;
            case "video": film (); break;
            case "messenger": messages (); break;
            case "mahjongg": case "chess": cabinet (true); break;
            case "breaker": case "pong": case "gems": case "minefield": case "blocks": cabinet (false); break;
            case "settings": gears (); break;
            case "terminal": terminal (); break;
            case "calculator": calculator (); break;
        }
    }

    private void stroke (int color, double width, double opacity = 1) {
        ink (color, opacity);
        cr.set_line_width (width);
        cr.stroke ();
    }

    private void panel (double x, double y, double w, double h, double r, int top, int bottom) {
        cr.save ();
        Icons.rounded (cr, x, y + 1, w, h, r);
        stroke (0, 2.5, 0.7);
        Icons.rounded (cr, x, y, w, h, r);
        cr.clip ();
        shade (x, y, w, h, top, bottom);
        box (x, y, w, 1.3, WHITE, 0.48);
        box (x, y + h - 1.5, w, 1.5, 0, 0.35);
        cr.restore ();
    }

    private void rim (double x, double y, double r) {
        circle (x, y + 1, r + 1, 0, 0.7);
        cr.save ();
        cr.arc (x, y, r, 0, 2 * Math.PI);
        cr.clip ();
        chrome (x - r, y - r, 2 * r, 2 * r);
        cr.restore ();
    }

    private void gear (double x, double y, double r, int teeth, double phase, bool signal = false) {
        cr.save ();
        cr.translate (x, y);
        cr.scale (r / 30, r / 30);
        for (int i = 0; i < teeth * 4; i++) {
            double a = (i + phase) * Math.PI / (2 * teeth);
            double radius = i % 4 < 2 ? 30 : 24;
            cr.line_to (radius * Math.cos (a), radius * Math.sin (a));
        }
        cr.close_path ();
        ink (0, 0.8);
        cr.set_line_width (3);
        cr.stroke_preserve ();
        cr.save ();
        cr.clip ();
        shade (-30, -30, 60, 60, WHITE, 0x767782);
        box (-30, -30, 60, 29, WHITE, 0.24);
        cr.restore ();
        circle (0, 1, 19, WHITE, 0.65);
        circle (0, 0, 19, GLASS);
        circle (0, 1, 17, 0x46474F);
        if (!mini) for (int i = 0; i < 6; i++) {
            cr.rotate (Math.PI / 3);
            box (-2, 7, 4, 12, SILVER);
        }
        rim (0, 0, 10);
        circle (0, 0, 7, signal ? RED : GLASS);
        circle (-1, -2, 4, signal ? 0xFF4054 : 0x737581);
        cr.restore ();
    }

    private void gears () {
        if (wide) {
            gear (-23, 18, 32, 12, 0);
            gear (111, 57, 26, 10, 0);
            gear (145, 19, 32, 12, 1);
        }
        if (large || wide) gear (64, 82, 21, 8, 0);
        gear (36, 44, 31, 12, -0.5, true);
        gear (75, 21, 19, 8, -1.2);
    }

    private void terminal () {
        double x = wide ? -42 : 6, width = wide ? 184 : 88;
        panel (x, 4, width, 69, 7, 0xA4A2A0, 0x48464A);
        double glass = wide ? 138 : 76;
        panel (x + 6, 10, glass, 51, 6, 0x080703, 0x322013);
        cr.save ();
        Icons.rounded (cr, x + 7, 12, glass - 2, 48, 5);
        cr.clip ();
        for (int i = 13; i < 60; i += 3) box (x + 7, i, glass, 1, 0xFF9C33, 0.1);
        for (int i = 0; i < 2; i++) {
            cr.move_to (x + 20, 23);
            cr.line_to (x + 33, 35);
            cr.line_to (x + 20, 47);
            cr.move_to (x + 42, 47);
            cr.line_to (x + 58, 47);
            if (i == 0) stroke (0xFF8100, 10, 0.28);
            else stroke (0xFFBE54, 5);
        }
        cr.move_to (x, 39);
        cr.curve_to (x + 20, 24, x + glass, 39, x + glass + 8, 20);
        cr.line_to (x + glass + 8, 10);
        cr.line_to (x, 10);
        ink (WHITE, 0.11);
        cr.fill ();
        cr.restore ();
        if (!mini) {
            for (int i = 0; i < 9; i++) box (x + 10 + i * 3, 65, 1.5, 4, INK);
            if (wide) {
                for (int i = 0; i < 6; i++) panel (110, 12 + i * 4, 23, 2, 1, 0, INK);
                rim (121, 49, 10);
                circle (121, 49, 7, INK);
                box (120, 43, 2, 5, WHITE);
            }
        }
        circle (x + width - 11, 67, 3, GLASS);
        circle (x + width - 11, 67, 2, 0xFF344A);
    }

    private void calculator () {
        int cols = wide ? 8 : 4;
        int step = wide ? 19 : 16;
        int x = 50 - cols * step / 2;
        panel (x - 5, 3, 110 - 2 * x, 71, 5, 0xD9DADE, 0x747581);
        panel (x, 8, cols * step, 18, 3, 0x19090A, 0x47161A);
        if (!mini) label ("0", 83 - x, 6, 15, 14, 0xFF654F, true, 1, true, "Monospace");
        else box (63, 13, 12, 7, 0xFF654F);
        string[] keys = { "7", "8", "9", "÷", "4", "5", "6", "×", "1", "2", "3", "−", "0", ".", "=", "+" };
        string[] more = { "MC", "MR", "M+", "M−", "(", ")", "%", "√", "π", "x²", "±", "1/x", "sin", "cos", "tan", "C" };
        for (int row = 0; row < 4; row++) for (int col = 0; col < cols; col++) {
            int dx = x + col * step, dy = 30 + row * 10;
            bool extra = col < cols - 4;
            int i = row * 4 + col % 4;
            bool equal = !extra && i == 14;
            bool dark = extra || col % 4 == 3;
            panel (dx, dy, step - 2, 8, 1.6, equal ? 0xFA4156 : dark ? 0x64656F : WHITE,
                   equal ? RED : dark ? INK : SILVER);
            if (!mini) label (extra ? more[i] : keys[i], dx, dy - 1, step - 2, extra ? 6 : 7,
                              dark || equal ? WHITE : INK, true, 1, true);
        }
    }
    // Clock and Online share a polished bezel. Neither illustration is a reading.
    private void dial (bool clock) {
        if (wide) {
            if (clock) {
                for (int side = -1; side <= 1; side += 2) gear (50 + side * 66, 42, 25, 12, 0);
            } else {
                for (int i = 0; i < 3; i++) {
                    cr.save ();
                    cr.translate (50, 39);
                    cr.rotate ((i - 1) * 0.24);
                    cr.scale (1, 0.24);
                    cr.arc (0, 0, 89, 0, 2 * Math.PI);
                    stroke (SILVER, 2, 0.6);
                    cr.restore ();
                }
                circle (-24, 11, 4, RED);
                circle (120, 28, 3, WHITE);
            }
        }
        rim (50, 39, 36);
        circle (50, 39, 32, GLASS);
        cr.save ();
        cr.translate (50, 39);
        cr.arc (0, 0, 30, 0, 2 * Math.PI);
        cr.clip ();
        if (clock) {
            shade (-30, -30, 60, 60, 0xCBCBD0, WHITE);
            for (int i = 0; i < 60; i++) {
                if (i % 5 == 0) box (-1.2, -29, 2.4, 6, INK);
                else if (!mini) box (-0.4, -29, 0.8, 2, INK);
                cr.rotate (Math.PI / 30);
            }
            cr.move_to (-13, -8);
            cr.line_to (0, 0);
            stroke (INK, 4);
            cr.move_to (0, 0);
            cr.line_to (18, -10);
            stroke (INK, 3);
            cr.move_to (-7, 23);
            cr.line_to (2, -7);
            stroke (RED, 1.5);
            circle (0, 0, 3, RED);
        } else {
            shade (-30, -30, 60, 60, 0x78D6EE, 0x0B396B);
            for (int i = -1; i <= 1; i++) {
                cr.save ();
                cr.translate (0, i * 16);
                cr.scale (1, 0.28);
                cr.arc (0, 0, 30, 0, 2 * Math.PI);
                stroke (WHITE, 2, 0.65);
                cr.restore ();
            }
            cr.save ();
            cr.scale (0.51, 1);
            cr.arc (0, 0, 30, 0, 2 * Math.PI);
            stroke (WHITE, 1.5, 0.8);
            cr.restore ();
            cr.rotate (Math.PI / 4.8);
            for (int i = 0; i < 2; i++) {
                cr.move_to (0, -28);
                cr.line_to (7, 0);
                cr.line_to (-7, 0);
                cr.close_path ();
                ink (i == 0 ? 0xF41C3E : WHITE);
                cr.fill_preserve ();
                stroke (INK, 1);
                cr.rotate (Math.PI);
            }
            rim (0, 0, 3);
        }
        circle (-10, -48, 46, WHITE, 0.21);
        cr.restore ();
    }

    private void package (bool bag) {
        if (wide) {
            for (int side = -1; side <= 1; side += 2) {
                cr.save ();
                cr.translate (50 + side * 52, 44);
                cr.rotate (side * 0.18);
                if (bag) {
                    panel (-21, -20, 42, 42, 8, WHITE, SILVER);
                    Icons.star (cr, -16, -16, 32);
                    ink (RED);
                    cr.fill ();
                } else {
                    panel (-24, -26, 48, 52, 1, PAPER, 0xC6BCAC);
                    for (int i = 0; i < 5; i++) box (-17, -17 + i * 6, 32, 2, INK, 0.5);
                }
                cr.restore ();
            }
        }
        if (bag) {
            cr.move_to (33, 27);
            cr.curve_to (33, -2, 67, -2, 67, 27);
            stroke (GLASS, 7);
            cr.move_to (33, 27);
            cr.curve_to (33, -2, 67, -2, 67, 27);
            stroke (PAPER, 3.5);
            panel (16, 23, 68, 49, 4, 0xFB4059, 0x8D001F);
            box (17, 25, 66, 9, WHITE, 0.12);
            for (int i = 0; i < 2; i++) {
                rim (33 + i * 34, 29, 3);
                circle (33 + i * 34, 29, 1.6, INK);
            }
            Icons.star (cr, 31, 31, 38);
            ink (PAPER);
            cr.fill ();
        } else {
            panel (13, 25, 74, 45, 2, 0xD7AE74, 0xA46F3D);
            panel (9, 14, 82, 16, 2, 0xFFE0A3, 0xBC8A50);
            box (42, 14, 16, 56, PAPER, 0.31);
            panel (39, 24, 22, 20, 2, WHITE, 0x83858A);
            panel (43, 28, 14, 12, 1, INK, 0x75767F);
            box (45, 31, 10, 5, RED);
            if (!mini) {
                box (18, 48, 22, 16, PAPER);
                for (int i = 0; i < 3; i++) box (21, 51 + i * 4, 14 - 2 * i, 1.5, INK);
            }
        }
    }

    private void messages () {
        double shift = wide ? 26 : 0;
        cr.move_to (20 - shift, 40);
        cr.line_to (16 - shift, 57);
        cr.line_to (37 - shift, 40);
        ink (SILVER);
        cr.fill ();
        panel (5 - shift, 6, 62 + shift, 37, 8, WHITE, SILVER);
        for (int i = 0; i < 3; i++) circle (21 - shift + i * 14, 23, 4, 0x53535C);
        cr.move_to (65 + shift, 60);
        cr.line_to (83 + shift, 74);
        cr.line_to (80 + shift, 60);
        ink (RED);
        cr.fill ();
        panel (32, 30, 62 + shift, 34, 8, 0xFF4A61, RED);
        if (!mini) {
            box (42, 41, 41 + shift, 3, WHITE, 0.96);
            box (42, 50, 26 + shift, 3, WHITE, 0.86);
        }
    }

    private void film () {
        int edge = wide ? -42 : 5;
        panel (edge, 6, 100 - 2 * edge, 65, 3, 0x44434B, GLASS);
        for (int i = edge + 4; i < 94 - edge; i += 10) {
            box (i, 10, 6, 5, PAPER);
            box (i, 62, 6, 5, PAPER);
        }
        panel (12, 18, 76, 41, 2, 0x525463, 0x17171B);
        if (wide) {
            panel (edge + 3, 18, 46, 41, 2, 0x555761, INK);
            panel (93, 18, 46, 41, 2, 0x555761, INK);
        }
        circle (50, 39, 18, RED);
        cr.move_to (44, 28);
        cr.line_to (61, 39);
        cr.line_to (44, 50);
        ink (WHITE);
        cr.fill ();
    }

    // A recessed cabinet around the game's own pieces.
    private void cabinet (bool board) {
        int edge = wide ? -43 : 4;
        panel (edge, 4, 100 - 2 * edge, 69, 6, board ? 0xA16C40 : 0x878894, board ? 0x532B1B : INK);
        panel (edge + 4, 8, 92 - 2 * edge, 61, 4, 0x09090C, board ? 0x25503D : 0x292635);
        if (wide) for (int i = 0; i < 5; i++) {
            panel (-29, 23 + i * 7, 21, 3, 1, GLASS, INK);
            panel (108, 23 + i * 7, 21, 3, 1, GLASS, INK);
        }
    }

    private void palette () {
        if (wide) {
            int[] colors = { 0xDC1C32, 0xF5B429, 0x30A686, 0x288AE7 };
            for (int i = 0; i < 4; i++) {
                int x = i < 2 ? -37 + 22 * i : 100 + 22 * (i - 2);
                panel (x, 21, 17, 44, 3, WHITE, SILVER);
                box (x, 31, 17, 17, colors[i]);
                panel (x + 3, 13, 11, 8, 1, SILVER, INK);
            }
        }
        cr.save ();
        cr.move_to (85, 33);
        cr.curve_to (80, -9, 4, 1, 7, 43);
        cr.curve_to (8, 70, 46, 81, 52, 69);
        cr.curve_to (56, 47, 86, 62, 85, 33);
        cr.close_path ();
        cr.new_sub_path ();
        cr.arc_negative (34, 48, 7, 2 * Math.PI, 0);
        ink (0x462714);
        cr.set_line_width (3);
        cr.stroke_preserve ();
        cr.clip ();
        shade (5, 5, 82, 70, 0xF9D794, 0xBC733A);
        for (int i = 0; i < 12; i++) box (5, 6 * i, 82, 1, 0x874814, 0.15);
        cr.restore ();
        int[] dabs = { 0x075FC2, 0x00A179, 0xEE1734, 0xFFBB05 };
        for (int i = 0; i < 4; i++) {
            double x = 21 + i * 15, y = i == 0 ? 33 : i == 1 ? 20 : i == 2 ? 18 : 28;
            circle (x, y + 1, 7, 0, 0.42);
            circle (x, y, 7, dabs[i]);
            circle (x - 2, y - 2, 2, WHITE, 0.68);
        }
        cr.save ();
        cr.translate (67, 39);
        cr.rotate (-0.87);
        panel (-13, -3, 55, 6, 3, 0xB95A29, 0x4B2414);
        panel (-22, -4, 14, 8, 1, WHITE, 0x676874);
        cr.move_to (-22, -4);
        cr.curve_to (-31, -8, -32, 1, -43, 2);
        cr.curve_to (-35, 6, -26, 8, -22, 4);
        ink (RED);
        cr.fill ();
        cr.restore ();
    }
}

}
