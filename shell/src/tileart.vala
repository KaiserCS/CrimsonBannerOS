// SPDX-License-Identifier: GPL-3.0-or-later
// Start's small counterparts of the apps' own objects. These drawings don't handle
// input. The button supplies the accessible name and description, focus and menu.
namespace Shell {

internal abstract class TilePainter {
    protected Cairo.Context cr;
    protected const int INK = 0x25242A;
    protected const int PAPER = 0xFFF9E9;
    protected const int WHITE = 0xFFFFFF;
    protected const int RED = 0xAB102B;
    protected const int GLASS = 0x101014;
    protected const int SILVER = 0xC7C8CF;

    // Materials shared by the paper, metal and glass objects.
    protected void ink (int rgb, double alpha = 1) {
        cr.set_source_rgba ((rgb >> 16) / 255.0, ((rgb >> 8) & 255) / 255.0, (rgb & 255) / 255.0, alpha);
    }

    protected void box (double x, double y, double width, double height, int rgb, double alpha = 1) {
        ink (rgb, alpha);
        cr.rectangle (x, y, width, height);
        cr.fill ();
    }

    protected void circle (double x, double y, double r, int rgb, double alpha = 1) {
        ink (rgb, alpha);
        cr.arc (x, y, r, 0, 2 * Math.PI);
        cr.fill ();
    }

    protected void shade (double x, double y, double width, double height, int top, int bottom) {
        var g = new Cairo.Pattern.linear (0, y, 0, y + height);
        g.add_color_stop_rgb (0, (top >> 16) / 255.0, ((top >> 8) & 255) / 255.0, (top & 255) / 255.0);
        g.add_color_stop_rgb (1, (bottom >> 16) / 255.0, ((bottom >> 8) & 255) / 255.0, (bottom & 255) / 255.0);
        cr.set_source (g);
        cr.rectangle (x, y, width, height);
        cr.fill ();
    }

    protected void chrome (double x, double y, double width, double height) {
        shade (x, y, width, height, WHITE, 0x696971);
        box (x, y + height * 0.55, width, height * 0.25, 0, 0.22);
        box (x, y + height, width, 1, 0, 0.4);
    }

    protected void label (string text, double x, double y, double width, double px, int color,
                        bool bold = false, int lines = 1, bool center = false, string family = "Noto Sans",
                        int filename_height = 0) {
        if (text == "" || width <= 0) return;
        var layout = Pango.cairo_create_layout (cr);
        var font = new Pango.FontDescription ();
        font.set_family (family);
        font.set_absolute_size (px * Pango.SCALE);
        if (bold) font.set_weight (Pango.Weight.BOLD);
        layout.set_font_description (font);
        layout.set_single_paragraph_mode (true);
        layout.set_text (text, -1);
        layout.set_width ((int) (width * Pango.SCALE));
        // Fit filenames above the timestamp and keep their extension visible.
        layout.set_height (filename_height > 0 ? filename_height * Pango.SCALE : -lines);
        layout.set_wrap (Pango.WrapMode.WORD_CHAR);
        layout.set_ellipsize (filename_height > 0 ? Pango.EllipsizeMode.MIDDLE : Pango.EllipsizeMode.END);
        if (center) layout.set_alignment (Pango.Alignment.CENTER);
        ink (color);
        cr.move_to (x, y);
        Pango.cairo_show_layout (cr, layout);
    }

    // A passage as large as its place allows, from <most> pixels down to <least>, set in the middle of the height.
    // One that is still too long ends in an ellipsis.
    protected void passage (string text, double x, double y, double width, double height, double most, double least,
                            int color) {
        if (text == "") return;
        var layout = Pango.cairo_create_layout (cr);
        var font = new Pango.FontDescription ();
        font.set_family ("Noto Serif");
        layout.set_single_paragraph_mode (true);
        layout.set_text (text, -1);
        layout.set_width ((int) (width * Pango.SCALE));
        layout.set_wrap (Pango.WrapMode.WORD);
        layout.set_line_spacing (0.86f);     // the face's own leading would cost a small tile a line
        int tw = 0, th = 0;
        double px = most;
        while (true) {
            font.set_absolute_size (px * Pango.SCALE);
            layout.set_font_description (font);
            layout.get_pixel_size (out tw, out th);
            if ((tw <= width && th <= height) || px <= least) break;
            px = double.max (px - 0.5, least);
        }
        if (tw > width || th > height) {
            // Break a word only when even the smallest size can't keep it whole.
            layout.set_wrap (Pango.WrapMode.WORD_CHAR);
            int most_lines = layout.get_line_count ();
            layout.set_ellipsize (Pango.EllipsizeMode.END);
            // Pango's limit in pixels leaves the line spacing out, so count the lines.
            for (int lines = most_lines; lines > 0; lines--) {
                layout.set_height (-lines);
                layout.get_pixel_size (out tw, out th);
                if (th <= height) break;
            }
        }
        ink (color);
        cr.move_to (x, y + double.max (0, (height - th) / 2));
        Pango.cairo_show_layout (cr, layout);
    }
}

internal class TileArt : TilePainter {
    private Session.Live.Face f;
    private string id;
    private bool mini;
    private bool medium;
    private bool large;
    private int w;
    private int h;
    private Gdk.RGBA accent;
    public static Gtk.Widget build (Session.TileSize size, string id, string name, Session.Live.Face? face, bool photo) {
        var canvas = new Gtk.DrawingArea ();
        canvas.hexpand = canvas.vexpand = true;
        canvas.can_target = false;
        canvas.add_css_class ("tile-art");
        var content = face ?? new Session.Live.Face ("", id == "crimson-news" ? "" : name);
        canvas.set_draw_func ((area, cr, width, height) => {
            var art = new TileArt (cr, size, id, content, area.get_color (), width, height);
            var root = area.get_root () as Gtk.Widget;
            art.draw (photo, root != null && root.has_css_class ("high-contrast"));
        });
        return canvas;
    }

