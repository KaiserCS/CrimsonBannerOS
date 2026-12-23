// SPDX-License-Identifier: GPL-3.0-or-later
// The walls of pictures and keys, and how the arrows go round them: rows of tiles, the chosen one always in view. A
// tile has the keyboard's focus while it's chosen, so a screen reader follows, and a mouse can press any of them.
namespace Theater {

/// Anything on a wall. What it is goes on the marquee while it's chosen.
public class Tile : Gtk.Button {
    public string title = "";
    public string line = "";
    public string detail = "";
    /// Its options (Menu), when it has any.
    public bool has_options;
    /// What the room is lit by while it's chosen; without one the light stays as it was.
    public Lamp? lamp;
    public signal void options ();
    /// It's close to being seen: time to read its picture.
    public signal void wanted ();
    private bool asked;

    public Tile (string title, string line = "", string detail = "") {
        this.title = title;
        this.line = line;
        this.detail = detail;
        add_css_class ("tile");
        string[] said = { title };
        if (line != "") said += line;
        if (detail != "") said += detail;
        update_property (Gtk.AccessibleProperty.LABEL, string.joinv (", ", said), -1);
        valign = Gtk.Align.START;
        var right = new Gtk.GestureClick ();
        right.button = Gdk.BUTTON_SECONDARY;
        right.pressed.connect (() => { if (has_options) { grab_focus (); options (); } });
        add_controller (right);
    }

    public void want () { if (!asked) { asked = true; wanted (); } }
}

/// A picture with rounded corners, a plain card until it comes, and how far through it is along its foot.
public class PictureTile : Tile {
    private Gtk.Picture picture = new Gtk.Picture ();
    public Gtk.Overlay face = new Gtk.Overlay ();
    private Gtk.Widget? blank;
    private int w;
    private int h;

    public PictureTile (string title, string line, string detail, int width, int height, string css) {
        base (title, line, detail);
        w = u (width);
        h = u (height);
        add_css_class (css);
        set_size_request (w, h);
        face.set_size_request (w, h);
        face.overflow = Gtk.Overflow.HIDDEN;
        face.add_css_class ("tile-face");
        picture.content_fit = Gtk.ContentFit.COVER;
        picture.can_shrink = true;
        face.child = picture;
        child = face;
        glaze ();
    }

    /// What it shows without a picture: its name set large on enamel.
    public void lettered (string words, string? small, string enamel) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        b.add_css_class ("lettered");
        b.add_css_class ("enamel-" + enamel);
        var l = new Gtk.Label (words);
        l.add_css_class ("lettered-title");
        // a long word is set smaller rather than broken
        foreach (var w in words.split (" ")) if (w.char_count () > 9) l.add_css_class (w.char_count () > 12 ? "smallest" : "smaller");
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        var plain = new Pango.AttrList ();
        plain.insert (Pango.attr_insert_hyphens_new (false));
        l.attributes = plain;
        l.lines = 5;
        l.ellipsize = Pango.EllipsizeMode.END;
        l.xalign = 0;
        l.yalign = 0;
        l.vexpand = true;
        l.max_width_chars = 1;
        l.hexpand = true;
        b.append (l);
        if (small != null && small != "") {
            var s = new Gtk.Label (small);
            s.add_css_class ("lettered-small");
            s.xalign = 0;
            b.append (s);
        }
        blank_is (b);
    }
    public void icon (string name) {
        var i = new Gtk.Image.from_icon_name (name);
        i.pixel_size = u (64);
        i.add_css_class ("tile-blank");
        blank_is (i);
    }
    private void blank_is (Gtk.Widget w) { blank = w; w.can_target = false; face.add_overlay (w); glaze (); }

    /// The glass over it, above whatever else is on it.
    private Gtk.Widget? glass;
    private void glaze () {
        if (glass != null) face.remove_overlay (glass);
        glass = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        glass.add_css_class ("glaze");
        glass.can_target = false;
        face.add_overlay (glass);
    }

    /// It stands on a glass shelf, which shows its foot again upside down.
    public override void snapshot (Gtk.Snapshot snap) {
        if (has_css_class ("stands") && !contrast (this)) reflect (snap);
        base.snapshot (snap);
    }
    private void reflect (Gtk.Snapshot snap) {
        int deep = u (Row.SHELF);
        snap.push_mask (Gsk.MaskMode.ALPHA);
        Gsk.ColorStop[] fade = { { 0, { 1, 1, 1, 0.42f } }, { 1, { 1, 1, 1, 0 } } };
        var strip = Graphene.Rect ().init (0, h, get_width (), deep);
        snap.append_linear_gradient (strip, Graphene.Point ().init (0, h), Graphene.Point ().init (0, h + deep), fade);
        snap.pop ();
        snap.push_clip (strip);
        snap.translate (Graphene.Point ().init (0, 2 * h));
        snap.scale (1, -1);
        snapshot_child (face, snap);
        snap.pop ();
        snap.pop ();
    }

