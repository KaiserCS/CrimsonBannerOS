// SPDX-License-Identifier: GPL-3.0-or-later
// An article to read: where it's from, its title and date, its actions, and its text set in the reading face
// (Noto Serif), no wider than a comfortable measure. Pictures aren't loaded (article.vala says why); their
// descriptions are shown, and a line says how many were left out.
namespace News {

/// Keeps its child no wider than a measure, centred in whatever room it's given.
class Column : Gtk.Widget {
    private Gtk.Widget? inner;
    public int max_width;

    public Column (Gtk.Widget child, int max_width) {
        this.max_width = max_width;
        inner = child;
        child.set_parent (this);
    }

    public override Gtk.SizeRequestMode get_request_mode () { return Gtk.SizeRequestMode.HEIGHT_FOR_WIDTH; }

    public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        minimum_baseline = -1;
        natural_baseline = -1;
        int mb, nb;
        if (orientation == Gtk.Orientation.HORIZONTAL) {
            inner.measure (orientation, for_size, out minimum, out natural, out mb, out nb);
            natural = int.max (minimum, max_width);
        } else {
            inner.measure (orientation, for_size < 0 ? -1 : int.min (for_size, max_width), out minimum, out natural, out mb, out nb);
        }
    }

    public override void size_allocate (int width, int height, int baseline) {
        int w = int.min (width, max_width);
        var at = Graphene.Point () { x = (width - w) / 2, y = 0 };
        inner.allocate (w, height, -1, new Gsk.Transform ().translate (at));
    }

    public override void dispose () {
        if (inner != null) { inner.unparent (); inner = null; }
        base.dispose ();
    }
}

namespace Words {
    /// The person's 24-hour-clock choice, from the shell's settings (Settings → Time).
    public bool clock_24h () {
        try {
            var p = new Json.Parser ();
            p.load_from_file (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "settings.json"));
            var o = p.get_root ().get_object ();
            return o.has_member ("Clock24h") && o.get_boolean_member ("Clock24h");
        } catch (Error e) { return false; }
    }

    public string time_of (DateTime t, bool clock24) { return t.format (clock24 ? "%H:%M" : "%-l:%M %p").strip (); }

    /// For the list: today's time, "Yesterday", the weekday this week, else the date ("Tue 8 Dec", with the year
    /// when it isn't this one).
    public string short_when (int64 when, DateTime now, bool clock24) {
        if (when <= 0) return "";
        var t = new DateTime.from_unix_local (when);
        int days = days_between (t, now);
        if (days <= 0) return time_of (t, clock24);
        if (days == 1) return "Yesterday";
        if (days < 7) return t.format ("%A");
        return t.format (t.get_year () == now.get_year () ? "%a %-d %b" : "%-d %b %Y");
    }

    /// For the article: "Thursday, the 17th of December at 9:30 AM" (with the year when it isn't this one).
    public string long_when (int64 when, DateTime now, bool clock24) {
        var t = new DateTime.from_unix_local (when);
        int n = t.get_day_of_month ();
        string th = n % 100 >= 11 && n % 100 <= 13 ? "th" : n % 10 == 1 ? "st" : n % 10 == 2 ? "nd" : n % 10 == 3 ? "rd" : "th";
        var year = t.get_year () != now.get_year () ? t.format (" %Y") : "";
        return "%s, the %d%s of %s%s at %s".printf (t.format ("%A"), n, th, t.format ("%B"), year, time_of (t, clock24));
    }

    /// How long ago, roughly: "just now", "5 minutes ago", "3 hours ago", "2 days ago".
    public string ago (int64 when, int64 now) {
        int64 s = now - when;
        if (s < 60) return "just now";
        if (s < 120) return "a minute ago";
        if (s < 3600) return "%d minutes ago".printf ((int) (s / 60));
        if (s < 7200) return "an hour ago";
        if (s < 86400) return "%d hours ago".printf ((int) (s / 3600));
        if (s < 2 * 86400) return "a day ago";
        return "%d days ago".printf ((int) (s / 86400));
    }

    int days_between (DateTime t, DateTime now) {
        var a = new DateTime.local (t.get_year (), t.get_month (), t.get_day_of_month (), 0, 0, 0);
        var b = new DateTime.local (now.get_year (), now.get_month (), now.get_day_of_month (), 0, 0, 0);
        return (int) (b.difference (a) / TimeSpan.DAY);
    }

    public string plural (int n, string one, string many) { return "%d %s".printf (n, n == 1 ? one : many); }
}