    // Design in logical pixels at the normal Start size. Full screen scales the
    // materials and the type together. A wide tile has its own horizontal layout.
    private TileArt (Cairo.Context cr, Session.TileSize size, string id, Session.Live.Face f,
                     Gdk.RGBA accent, int width, int height) {
        this.cr = cr;
        this.id = id;
        this.f = f;
        this.accent = accent;
        mini = size == Session.TileSize.SMALL;
        medium = size == Session.TileSize.MEDIUM;
        large = size == Session.TileSize.LARGE;
        w = mini ? 42 : medium ? 90 : 186;
        h = mini ? 42 : large ? 186 : 90;
        cr.scale ((double) width / w, (double) height / h);
    }

    private void draw (bool photo, bool contrast) {
        if (id == "crimson-news") { newspaper (contrast); return; }
        if (id == "crimson-quotes") { day_leaf (contrast); return; }
        if (id == "studio") { studio (contrast); return; }
        if (contrast && !mini) {
            // Keep real photographs and their captions. Other materials give
            // way to the same information in the desktop's high contrast inks.
            if (!photo && (id == "camera" || id == "imageviewer" || id == "screenshot")) {
                box (0, 0, w, h, 0);
                label (f.big, 4, h - 19, w - 8, 11, WHITE, true, 1, true);
            } else if (photo) {
                box (0, h - 36, w, 36, 0);
                label (f.kicker, 5, h - 34, w - 10, 11, WHITE, true);
                label (f.small, 5, h - 18, w - 10, 11, WHITE);
            } else {
                box (0, 0, w, h, 0);
                label (f.kicker, 6, 5, w - 12, 11, WHITE);
                label (f.big, 6, 22, w - 12, large ? 18 : 13, WHITE, true, large ? 3 : 2);
                label (f.small, 6, large ? 110 : 59, w - 12, large ? 15 : 11, WHITE, false, large ? 3 : 1);
                progress (6, h - 10, w - 12, 0xFFDD00);
            }
            return;
        }
        switch (id) {
            case "calendar": calendar (); break;
            case "files": folder (); break;
            case "writer": case "sheets": case "slides": document (); break;
            case "taskmgr": case "disks": meter (contrast); break;
            case "cdplayer": music (); break;
            case "voicememos": cassette (); break;
            case "recorder": slate (); break;
            case "camera": case "screenshot": case "imageviewer": frame (photo); break;
        }
    }

    // The crimson masthead and stacked sheets of News' icon. The smallest
    // edition keeps its engraved columns even when there are unread articles.
    private void newspaper (bool contrast) {
        int edge = mini ? 3 : medium ? 6 : 9;
        int bar = mini ? 14 : medium ? 20 : large ? 33 : 23;
        int width = w - 2 * edge;
        int type = contrast ? WHITE : INK;
        int spot = contrast ? 0xFFD700 : RED;
        int reverse = contrast ? 0 : WHITE;
        if (contrast) {
            box (0, 0, w, h, 0);
            box (0, 0, w, bar, spot);
        } else {
            shade (0, 0, w, h, 0xFFFDF6, 0xEDE4CB);
            shade (0, 0, w, bar, 0xCA1836, 0x880B21);
            box (0, 0, w, 1, WHITE, 0.36);
            for (int y = h - 4; y < h; y += 2) {
                box (0, y, w, 1, INK, 0.28);
                box (0, y + 1, w, 1, WHITE, 0.58);
            }
        }
        box (0, bar + 1, w, 1, spot);
        label ("News", edge, mini ? 0 : 1, width, mini ? 10 : medium ? 14 : large ? 22 : 16,
               reverse, true, 1, mini || medium, "Noto Serif");
        if (!mini && !medium && f.unread > 0)
            label ("%d unread".printf (f.unread), 91, large ? 9 : 5, 76, 11, reverse, true, 1, true);

        if (mini || f.unread == 0) {
            // A small print block and columns stand in for a front page.
            int top = bar + (mini ? 5 : 9);
            int bottom = h - (mini ? 7 : 10);
            if (!mini && f.big != "") {
                label (f.big, edge, top - 3, width, medium ? 10 : 15, type, true, 1, true, "Noto Serif");
                top += medium ? 17 : 24;
            }
            int col = width / 2 - 2;
            int step = mini ? 4 : large ? 8 : 5;
            int rows = (bottom - top) / step;
            int block = int.max (1, rows * 2 / 3);
            box (edge, top, col, block * step - 2, type, 0.46);
            for (int i = 0; i < rows; i++) {
                int y = top + i * step;
                if (i >= block) box (edge, y, col, 2, type, 0.55);
                box (w - edge - col, y, i % 3 == 2 ? col * 0.72 : col, 2, type, 0.55);
            }
            return;
        }

        int y = bar + (large ? 6 : 3);
        if (f.kicker != "") {
            label (f.kicker, edge, y, width, large ? 12 : 10, spot, true);
            y += large ? 19 : 14;
        }
        label (f.big, edge, y, width, medium ? 11 : large ? 16 : 11.5, type, true,
               large && f.small == "" ? 5 : 3, false, "Noto Serif");
        if (large && f.small != "") {
            box (edge, 129, width, 1, type, 0.45);
            label (f.small, edge, 133, width, 11, type, false, 3);
        }
    }