    public void paint (Gdk.Paintable? p) {
        if (p == null) return;
        picture.paintable = p;
        if (blank != null) { face.remove_overlay (blank); blank = null; }
    }
    public void picture_from (string file) { wanted.connect (() => Art.cover (file, w, h, (t) => paint (t))); }
    public void still_from (string video) { wanted.connect (() => Stills.of (video, w, h, (t) => paint (t))); }

    /// How far through it is, 0 to 1.
    public void done (double share) {
        var groove = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        groove.add_css_class ("tile-groove");
        groove.valign = Gtk.Align.END;
        groove.can_target = false;
        var lit = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        lit.add_css_class ("tile-lit");
        lit.set_size_request ((int) ((w - u (24)) * share.clamp (0.02, 1)), u (7));
        groove.append (lit);
        face.add_overlay (groove);
    }
}

/// A site's key on the wall: its own picture, or its first letter on enamel, with its name under it.
public class SiteTile : Tile {
    /// With the room its name may take.
    public const int WIDTH = 240;
    private Gtk.Overlay key = new Gtk.Overlay ();
    private Gtk.Picture picture = new Gtk.Picture ();
    private Gtk.Label letter;
    private string host;

    public SiteTile (string title, string host, string detail, string letter_, string enamel) {
        base (title, "", detail);
        this.host = host;
        add_css_class ("site");
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, u (20));
        key.add_css_class ("site-key");
        key.add_css_class ("enamel-" + enamel);
        key.set_size_request (u (172), u (172));
        key.halign = Gtk.Align.CENTER;
        key.overflow = Gtk.Overflow.HIDDEN;
        letter = new Gtk.Label (letter_);
        letter.add_css_class ("site-letter");
        key.child = letter;
        var gloss = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        gloss.add_css_class ("site-gloss");
        gloss.can_target = false;
        key.add_overlay (gloss);
        b.append (key);
        var l = new Gtk.Label (title);
        l.add_css_class ("site-name");
        l.ellipsize = Pango.EllipsizeMode.END;
        l.max_width_chars = 1;
        l.width_request = u (WIDTH);
        b.append (l);
        child = b;
    }

    /// Shows the site's own picture, if there's one.
    public void picture_came (string host) {
        var file = SitePictures.file_for (host);
        if (host != this.host || !FileUtils.test (file, FileTest.EXISTS)) return;
        Art.cover (file, u (172), u (172), (p) => { if (p != null) paint (p); });
    }

    private void paint (Gdk.Texture t) {
        picture.paintable = t;
        picture.content_fit = Gtk.ContentFit.COVER;
        key.child = picture;
    }
}

/// A line across the page: a song, an episode, a choice.
public class LineTile : Tile {
    public Gtk.Label end = new Gtk.Label ("");

    public LineTile (string title, string number, string end_text, string line = "", string detail = "") {
        base (title, line, detail);
        add_css_class ("line");
        hexpand = true;
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, u (24));
        if (number != "") {
            var n = new Gtk.Label (number);
            n.add_css_class ("line-number");
            n.width_request = u (64);
            n.xalign = 1;
            b.append (n);
        }
        var t = new Gtk.Label (title);
        t.ellipsize = Pango.EllipsizeMode.END;
        t.hexpand = true;
        t.xalign = 0;
        b.append (t);
        end.label = end_text;
        end.add_css_class ("line-end");
        b.append (end);
        child = b;
    }
}

/// A raised key with words on it: Play, Shuffle.
public Tile word_key (string words, bool main = false, string title = "", string line = "", string detail = "") {
    var t = new Tile (title != "" ? title : words, line, detail);
    t.add_css_class ("word-key");
    if (main) t.add_css_class ("main");
    t.label = words;
    t.update_property (Gtk.AccessibleProperty.LABEL, words, -1);
    return t;
}

public class Row : Gtk.Box {
    public GenericArray<Tile> tiles = new GenericArray<Tile> ();
    public int at;                          // the one chosen last
    /// Of a wall of pages: how many tiles across a page, or 0.
    public int across;
    /// The row that turns its pages with this one.
    public Row? twin;
    /// How deep the shelf under a row of pictures is.
    public const int SHELF = 40;
    /// In a tray: how far its edge is from the screen's.
    public int inset;
    public signal void turned (int page);
    private Gtk.Box line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Glide glide;