public class ArticleView : Gtk.Box {
    /// Read, saved or the size changed: the window shows it and keeps it.
    public signal void changed ();
    public signal void appearance ();

    private Article article;
    private Store store;
    private Gtk.TextView text = new Gtk.TextView ();
    private Gtk.Button save_button;
    private Gtk.Button read_button;

    public ArticleView (Article a, Store store, bool clock24) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        add_css_class ("reader-sheet");
        article = a;
        this.store = store;
        margin_start = 28; margin_end = 28; margin_top = 22; margin_bottom = 32;

        var feed = a.feed != null ? a.feed.name : "";
        var source = new Gtk.Label (feed);
        source.wrap = true;
        source.wrap_mode = Pango.WrapMode.WORD_CHAR;
        source.xalign = 0;
        source.add_css_class ("source");
        append (source);
        var title = new Gtk.Label (a.title);
        title.add_css_class ("reader-title");
        title.xalign = 0;
        title.wrap = true;
        title.wrap_mode = Pango.WrapMode.WORD_CHAR;
        title.selectable = true;
        title.can_focus = false;
        append (title);
        var line = new GenericArray<string> ();
        if (a.author.length > 0) line.add ("By " + a.author);
        if (a.published > 0) line.add (Words.long_when (a.published, new DateTime.now_local (), clock24));
        if (line.length > 0) {
            var by = Crimson.muted (Feeds.join (line, " · "));
            by.add_css_class ("caption");
            by.max_width_chars = 100;
            append (by);
        }

        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.add_css_class ("article-actions");
        actions.margin_top = 6;
        save_button = new Gtk.Button ();
        save_button.clicked.connect (toggle_saved);
        actions.append (save_button);
        read_button = new Gtk.Button ();
        read_button.clicked.connect (toggle_read);
        actions.append (read_button);
        if (a.link.length > 0) {
            var open = new Gtk.Button.from_icon_name ("web-browser-symbolic");
            open.tooltip_text = "Open on the site (Ctrl+O)\n" + a.link;
            open.clicked.connect (open_on_site);
            actions.append (open);
        }
        var type = new Gtk.MenuButton ();
        type.label = "Aa";
        type.tooltip_text = "Reading preferences";
        type.update_property (Gtk.AccessibleProperty.LABEL, "Reading preferences", -1);
        type.popover = preferences ();
        type.hexpand = true;
        type.halign = Gtk.Align.END;
        actions.append (type);
        append (actions);
        show_state ();

        var body = Body.read (a.content.length > 0 ? a.content : Feeds.text_as_html (a.summary), a.link.length > 0 ? a.link : (a.feed != null ? a.feed.url : "about:blank"));
        if (body.pictures > 0) {
            var privacy = new Gtk.Expander (Words.plural (body.pictures, "picture hidden", "pictures hidden"));
            privacy.child = Crimson.muted ("News keeps your reading private by leaving pictures on the site. Open the original in your browser to see them.");
            append (privacy);
        }
        var rule = new Gtk.Separator (Gtk.Orientation.HORIZONTAL);
        rule.margin_top = 6;
        append (rule);