    // Daily Quotes' tear-off block: the day's leaf under a binding in the accent. The smallest has only the
    // quotation mark of the app's icon, and the largest adds the date and the work, as the window does.
    private void day_leaf (bool contrast) {
        int edge = mini ? 4 : medium ? 7 : 11;
        int band = mini ? 7 : large ? 14 : 9;
        int foot = h - (mini ? 3 : 5);
        int width = w - 2 * edge;
        int type = contrast ? WHITE : INK;
        int spot = contrast ? 0xFFD700 : RED;
        if (contrast) {
            box (0, 0, w, h, 0);
            box (0, band, w, 1, WHITE);
        } else {
            shade (0, 0, w, h, PAPER, 0xEFE6D0);
            // the leaves still to come
            for (int y = foot; y < h; y += 2) {
                box (0, y, w, 1, 0xA99F86);
                box (0, y + 1, w, 1, PAPER);
            }
            Gdk.cairo_set_source_rgba (cr, accent);
            cr.rectangle (0, 0, w, band);
            cr.fill ();
            box (0, 0, w, band / 2, WHITE, 0.16);
            box (0, band - 1, w, 1, 0, 0.35);
            box (0, band, w, 2, 0, 0.12);
        }
        if (mini) {
            label ("“", 0, 1, w, 44, spot, true, 1, true, "Noto Serif");
            return;
        }
        int top = band + 3;
        if (large) {
            var day = f.page ?? new DateTime.now_local ();
            label (day.format ("%-d"), edge, band + 1, 42, 28, spot, true, 1, false, "Noto Serif");
            label (day.format ("%A"), edge + 43, band + 5, width - 43, 13, type, true, 1, false, "Noto Serif");
            label (day.format ("%B %Y"), edge + 43, band + 22, width - 43, 10.5, type);
            box (edge, band + 42, width, 1, type);
            top = band + 47;
        }
        // Without a quotation to show, the app's name takes the leaf.
        int signed = foot - (f.kicker == "" ? 3 : large ? 37 : 18);
        passage (f.big, edge, top, width, signed - top - 2, large ? 20 : medium ? 13 : 17, medium ? 9.5 : 10, type);
        if (f.kicker == "") return;
        box (edge, signed, width, 1, type, 0.45);
        label (f.kicker, edge, signed + 2, width, medium ? 9 : large ? 12 : 11, spot, true);
        if (large) label (f.small, edge, signed + 19, width, 10.5, type, false, 1, false, "Noto Serif");
    }

    private void progress (int x, int y, int width, int color) {
        if (f.progress < 0) return;
        box (x, y, width, 4, 0x494951);
        box (x, y, width * f.progress.clamp (0, 1), 4, color);
        box (x, y, width, 1, WHITE, 0.22);
    }

    // The rings stand above the binding. Small shows today, the other sizes
    // turn to the page of the next event and keep its two agenda lines.
    private void calendar () {
        var date = mini ? new DateTime.now_local () : f.page;
        int band = mini ? 12 : large ? 33 : 23;
        shade (0, band, w, h - band, PAPER, 0xF1E9D5);
        for (int i = 1; i <= 5; i += 2) box (0, h - i, w, 1, 0xBDB297);
        Gdk.cairo_set_source_rgba (cr, accent);
        cr.rectangle (0, 0, w, band);
        cr.fill ();
        box (0, 0, w, band / 2, WHITE, 0.09);
        box (0, band - 2, w, 2, 0, 0.32);
        box (0, band, w, 2, 0, 0.10);
        int ring = mini ? 3 : medium ? 5 : 7;
        foreach (int x in new int[] { ring * 2, w - ring * 3 }) {
            circle (x + ring / 2.0, band * 0.52, ring * 0.78, 0x410A12);
            chrome (x, 0, ring, band * 0.56);
        }
        if (mini) {
            label (date.format ("%-d"), 0, 11, w, 19, INK, true, 1, true);
            return;
        }
        label (f.kicker, 3 * ring, large ? 5 : 3, w - 6 * ring, large ? 15 : medium ? 10 : 12, WHITE, true, 1, true);
        int x = 6, y = band + 5;
        if (!medium && date != null) {
            int split = large ? 79 : 48;
            label (date.format ("%-d"), 0, band + 1, split, large ? 32 : 24, RED, true, 1, true);
            label (date.format ("%b").up (), 0, band + (large ? 40 : 31), split, large ? 12 : 10, INK, true, 1, true);
            if (large) {
                label (date.format ("%A"), split, band + 13, w - split, 15, INK, true, 1, true);
                box (10, 93, w - 20, 1, 0xC9BFA9);
                x = 10; y = 99;
            } else {
                box (split, band + 6, 1, h - band - 16, 0xC9BFA9);
                x = split + 7;
            }
        }
        label (f.big, x, y, w - x - 5, large ? 15 : medium ? 11 : 12, INK, true, 2);
        label (f.small, x, y + (large ? 43 : 34), w - x - 5, large ? 12 : 10, 0x51493B, false, large ? 2 : 1);
    }