    public Row (string? heading, int gap = 28, string? css = null) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        add_css_class ("row");
        if (css != null) add_css_class (css);
        if (heading != null) {
            var l = new Gtk.Label (heading);
            l.add_css_class ("row-heading");
            l.xalign = 0;
            append (l);
            line.update_property (Gtk.AccessibleProperty.LABEL, heading, -1);
        }
        line.spacing = u (gap);
        line.add_css_class ("row-line");
        var port = new Gtk.Viewport (null, null);
        port.scroll_to_focus = false;
        port.child = line;
        scroll.child = port;
        scroll.set_policy (Gtk.PolicyType.EXTERNAL, Gtk.PolicyType.NEVER);
        glide = new Glide (scroll, scroll.hadjustment);
        append (scroll);
    }

    public void add (Tile t) {
        tiles.add (t);
        line.append (t);
        if (t is PictureTile) { t.add_css_class ("stands"); add_css_class ("shelf"); }
    }

    /// Room to the end of the last page, so it turns as the others do.
    public void fill (int slots) {
        int left = slots - tiles.length;
        if (left <= 0) return;
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        b.width_request = left * u (SiteTile.WIDTH) + (left - 1) * line.spacing;
        line.append (b);
    }

    public bool where (Tile t, out double x, out double width) {
        Graphene.Rect r;
        x = 0; width = 0;
        if (!t.compute_bounds (line, out r) || r.get_width () < 1) return false;
        x = r.get_x ();
        width = r.get_width ();
        return true;
    }

    /// The tile under this part of the screen.
    public int under (double x) {
        double[] starts = {}, widths = {};
        foreach (var t in tiles) { double s, w; where (t, out s, out w); starts += s - glide.target + inset; widths += w; }
        return nearest (starts, widths, x);
    }
    public double middle (int i) {
        double s = 0, w = 0;
        where (tiles[i], out s, out w);
        return s + w / 2 - glide.target + inset;
    }

    public void bring (int i, bool at_once) {
        double s = 0, w = 0;
        if (i >= tiles.length || !where (tiles[i], out s, out w)) return;
        var a = scroll.hadjustment;
        double side = u (96) - inset;
        if (across > 0) {
            // whole pages: the first of each stands where the first of all does
            int page = i / across;
            double first = 0, start = 0, fw;
            if (!where (tiles[page * across], out first, out fw) || !where (tiles[0], out start, out fw)) return;
            double to = first - start;
            double margin = (a.upper - line.get_width ()) / 2;
            to = double.max (to, s + w + margin * 1.8 - a.page_size);       // (a narrow window hasn't room for a page)
            glide.go (to, at_once);
            if (twin != null) twin.glide.go (to, at_once);
            turned (page);
        } else glide.go (scrolled (glide.target, a.page_size, a.upper, s, w, side), at_once);
        want_near (i);
    }

    public void want_near (int i) {
        for (int n = int.max (0, i - 8); n < int.min (tiles.length, i + 14); n++) tiles[n].want ();
    }
}

public delegate Row? MoreRows ();

public class Wall : Gtk.Box {
    public GenericArray<Row> rows = new GenericArray<Row> ();
    public Tile? chosen;
    public signal void choice (Tile t);
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box column = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Glide glide;
    private int row = 0;
    private Queue<MoreWalls> more = new Queue<MoreWalls> ();
    private class MoreWalls { public MoreRows next; }