        text.editable = false;
        text.cursor_visible = false;
        text.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        text.add_css_class ("reading");
        text.top_margin = 10;
        text.update_property (Gtk.AccessibleProperty.LABEL, "The article's text", -1);
        append (text);
        if (body.blocks.length == 0) {
            var none = Crimson.muted (a.link.length > 0 ? "The feed gives only the headline. Open it on the site to read it." : "The feed gives only the headline.");
            none.margin_top = 8;
            append (none);
        } else draw (body);
        links ();
    }

    private Gtk.Popover preferences () {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.margin_start = box.margin_end = box.margin_top = box.margin_bottom = 10;
        var sizes = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        sizes.homogeneous = true;
        sizes.append (size_button ("A−", "Smaller text (Ctrl+−)", -1));
        sizes.append (size_button ("Reset", "Reset size (Ctrl+0)", 0));
        sizes.append (size_button ("A+", "Larger text (Ctrl++)", 1));
        box.append (sizes);
        string[] papers = { "system", "paper", "sepia", "dark" };
        var paper = choice (box, "Page", { "System", "Paper", "Sepia", "Dark" }, index_of (papers, store.paper));
        paper.notify["selected"].connect (() => {
            store.paper = papers[paper.selected];
            appearance ();
            changed ();
        });
        var width = choice (box, "Column width", { "Narrow", "Standard", "Wide" }, (store.measure - 580) / 180);
        width.notify["selected"].connect (() => {
            store.measure = 580 + (int) width.selected * 180;
            appearance ();
            changed ();
        });
        var spacing = choice (box, "Line spacing", { "Close", "Standard", "Open" }, (store.leading - 25) / 20);
        spacing.notify["selected"].connect (() => {
            store.leading = 25 + (int) spacing.selected * 20;
            redraw ();
            changed ();
        });
        pop.child = box;
        return pop;
    }

    private static int index_of (string[] options, string value) {
        for (int i = 0; i < options.length; i++) if (options[i] == value) return i;
        return 0;
    }

    private static Gtk.DropDown choice (Gtk.Box box, string name, string[] options, int active) {
        var label = new Gtk.Label (name);
        label.xalign = 0;
        box.append (label);
        var menu = new Gtk.DropDown.from_strings (options);
        menu.selected = active;
        menu.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        box.append (menu);
        return menu;
    }

    private Gtk.Button size_button (string label, string tip, int step) {
        // a label of its own, not the button's: a button's label names it to a screen reader before anything set here
        var b = new Gtk.Button ();
        b.child = new Gtk.Label (label);
        b.add_css_class ("flat");
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        b.clicked.connect (() => resize (step));
        return b;
    }

    private void show_state () {
        save_button.label = article.saved ? "Saved" : "Save";
        save_button.tooltip_text = article.saved ? "Kept in Saved; press to take it out (Ctrl+D)" : "Keep it in Saved, even after its feed lets it go (Ctrl+D)";
        if (article.saved) save_button.add_css_class ("on"); else save_button.remove_css_class ("on");
        read_button.label = article.read ? "Mark unread" : "Mark read";
        read_button.tooltip_text = "Ctrl+U";
    }

    public void toggle_saved () {
        article.saved = !article.saved;
        show_state ();
        changed ();
    }

    public void toggle_read () {
        article.read = !article.read;
        show_state ();
        changed ();
    }

    public void open_on_site () {
        if (article.link.length > 0) new Gtk.UriLauncher (article.link).launch.begin (get_root () as Gtk.Window, null);
    }

    public void resize (int step) {
        double size = step == 0 ? 12 : (store.text_size + step).clamp (9, 24);
        if (size == store.text_size) return;
        store.text_size = size;
        redraw ();
        changed ();
    }

    private void redraw () {
        draw (Body.read (article.content.length > 0 ? article.content : Feeds.text_as_html (article.summary), article.link.length > 0 ? article.link : article.feed != null ? article.feed.url : "about:blank"));
    }

    /// The text, set in the reading face at the chosen size; its colour is the theme's.
    private void draw (Body body) {
        var buf = new Gtk.TextBuffer (null);
        double size = store.text_size;
        var face = buf.create_tag (null, "family", "Noto Serif, DejaVu Serif, Liberation Serif, serif", "size-points", size,
            "pixels-inside-wrap", (int) (size * store.leading / 100), "pixels-below-lines", (int) (size * 0.9));
        var italic = buf.create_tag (null, "style", Pango.Style.ITALIC);
        var bold = buf.create_tag (null, "weight", 700);
        var mono = buf.create_tag (null, "family", "DejaVu Sans Mono, Noto Sans Mono, monospace", "scale", 0.88);
        var underline = buf.create_tag (null, "underline", Pango.Underline.SINGLE);
        double[] heading = { 1.6, 1.4, 1.22, 1.1, 1.0, 1.0 };
        Gtk.TextIter end;
        foreach (var b in body.blocks) {
            buf.get_end_iter (out end);
            int from = end.get_offset ();
            if (b.kind == BlockKind.RULE) {
                buf.insert (ref end, "⁂\n", -1);
                apply (buf, from, face, buf.create_tag (null, "justification", Gtk.Justification.CENTER));
                continue;
            }
            if (b.kind == BlockKind.PICTURE) {
                buf.insert (ref end, "Picture: %s\n".printf (b.text), -1);
                apply (buf, from, face, italic, buf.create_tag (null, "scale", 0.88));
                continue;
            }
            foreach (var r in b.runs) {
                buf.get_end_iter (out end);
                int s = end.get_offset ();
                buf.insert (ref end, r.text, -1);
                if (r.italic) apply (buf, s, italic);
                if (r.bold) apply (buf, s, bold);
                if (r.mono) apply (buf, s, mono);
                if (r.link != null) {
                    var link = buf.create_tag (null);
                    link.set_data<string> ("href", r.link);
                    apply (buf, s, underline, link);
                }
            }
            buf.get_end_iter (out end);
            buf.insert (ref end, "\n", -1);
            apply (buf, from, face);
            switch (b.kind) {
            case BlockKind.HEADING:
                apply (buf, from, bold, buf.create_tag (null, "scale", heading[b.level.clamp (1, 6) - 1],
                    "pixels-above-lines", (int) (size * 0.9), "pixels-below-lines", (int) (size * 0.5)));
                break;
            case BlockKind.QUOTE:
                apply (buf, from, italic, buf.create_tag (null, "left-margin", (int) (size * 2 * b.level), "right-margin", (int) (size * 2),
                    "pixels-above-lines", (int) (size * 0.6), "pixels-below-lines", (int) (size * 1.1)));
                break;
            case BlockKind.LIST_ITEM:
                apply (buf, from, buf.create_tag (null, "left-margin", (int) (size * 1.2 * b.level), "pixels-below-lines", (int) (size * 0.35)));
                break;
            case BlockKind.PREFORMATTED:
                apply (buf, from, mono, buf.create_tag (null, "left-margin", (int) size, "wrap-mode", Gtk.WrapMode.CHAR, "pixels-inside-wrap", 2));
                break;
            default:
                break;
            }
        }
        text.buffer = buf;
    }

    private static void apply (Gtk.TextBuffer buf, int from, Gtk.TextTag t1, Gtk.TextTag? t2 = null, Gtk.TextTag? t3 = null) {
        Gtk.TextIter a, b;
        buf.get_iter_at_offset (out a, from);
        buf.get_end_iter (out b);
        buf.apply_tag (t1, a, b);
        if (t2 != null) buf.apply_tag (t2, a, b);
        if (t3 != null) buf.apply_tag (t3, a, b);
    }

    /// A link under the pointer: its address (on a tag made for it).
    private string? link_at (double x, double y) {
        int bx, by;
        text.window_to_buffer_coords (Gtk.TextWindowType.WIDGET, (int) x, (int) y, out bx, out by);
        Gtk.TextIter at;
        if (!text.get_iter_at_location (out at, bx, by)) return null;
        foreach (var t in at.get_tags ()) {
            var href = t.get_data<string> ("href");
            if (href != null) return href;
        }
        return null;
    }

    /// Links open in the browser with a click (not a drag that selects); the pointer shows where they are.
    private void links () {
        var click = new Gtk.GestureClick ();
        click.released.connect ((n, x, y) => {
            Gtk.TextIter s, e;
            if (text.buffer.get_selection_bounds (out s, out e)) return;
            var href = link_at (x, y);
            if (href != null) new Gtk.UriLauncher (href).launch.begin (get_root () as Gtk.Window, null);
        });
        text.add_controller (click);
        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((x, y) => {
            var href = link_at (x, y);
            text.set_cursor_from_name (href != null ? "pointer" : "text");
            text.tooltip_text = href;
        });
        text.add_controller (motion);
    }
}

}