    // The porcelain folder from Files' icon, with the latest filename on the
    // cover. Leave the deck visible around the tab and tapered sides.
    private void folder () {
        int inset = mini ? 3 : large ? 10 : 5;
        int top = mini ? 5 : large ? 15 : 4;
        int drop = mini ? 5 : large ? 22 : 13;
        int tab = mini ? 16 : medium ? 37 : 61;
        int lip = mini ? 18 : large ? 75 : medium ? 31 : 34;
        int foot = h - (mini ? 4 : large ? 12 : 5);
        double r = mini ? 2 : large ? 8 : 4;
        double left = inset + 2, right = w - left;
        shade (0, 0, w, h, 0x43444B, 0x16161A);

        // The back has a sloping shoulder, with a fine highlight along its rim.
        cr.move_to (left, lip + 6);
        cr.line_to (left, top + r);
        cr.curve_to (left, top, left, top, left + r, top);
        cr.line_to (left + tab, top);
        cr.curve_to (left + tab + r, top, left + tab + drop - r, top + drop, left + tab + drop, top + drop);
        cr.line_to (right - r, top + drop);
        cr.curve_to (right, top + drop, right, top + drop, right, top + drop + r);
        cr.line_to (right, lip + 6);
        cr.close_path ();
        ink (0, 0.65);
        cr.set_line_width (2);
        cr.stroke_preserve ();
        cr.save ();
        cr.clip ();
        shade (left, top, right - left, lip + 6, 0xE7E8EF, 0x747580);
        box (left, top, tab + r, 1, WHITE);
        box (left + tab + drop, top + drop, right - left - tab - drop, 1, WHITE, 0.7);
        cr.restore ();
        if (!mini)
            label ("Files", left, top + (large ? 3 : 0), tab + r, large ? 15 : 11, INK, true, 1, true);

        // Two sheets set a little apart, shadowed where they go into the pocket.
        int edge = top + drop + (large ? 6 : mini ? 2 : 3);
        for (int i = 0; i < 2; i++) {
            double x = left + r * (1 + i);
            double y = edge + i * (large ? 9 : mini ? 2 : 4);
            double length = right - left - r * 3;
            box (x - 1, y - 1, length + 2, lip - y + 2, 0, 0.34);
            shade (x, y, length, lip - y + 2, i == 0 ? PAPER : WHITE, i == 0 ? 0xD1BD95 : 0xE7E2D8);
            box (x, y, length, 1, WHITE, 0.85);
        }
        if (large) {
            box (left + 24, edge + 15, 88, 2, 0xB4AFAB);
            box (left + 24, edge + 21, 65, 2, 0xC1BBB5);
        }
        for (int i = 1; i <= 4; i++) box (left, lip - i, right - left, i, 0, 0.08);

        // The cover flares out at its opening, with a rounded, bevelled foot.
        cr.move_to (inset + r, lip);
        cr.line_to (w - inset - r, lip);
        cr.curve_to (w - inset, lip, w - inset, lip, w - inset, lip + r);
        cr.line_to (right, foot - r);
        cr.curve_to (right, foot, right, foot, right - r, foot);
        cr.line_to (left + r, foot);
        cr.curve_to (left, foot, left, foot, left, foot - r);
        cr.line_to (inset, lip + r);
        cr.curve_to (inset, lip, inset, lip, inset + r, lip);
        cr.close_path ();
        ink (0, 0.65);
        cr.set_line_width (2);
        cr.stroke_preserve ();
        cr.save ();
        cr.clip ();
        shade (inset, lip, w - inset * 2, foot - lip, WHITE, 0xC5C6D0);
        box (inset, lip, w - inset * 2, (foot - lip) * 0.46, WHITE, 0.24);
        box (inset, foot - 2, w - inset * 2, 2, 0x83848D);
        box (inset, foot - 3, w - inset * 2, 1, WHITE, 0.6);
        cr.restore ();

        // Files' crimson enamel strip doubles as the index mark on the cover.
        int x = inset + (mini ? 5 : large ? 13 : 7);
        int y = lip + (large ? 10 : medium ? 4 : 5);
        int mark = mini ? 11 : large ? 41 : 21;
        int depth = large ? 7 : mini || medium ? 3 : 4;
        box (x - 1, y - 1, mark + 2, depth + 2, 0x670F1E);
        shade (x, y, mark, depth, 0xFF4962, 0xA70721);
        if (mini) return;

        int title = y + depth + (medium ? 1 : 2);
        int age = foot - (large ? 24 : 17);
        int size = large ? 16 : medium ? 10 : 14;
        label (f.kicker == "" ? "No recent files" : f.big, x, title, w - 2 * x, size,
               INK, true, 1, false, "Noto Sans", age - title);
        label (f.small, x, age, w - 2 * x, large ? 12 : 10, 0x41414A);
    }

