// SPDX-License-Identifier: GPL-3.0-or-later
// The front page is typeset entirely from local feed text. The press is part
// of the masthead (branding/news-press.py), never a picture attributed to an article or site.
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

    // A woodcut of printers at a hand press, scaled down to fit a narrow window. It's only decoration, so it says nothing to a
    // screen reader.
    public static Gtk.Widget vignette (bool small = false) {
        var press = (Gtk.DrawingArea) Object.new (typeof (Gtk.DrawingArea),
                                                  "accessible-role", Gtk.AccessibleRole.PRESENTATION);
        press.content_height = small ? 100 : 140;
        press.hexpand = true;
        if (small) {
            press.content_width = 149;
            press.halign = Gtk.Align.CENTER;
        }
        press.set_draw_func ((area, cr, w, h) => {
            var ink = area.get_color ();
            var picture = woodcut (ink.red + ink.green + ink.blue > 1.5);
            if (picture == null || w < 120) return;
            double scale = double.min ((double) w / picture.get_width (), (double) h / picture.get_height ());
            cr.translate (w - picture.get_width () * scale, h - picture.get_height () * scale);
            cr.scale (scale, scale);
            cr.set_source_surface (picture, 0, 0);
            cr.get_source ().set_filter (Cairo.Filter.BEST);
            cr.paint ();
        });
        return press;
    }

    private static Cairo.ImageSurface? on_dark;
    private static Cairo.ImageSurface? on_light;

    private static Cairo.ImageSurface? woodcut (bool dark) {
        if (dark) return on_dark ?? (on_dark = load ("press-dark.png"));
        return on_light ?? (on_light = load ("press-light.png"));
    }

    private static Cairo.ImageSurface? load (string name) {
        try {
            var bytes = resources_lookup_data ("/org/redstaros/news/" + name, ResourceLookupFlags.NONE);
            size_t at = 0;
            var picture = new Cairo.ImageSurface.from_png_stream ((data) => {
                if (at + data.length > bytes.get_size ()) return Cairo.Status.READ_ERROR;
                Memory.copy (data, (uint8*) bytes.get_data () + at, data.length);
                at += data.length;
                return Cairo.Status.SUCCESS;
            });
            if (picture.status () == Cairo.Status.SUCCESS) return picture;
            warning ("News: %s: %s", name, picture.status ().to_string ());
        } catch (Error e) {
            warning ("News: %s: %s", name, e.message);
        }
        return null;
    }
}
}