    construct {
        orientation = Gtk.Orientation.VERTICAL;
        hexpand = true;
        vexpand = true;
        var port = new Gtk.Viewport (null, null);
        port.scroll_to_focus = false;
        column.add_css_class ("wall");
        port.child = column;
        scroll.child = port;
        scroll.vexpand = true;
        scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.EXTERNAL);
        glide = new Glide (scroll, scroll.vadjustment);
        // a mouse's wheel goes down the wall too, and finds the rest of it made
        scroll.vadjustment.value_changed.connect (() => { if (scroll.vadjustment.value + 2 * scroll.vadjustment.page_size > scroll.vadjustment.upper) grow (2); });
        append (scroll);
    }

    public void add_row (Row r) {
        rows.add (r);
        column.append (r);
        if (rows.length <= 4) r.want_near (r.at);
    }
    /// Rows in one tray of glass, and what goes under them.
    public void add_tray (Row[] these, Gtk.Widget? foot = null) {
        var tray = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        tray.add_css_class ("tray");
        tray.add_css_class ("pane");
        tray.overflow = Gtk.Overflow.HIDDEN;
        column.append (tray);
        foreach (var r in these) {
            r.inset = u (TRAY);
            rows.add (r);
            tray.append (r);
            if (rows.length <= 4) r.want_near (r.at);
        }
        if (foot != null) { tray.append (foot); tray.add_css_class ("footed"); }
    }
    /// From the screen's edge to a tray's (.tray).
    private const int TRAY = 56;

    /// Rows made as they're come to: a shelf of two thousand films needn't all be built to show the first.
    public void add_later (owned MoreRows next) {
        var m = new MoreWalls ();
        m.next = (owned) next;
        more.push_tail ((owned) m);
        grow (0);
    }
    private void grow (int past) {
        while (!more.is_empty () && rows.length < int.max (9, row + 5 + past)) {
            var r = more.peek_head ().next ();
            if (r == null) more.pop_head (); else add_row (r);
        }
    }

    /// The ring came to one of its tiles.
    public void pointed (Tile t) {
        for (int i = 0; i < rows.length; i++) {
            uint n;
            if (!rows[i].tiles.find (t, out n)) continue;
            row = i;
            rows[i].at = (int) n;
            chosen = t;
            grow (0);
            choice (t);
            show_chosen (false);
            return;
        }
    }

    private void show_chosen (bool at_once) {
        if (row >= rows.length) return;
        var r = rows[row];
        r.bring (r.at, at_once);
        for (int i = int.max (0, row - 1); i < int.min (rows.length, row + 4); i++) rows[i].want_near (rows[i].at);
        Graphene.Rect b;
        if (!r.compute_bounds (column, out b) || b.get_height () < 1) return;
        var a = scroll.vadjustment;
        if (row == 0) glide.go (0, at_once);
        else glide.go (scrolled (glide.target, a.page_size, double.max (a.upper, b.get_y () + b.get_height ()), b.get_y (), b.get_height (), u (12)), at_once);
    }

    public bool empty { get { foreach (var r in rows) if (r.tiles.length > 0) return false; return true; } }

    /// Chooses a tile: the one last chosen, or this place's.
    public bool enter (int to_row = -1, int to_tile = -1) {
        if (empty) return false;
        if (to_row >= 0) { while (to_row >= rows.length && !more.is_empty ()) { row = rows.length; grow (0); } row = int.min (to_row, rows.length - 1); }
        while (rows[row].tiles.length == 0) row = (row + 1) % rows.length;
        var r = rows[row];
        if (to_tile >= 0) r.at = to_tile;
        r.at = r.at.clamp (0, r.tiles.length - 1);
        r.tiles[r.at].grab_focus ();
        // it's put in view once it has a size
        add_tick_callback (() => { if (rows[row].get_height () < 1) return Source.CONTINUE; show_chosen (true); return Source.REMOVE; });
        return true;
    }
    public void place (out int row, out int tile) { row = this.row; tile = this.row < rows.length ? rows[this.row].at : 0; }

    /// An arrow. False when there's nothing that way: the window goes on from there.
    public bool move (Action a) {
        if (empty) return false;
        var r = rows[row];
        if (a == Action.LEFT || a == Action.RIGHT) {
            int to = r.at + (a == Action.LEFT ? -1 : 1);
            if (to < 0 || to >= r.tiles.length) return false;
            r.tiles[to].grab_focus ();
            return true;
        }
        int step = a == Action.UP ? -1 : 1;
        int n = row + step;
        while (n >= 0 && n < rows.length && rows[n].tiles.length == 0) n += step;
        if (n < 0 || n >= rows.length) return false;
        var next = rows[n];
        // pages turned together keep their place; between other rows, whatever is straight up or down
        int t = next == r.twin ? int.min (r.at, next.tiles.length - 1) : next.under (r.middle (r.at));
        if (t >= 0) next.tiles[t].grab_focus ();
        return true;
    }
}

/// The dots under a wall of pages.
public class Dots : Gtk.Box {
    private int pages;
    public Dots (int pages) {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: u (14));
        this.pages = pages;
        add_css_class ("dots");
        halign = Gtk.Align.CENTER;
        for (int i = 0; i < pages; i++) {
            var d = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            d.add_css_class ("dot");
            append (d);
        }
        visible = pages > 1;
        turn (0);
    }
    public void turn (int page) {
        var d = get_first_child ();
        for (int i = 0; d != null; i++, d = d.get_next_sibling ()) if (i == page) d.add_css_class ("on"); else d.remove_css_class ("on");
        update_property (Gtk.AccessibleProperty.LABEL, "Page %d of %d".printf (page + 1, pages), -1);
    }
}

}