    // Studio's three kinds of work tucked into one leather portfolio. The paper
    // accents follow Studio's launch cards. These are illustrations, not file previews.
    private void studio (bool contrast) {
        bool wide = w > h;
        cr.save ();
        double scale = w / 186.0;
        cr.scale (scale, scale);
        double height = h / scale;
        double lip = wide ? 55 : mini ? 131 : 124;
        if (contrast) box (0, 0, 186, height, 0);
        else {
            var light = new Cairo.Pattern.radial (86, 0, 3, 86, 0, 170);
            light.add_color_stop_rgb (0, 0.45, 0.19, 0.22);
            light.add_color_stop_rgb (1, 0.12, 0.035, 0.055);
            cr.set_source (light);
            cr.paint ();
            box (0, 0, 186, 2, WHITE, 0.14);
        }
        // Open the fan a little wider on a landscape tile.
        cr.save ();
        if (wide) cr.scale (1, 0.45);
        studio_page ("writer", wide ? 40 : 43, 37, -0.18);
        studio_page ("slides", wide ? 146 : 143, 37, 0.18);
        studio_page ("sheets", 93, 14, 0);
        cr.restore ();

        // A dipped pocket edge casts a short shadow across the papers.
        for (int i = 3; i >= 0; i--) {
            double edge = lip - i * 1.5;
            cr.move_to (0, edge);
            cr.curve_to (52, edge + 9, 134, edge + 9, 186, edge);
            cr.line_to (186, height); cr.line_to (0, height); cr.close_path ();
            if (i > 0 || contrast) ink (0, i > 0 ? 0.12 : 1);
            else {
                var leather = new Cairo.Pattern.linear (0, lip, 0, height);
                leather.add_color_stop_rgb (0, 0.86, 0.12, 0.23);
                leather.add_color_stop_rgb (0.32, 0.65, 0.045, 0.14);
                leather.add_color_stop_rgb (1, 0.37, 0.015, 0.075);
                cr.set_source (leather);
            }
            cr.fill ();
        }
        ink (WHITE, contrast ? 1 : 0.55);
        cr.set_line_width (mini ? 3 : 1.5);
        cr.move_to (0, lip + 1);
        cr.curve_to (52, lip + 10, 134, lip + 10, 186, lip + 1);
        cr.stroke ();
        if (!mini) {
            cr.set_dash ({ 4, 3 }, 0);
            cr.move_to (3, lip + 6);
            cr.curve_to (52, lip + 15, 134, lip + 15, 183, lip + 6);
            cr.stroke ();
        }
        cr.restore ();
        if (mini) return;
        int y = large ? 139 : wide ? 69 : 67;
        int px = large ? 19 : 13;
        label (f.big, 0, y + 1, w, px, 0x480411, true, 1, true);
        label (f.big, 0, y, w, px, WHITE, true, 1, true);
        if (large) label ("Writer  ·  Sheets  ·  Slides", 0, 165, w, 11, WHITE, false, 1, true);
    }

    private void studio_page (string app, double x, double y, double angle) {
        cr.save ();
        cr.translate (x, y);
        if (app == "sheets") cr.scale (0.88, 1);
        cr.rotate (angle);
        cr.translate (-36, 0);
        for (int i = 4; i > 0; i--) box (-i, 2 - i, 72 + 2 * i, 125, 0, 0.09);
        shade (0, 0, 72, 125, WHITE, 0xDAD9D6);
        box (0, 0, 72, 2, WHITE);
        if (app == "writer") {
            // Writer's manuscript, with a blue heading and shorter paragraph ends.
            box (7, 11, 34, 8, 0x3872C7);
            for (int i = 0; i < 7; i++)
                box (7, 29 + i * 9, i % 3 == 2 ? 25 : 55, mini ? 5 : 3, 0x747F90);
        } else if (app == "sheets") {
            // Sheets' active cell, column headers and row gutter.
            shade (0, 0, 72, 14, 0x46BA80, 0x228356);
            box (0, 14, 12, 110, 0xC3DED4);
            for (int col = 0; col < 4; col++) box (12 + col * 15, 14, 1.5, 110, 0x95AEAA);
            for (int row = 1; row < 9; row++) box (0, 14 + row * 13, 72, 1.5, 0x95AEAA);
            if (large) {
                for (int i = 0; i < 4; i++)
                    label ("ABCD".substring (i, 1), 12 + i * 15, 0, 15, 10, WHITE, true, 1, true);
            }
            box (27, 40, 17, 15, 0x218656);
            box (41, 52, 5, 5, 0x11633C);
        } else {
            // Slides' projection screen and three rising bars.
            chrome (0, 0, 72, 7);
            box (28, 15, 37, 5, 0xD9613A);
            for (int i = 0; i < 3; i++) {
                int bar = 17 + i * 11;
                shade (36 + i * 10, 70 - bar, 8, bar, i == 2 ? 0xFE9860 : 0xAEB8C5,
                       i == 2 ? 0xCF481B : 0x566477);
            }
            box (33, 72, 33, 2, 0x828386);
        }
        cr.restore ();
    }

