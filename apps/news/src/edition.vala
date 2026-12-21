// SPDX-License-Identifier: GPL-3.0-or-later
// The front page is typeset entirely from local feed text. Its cityscape is
// part of the masthead, never a picture attributed to an article or site.
namespace News {

internal class Edition : Gtk.Box {
    public signal void choose (Article story);
    public signal void browse ();
    private Gtk.Box pair = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);

    public Edition (Store store, bool clock24, bool narrow) {
        Object (orientation: Gtk.Orientation.VERTICAL);
        add_css_class ("edition");
        var today = new DateTime.now_local ();
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        head.add_css_class ("edition-head");
        var type = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        type.width_request = 262;
        type.hexpand = false;
        type.valign = Gtk.Align.CENTER;
        type.append (line (today.format ("%A, %B %e, %Y"), "dateline"));
        type.append (line ("Front Page", "nameplate"));
        head.append (type);
        head.append (vignette ());
        append (head);
        var stories = store.edition ();
        if (stories.length == 0) {
            append (Crimson.empty_state ("application-rss+xml-symbolic", "No stories yet",
                                         "Add a feed or check your subscriptions for new articles."));
            return;
        }
        append (story_button (stories[0], today, clock24, "lead"));
        if (stories.length > 1) {
            pair.homogeneous = true;
            pair.add_css_class ("pair");
            for (int i = 1; i < stories.length && i < 3; i++)
                pair.append (story_button (stories[i], today, clock24, "feature"));
            append (pair);
            compact (narrow);
        }
        var more = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        more.add_css_class ("more");
        if (stories.length > 3) more.append (line ("More headlines", "section-title"));
        var all = new Gtk.Button.with_label ("All articles  →");
        all.add_css_class ("flat");
        all.hexpand = true;
        all.halign = Gtk.Align.END;
        all.clicked.connect (() => browse ());
        more.append (all);
        append (more);
        for (int i = 3; i < stories.length; i++)
            append (story_button (stories[i], today, clock24, "brief"));
    }

    public void compact (bool narrow) {
        pair.orientation = narrow ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL;
        pair.homogeneous = !narrow;
    }

    private static Gtk.Label line (string text, string style, int rows = 1) {
        var l = new Gtk.Label (text);
        l.add_css_class (style);
        l.xalign = 0;
        l.wrap = rows > 1;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.lines = rows;
        l.ellipsize = Pango.EllipsizeMode.END;
        l.max_width_chars = 1;
        l.hexpand = true;
        return l;
    }

    private Gtk.Button story_button (Article a, DateTime today, bool clock24, string role) {
        var button = new Gtk.Button ();
        button.add_css_class ("story");
        button.add_css_class (role);
        var body = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        body.valign = Gtk.Align.START;
        var info = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        if (!a.read) info.append (line_dot ());
        var source = a.feed != null ? a.feed.name : a.author;
        info.append (line (source, "source"));
        if (a.saved) info.append (new Gtk.Image.from_icon_name ("user-bookmarks-symbolic"));
        var time = new Gtk.Label (Words.short_when (a.when, today, clock24));
        time.add_css_class ("caption");
        info.append (time);
        body.append (info);
        body.append (line (a.title, "headline", role == "brief" ? 2 : 3));
        if (role != "brief" && a.summary != "" && a.summary != a.title)
            body.append (line (a.summary, "abstract", 3));
        button.child = body;
        button.update_property (Gtk.AccessibleProperty.LABEL, a.title + ", " + source +
                                (a.read ? "" : ", unread") + (a.saved ? ", saved" : ""), -1);
        button.clicked.connect (() => choose (a));
        return button;
    }

    public static Gtk.Label line_dot () {
        var dot = new Gtk.Label ("●");
        dot.add_css_class ("unread-dot");
        return dot;
    }

    public static Gtk.Widget vignette (bool small = false) {
        var city = new Gtk.DrawingArea ();
        city.content_height = small ? 72 : 108;
        city.hexpand = true;
        if (small) {
            city.content_width = 264;
            city.halign = Gtk.Align.CENTER;
        }
        city.set_draw_func ((area, cr, w, h) => {
            double scale = small ? 0.51 : 1;
            cr.scale (scale, scale);
            skyline (cr, (int) (w / scale), (int) (h / scale), area.get_color ());
        });
        return city;
    }

    // Two-colour printer's vignette. Crop the left bank first on small windows.
    private static void skyline (Cairo.Context cr, int w, int h, Gdk.RGBA ink) {
        if (w < 160) return;
        cr.translate (w - 510, h - 108);
        cr.set_source_rgb (0.81, 0.09, 0.20);
        cr.arc (348, 58, 42, 0, 2 * Math.PI);
        cr.fill ();
        Gdk.cairo_set_source_rgba (cr, ink);
        cr.set_line_width (1);
        for (int i = 0; i < 12; i++) {
            double x = 240 - i * 9;
            cr.move_to (x, 24.5 + i * 4);
            cr.rel_line_to (46 + i * 11, 0);
            cr.move_to (406, 24.5 + i * 4);
            cr.rel_line_to (20 + i * 6, 0);
        }
        cr.stroke ();
        // Distant rooftops, clock tower, mill and chimneys.
        for (int i = 0; i < 22; i++) {
            int x = 120 + i * 18;
            int y = 55 + (i * 23 % 21);
            cr.rectangle (x, y, 18, 84 - y);
            if (i % 3 == 0) cr.rectangle (x + 4, y - 6, 4, 8);
        }
        cr.rectangle (239, 34, 24, 46);
        cr.move_to (235, 34); cr.line_to (251, 8); cr.line_to (267, 34); cr.close_path ();
        for (int i = 0; i < 3; i++) {
            cr.rectangle (416 + 20 * i, 19 + i * 7, 8, 50);
            cr.rectangle (414 + 20 * i, 17 + i * 7, 12, 3);
        }
        cr.fill ();
        cr.save ();
        cr.set_operator (Cairo.Operator.CLEAR);
        cr.arc (251, 45, 7, 0, 2 * Math.PI);
        for (int i = 0; i < 63; i++) {
            cr.rectangle (124 + i * 6, 76, 3, 4);
            if (i % 5 != 0) cr.rectangle (124 + i * 6, 69, 3, 4);
        }
        cr.fill ();
        cr.restore ();
        cr.move_to (251, 40); cr.line_to (251, 45); cr.line_to (255, 47); cr.stroke ();
        // Bridge and its reflection.
        cr.rectangle (12, 82, 498, 4); cr.fill ();
        cr.set_line_width (3);
        for (int i = 0; i < 6; i++) {
            cr.move_to (24 + i * 81, 100);
            cr.rel_curve_to (10, -20, 70, -20, 81, 0);
        }
        cr.stroke ();
        cr.set_line_width (1);
        for (int i = 0; i < 4; i++) {
            cr.move_to (i * 20, 99.5 + i * 2);
            cr.line_to (510 - i * 11, 99.5 + i * 2);
        }
        cr.stroke ();
    }
}
}