    // A manuscript, a ledger and a projection screen. Only the filename and
    // recency come from the document. No document contents are opened here.
    private void document () {
        bool sheet = id == "sheets", slide = id == "slides";
        shade (0, 0, w, h, WHITE, 0xE9E9E7);
        int x = medium ? 6 : 11;
        int y;
        int foot;
        int title_size = large ? 17 : medium ? 11 : 14;
        int foot_width = w - x - 5;
        if (sheet) {
            int row = mini ? 7 : large ? 24 : 17;
            int gutter = mini ? 7 : medium ? 13 : 21;
            int col = (w - gutter) / (mini || medium ? 3 : 5);
            shade (0, 0, w, row, 0xEDF0F2, SILVER);
            box (0, row, gutter, h, 0xD6D9DF);
            for (int i = row; i < h; i += row) {
                box (0, i, w, 1, 0xB9BFC6);
                if (!mini) label ((i / row).to_string (), 0, i + 1, gutter, 9, 0x51555C, false, 1, true);
            }
            for (int i = gutter; i < w; i += col) box (i, 0, 1, h, 0xB9BFC6);
            box (gutter + 1, 1, col - 1, row - 1, RED);
            if (mini) return;
            for (int i = 0; i < (medium ? 3 : 5); i++)
                label ("ABCDE".substring (i, 1), gutter + i * col, large ? 4 : 1, col,
                       large ? 12 : 10, i == 0 ? WHITE : INK, true, 1, true);
            // Merge the cells behind the timestamp so rules don't cross the text.
            box (gutter + 1, row * 3 + 1, w - gutter - 1, row - 1, 0xF5F6F9);
            x = gutter + 5;
            box (gutter, row, w - gutter, row * 2, RED);
            box (gutter + 2, row + 2, w - gutter - 4, row * 2 - 4, WHITE);
            box (w - 6, row * 3 - 3, 6, 6, RED);
            y = row + 2;
            title_size = large ? 15 : 11;
            foot = 3 * row + (large ? 5 : 2);
            foot_width = w - x - 4;
        } else if (slide) {
            int rail = mini ? 4 : large ? 11 : 6;
            chrome (0, 0, w, rail);
            chrome (0, h - rail, w, rail);
            int length = mini ? 4 : large ? 11 : 6;
            for (int i = 0; i < 3; i++) {
                int height = length * (i + 2);
                int bottom = h - rail - (mini ? 5 : 8);
                shade (w - (4 - i) * (length + 2), bottom - height, length, height,
                       i == 2 ? 0xE73856 : SILVER, i == 2 ? RED : 0x6A6A73);
            }
            if (mini) return;
            y = large ? 52 : 21;
            foot = h - (large ? 42 : 29);
            foot_width = w - x - (large ? 56 : 33);
            if (!large) title_size = medium ? 11 : 12;
        } else {
            int fold = mini ? 10 : large ? 29 : 16;
            ink (0xB8B9C2);
            cr.move_to (w - fold, 0); cr.line_to (w - fold, fold); cr.line_to (w, fold); cr.fill ();
            ink (INK);
            cr.move_to (w - fold, 0); cr.line_to (w, 0); cr.line_to (w, fold); cr.fill ();
            box (x, mini ? 6 : large ? 36 : 18, mini ? 15 : 32, mini ? 3 : 2, RED);
            if (!medium) {
                for (int i = 0; i < (large ? 3 : 2); i++)
                    box (x, (mini ? 16 : large ? 133 : 63) + i * (large ? 8 : 6),
                         w - x * 2 - (i + 1) * (mini ? 4 : 16), mini ? 2 : 1, 0xB7B7BC);
            }
            if (mini) return;
            y = large ? 48 : 24;
            foot = h - (large ? 27 : 17);
        }
        if (!sheet) label (slide ? "SLIDES" : "WRITER", x, large ? 15 : slide ? 8 : 2, w - x * 2,
                           large ? 13 : 10, RED, true);
        string title = f.kicker != "" || sheet ? f.big : slide ? "Presentation" : "Document";
        label (title, x, y, w - x - 5, title_size, INK, true, large && !sheet ? 3 : 2,
               false, !sheet && !slide ? "DejaVu Serif" : "Noto Sans");
        string when = medium || (slide && large) || f.small == "" ? f.small : f.kicker + " · " + f.small;
        label (when, x, foot, foot_width, large ? 11 : medium && slide ? 9 : 10, 0x444650);
    }

    private void meter (bool contrast) {
        bool memory = id == "taskmgr";
        shade (0, 0, w, h, 0x39393F, GLASS);
        int d = mini ? 42 : medium ? 47 : large ? 109 : 74;
        bool side = !mini && !medium && !large;
        if (f.progress >= 0) {
            cr.save ();
            cr.translate (side ? 4 : (w - d) / 2.0, mini ? 0 : side ? 8 : 2);
            // Scale the whole instrument so even the smallest ticks and needle fit.
            cr.scale (d / 120.0, d / 120.0);
            Gauge.paint (cr, 120, 120, f.progress, memory ? 0.85 : 0.9,
                         mini ? "" : memory ? "MEMORY" : "FULL", accent, contrast);
            cr.restore ();
        }
        if (mini) {
            label (memory ? "RAM" : "DISK", 0, 26, w, 7, WHITE, true, 1, true);
            return;
        }
        int x = side ? 80 : 5, y = side ? 9 : large ? 114 : 49;
        int width = w - x - 5;
        box (x, y, width, h - y - 4, 0x505058);
        shade (x, y, width, h - y - 5, 0x050507, 0x19191D);
        string title = memory ? "MEMORY" : "HOME · FREE";
        label (title, x, y + (medium ? 1 : 4), width, medium ? 9 : 10, SILVER, true, 1, true);
        string reading = memory && f.progress >= 0 ? "%.0f%%".printf (Math.round (f.progress * 100)) : f.big;
        label (reading, x, y + (medium ? 12 : 18), width, medium ? 13 : large ? 21 : 16,
               0xFF5158, true, 1, true, "DejaVu Sans Mono");
        if (!medium) label (f.small, x + 3, y + (large ? 46 : 40), width - 6, large ? 12 : 10,
                            WHITE, false, side ? 2 : 1, true);
    }

    // Music's silver playing surface and transport display. The bar is omitted
    // when the player doesn't report both track length and current position.
    private void music () {
        shade (0, 0, w, h, 0x45454A, GLASS);
        double r = mini ? 19 : medium ? 16 : large ? 49 : 35;
        bool side = !mini && !medium && !large;
        double cx = side ? 41 : w / 2.0, cy = mini || side ? h / 2.0 : r + 4;
        circle (cx, cy + 1, r + 2, 0x08080B);
        var metal = new Cairo.Pattern.linear (cx - r, cy - r, cx + r, cy + r);
        metal.add_color_stop_rgb (0, 0.34, 0.36, 0.43);
        metal.add_color_stop_rgb (0.35, 0.88, 0.91, 0.97);
        metal.add_color_stop_rgb (0.65, 0.49, 0.51, 0.56);
        metal.add_color_stop_rgb (1, 0.93, 0.92, 0.90);
        cr.set_source (metal);
        cr.arc (cx, cy, r, 0, Math.PI * 2);
        cr.fill ();
        foreach (double a in new double[] { -1.1, Math.PI - 1.1 }) {
            ink (WHITE, 0.63);
            cr.move_to (cx, cy);
            cr.arc (cx, cy, r, a, a + 0.46);
            cr.fill ();
            ink (0x81E4EE, 0.55);
            cr.move_to (cx, cy);
            cr.arc (cx, cy, r, a - 0.13, a);
            cr.fill ();
        }
        for (int i = 4; i < 10; i++) {
            ink (GLASS, 0.13);
            cr.set_line_width (0.55);
            cr.arc (cx, cy, r * i / 10, 0, Math.PI * 2);
            cr.stroke ();
        }
        circle (cx, cy, r * 0.35, 0x64646D);
        circle (cx, cy, r * 0.32, 0xE5E4E8);
        circle (cx, cy, r * 0.27, RED);
        circle (cx, cy, r * 0.13, GLASS);
        if (mini) return;
        int x = side ? 82 : 6, y = side ? 7 : large ? 106 : 38;
        int width = w - x - 6;
        box (x - 2, y, width + 4, h - y - 4, 0x08080A);
        if (f.kicker != "") {
            label (f.paused ? "Ⅱ  Paused" : "▶  Playing", x, y + 1, width, medium ? 9 : 11, 0xFF6769, true, 1, true);
        }
        label (f.big, x, y + (medium ? 12 : 16), width, large ? 15 : medium ? 11 : 13,
               WHITE, true, side ? 2 : 1, true);
        label (f.small, x, h - (medium ? 26 : 33), width, large ? 13 : 10, SILVER, false, 1, true);
        progress (x + 2, h - 11, width - 4, 0xF22E46);
    }

    // A compact cassette needs a legible label even when there's only room for
    // the memo name. The reels are still: this is a saved memo, not a recorder.
    private void cassette () {
        shade (0, 0, w, h, 0x47464B, 0x17171B);
        int m = mini ? 3 : 7, bottom = mini ? 34 : large ? 149 : 76;
        shade (m, m, w - 2 * m, bottom - m, PAPER, 0xE2D6B7);
        box (m, m, w - 2 * m, mini ? 3 : 4, RED);
        int r = mini ? 5 : large ? 21 : 11;
        int cy = bottom - r - (large ? 24 : mini ? 5 : 7);
        box (w / 4, cy - r - 2, w / 2, 2 * r + 4, GLASS);
        box (w / 4, cy - r / 2, w / 2, r, 0x6A4937);
        foreach (int x in new int[] { w / 4, w - w / 4 }) {
            circle (x, cy, r + 2, GLASS);
            circle (x, cy, r, 0x4D3528);
            circle (x, cy, r * 0.74, WHITE);
            circle (x, cy, r * 0.51, INK);
            for (int j = 0; j < 6; j++) {
                double a = j * Math.PI / 3;
                circle (x + r * 0.49 * Math.cos (a), cy + r * 0.49 * Math.sin (a), r * 0.11, PAPER);
            }
        }
        if (mini) return;
        label (f.kicker == "" ? "Memos" : f.big, 11, 12, w - 22, large ? 16 : medium ? 11 : 13, INK, true, large ? 2 : 1, true);
        label (f.small, 11, large ? 61 : 29, w - 22, large ? 12 : 10, 0x534633, false, 1, true);
        label ("Voice memo", 0, bottom + (large ? 7 : 0), w, large ? 13 : 9, SILVER, true, 1, true);
        foreach (int x in new int[] { 5, w - 5 }) circle (x, h - 6, 2, SILVER);
    }

    private void slate () {
        shade (0, 0, w, h, 0x36383B, GLASS);
        int stripe = mini ? 7 : large ? 21 : 13;
        for (int row = 0; row < 2; row++) {
            int y = row * (stripe + 2), shift = row == 0 ? stripe : -stripe;
            for (int x = -stripe; x < w + stripe; x += stripe * 2) {
                ink (PAPER);
                cr.move_to (x, y); cr.line_to (x + stripe, y);
                cr.line_to (x + stripe + shift, y + stripe); cr.line_to (x + shift, y + stripe); cr.fill ();
            }
            box (0, y + stripe, w, 2, 0);
        }
        chrome (0, 0, stripe, stripe * 2 + 2);
        circle (stripe / 2.0, stripe / 2.0, stripe / 5.0, INK);
        circle (stripe / 2.0, stripe * 1.5 + 2, stripe / 5.0, INK);
        if (mini) {
            box (6, 27, 30, 1, SILVER);
            box (21, 27, 1, 11, SILVER);
            return;
        }
        label (f.big, 6, large ? 57 : 33, w - 12, large ? 17 : medium ? 11 : 13, WHITE, true, large ? 3 : 2, true);
        int y = large ? 139 : 68;
        box (4, y, w - 8, 1, SILVER);
        if (!medium) {
            box (w / 2, y, 1, h - y - 4, SILVER);
            label ("Recording", 0, y + (large ? 11 : 2), w / 2, large ? 12 : 10, WHITE, true, 1, true);
        }
        label (f.small, medium ? 0 : w / 2, y + (large ? 11 : 2), medium ? w : w / 2, large ? 12 : 10, WHITE, false, 1, true);
    }

    // The actual image fills the opening behind the viewfinder, monitor or print.
    private void frame (bool photo) {
        bool camera = id == "camera", screen = id == "screenshot";
        int rim = mini ? 3 : large ? 8 : 5;
        int foot = mini ? 8 : large ? 34 : 22;
        int paper = screen ? 0x28292E : PAPER;
        if (!photo) shade (0, 0, w, h, 0x575962, 0x1B1B20);
        if (camera) {
            box (0, h - foot, w, foot, 0, 0.75);
            foreach (int x in new int[] { rim, w - rim }) {
                foreach (int y in new int[] { rim, h - foot - rim }) {
                    box (x < w / 2 ? x : x - rim * 2, y, rim * 2, 2, WHITE, 0.9);
                    box (x - 1, y < h / 2 ? y : y - rim * 2 + 2, 2, rim * 2, WHITE, 0.9);
                }
            }
        } else {
            box (0, 0, w, rim, paper);
            box (0, 0, rim, h, paper);
            box (w - rim, 0, rim, h, paper);
            box (0, h - foot, w, foot, paper);
            box (rim, rim, w - rim * 2, 2, 0, 0.23);
            if (screen) chrome (0, h - 4, w, 4);
            else box (0, h - 2, w, 2, 0xC5BDA9);
        }
        if (mini) return;
        int color = camera || screen ? WHITE : INK;
        string caption = medium || f.small == "" ? f.kicker : f.kicker + " · " + f.small;
        if (medium && f.small != "") caption = f.small;
        if (caption == "") caption = f.big;
        label (caption, 4, h - foot + (large ? 6 : 2), w - 8, large ? 13 : 11, color, false, 1, true);
    }
}

}
