// SPDX-License-Identifier: GPL-3.0-or-later
// The document on the screen: its pages one under the other, drawn by the reader as they come into view, and everything
// done on them with the pointer or the keys. Marks are part of a page's picture, so they look as they will in the file.
namespace Folio {

public enum Tool {
    CHOOSE, HAND, HIGHLIGHT, UNDERLINE, STRIKE, NOTE, TEXT, PEN, LINE, ARROW, BOX, OVAL, STAMP, RUBBER, TICK, CROSS, SIGNATURE, REDACT;

    public bool on_words () { return this == HIGHLIGHT || this == UNDERLINE || this == STRIKE || this == REDACT; }

    public Kind kind () {
        switch (this) {
        case HIGHLIGHT: return Kind.HIGHLIGHT;
        case UNDERLINE: return Kind.UNDERLINE;
        case STRIKE: return Kind.STRIKE;
        case NOTE: return Kind.NOTE;
        case TEXT: return Kind.TEXT;
        case LINE: return Kind.LINE;
        case ARROW: return Kind.ARROW;
        case BOX: return Kind.BOX;
        case OVAL: return Kind.OVAL;
        case STAMP: return Kind.STAMP;
        case TICK: return Kind.TICK;
        case CROSS: return Kind.CROSS;
        case SIGNATURE: return Kind.SIGNATURE;
        case REDACT: return Kind.REDACT;
        default: return Kind.PEN;
        }
    }
}

public enum Fit { NONE, WIDTH, PAGE }

/// Where something was found.
public class Hit : Object {
    public int place;                   // the Place's id
    public Rect box;
    public Hit (int place, Rect box) { this.place = place; this.box = box; }
}

public Gdk.Texture texture_of (Cairo.ImageSurface s) {
    s.flush ();
    unowned uint8[] d = s.get_data ();
    d.length = s.get_stride () * s.get_height ();
    return new Gdk.MemoryTexture (s.get_width (), s.get_height (), Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, new Bytes (d), s.get_stride ());
}

public class PageView : Gtk.Widget {
    public const double POINT = 96.0 / 72;      // a point at 100%, in the screen's units
    private const double LEAST = 0.1;
    private const double MOST = 16;
    private const double GAP = 16;
    private const double DOTS = 14000000;       // the most in one page's picture; closer than that, only what's in view is sharp

    public Work work { get; private set; }
    public Tool tool { get; private set; default = Tool.CHOOSE; }
    public double zoom { get; private set; default = 1; }
    public Fit fit { get; private set; default = Fit.WIDTH; }
    public bool side_by_side { get; private set; default = false; }
    public bool filling { get; set; default = false; }          // the form's fields are shown
    /// What new marks are made with.
    public string colour = "#C8102E";
    public double thick = 2;
    public double letters = 14;
    public string stamp = "Approved";
    public Mark? signature = null;
    public string who = "";
    public string[] chosen = {};                // the marks chosen, by id
    public GenericArray<Hit> hits = new GenericArray<Hit> ();
    public int hit = -1;

    /// The page, zoom, tool or what's chosen changed.
    public signal void moved ();
    /// Words are wanted for a note or about a mark. <at> is the mark's place in this widget.
    public signal void write (Mark m, bool fresh, Gdk.Rectangle at);
    public signal void follow (string web);
    public signal void menu (double x, double y);
    public signal void trouble (string words);

    private Gtk.ScrolledWindow scroller;
    private double[] tops = {};                 // each page's top and left, in points at zoom 1, without the gaps' scaling
    private double[] lefts = {};
    private int full_w = 100;
    private int full_h = 100;
    private double anchor_page = -1;            // where to be once the new size is known
    private double anchor_down = 0;

    private class Shown : Object {
        public string key = "";                 // what the file's picture was made for
        public double scale = 1;
        public Cairo.ImageSurface? bare = null;
        public Gdk.Texture? picture = null;     // with the marks
        public State? state = null;             // that they were drawn from
        public string left_out = "";
        public bool failed = false;
    }
    private HashTable<int, Shown> shown = new HashTable<int, Shown> (direct_hash, direct_equal);
    private Gdk.Texture? patch = null;          // the sharp part, where a page is too large to be sharp whole
    private Graphene.Rect patch_at;
    private string patch_key = "";
    private bool pumping = false;
    private HashTable<int, GenericArray<Link>> links = new HashTable<int, GenericArray<Link>> (direct_hash, direct_equal);

    // what the pointer is doing
    private enum Act { NOTHING, WORDS, DRAW, AREA, MOVE, SIZE, PAN, RUB, LINK }
    private Act doing = Act.NOTHING;
    private int on = -1;                        // the page it began on
    private double from_x; private double from_y;       // there, in the file's points
    private double at_x; private double at_y;
    private double[] path = {};
    private Mark? live = null;                  // what's being drawn, moved or sized
    private int handle = -1;
    private string[] rubbed = {};
    private Link? pressed_link = null;
    private double pointer_x = 0; private double pointer_y = 0;

    // the words chosen: from a letter on one page to one on another, counted through the document
    private int a_page = -1; private int a_at = 0;
    private int b_page = -1; private int b_at = 0;
    private int first_a = 0; private int first_b = 0;   // the word or line the choice began with
    private int grain = 1;                      // 1 letters, 2 words, 3 lines
    public bool has_words { get { return a_page >= 0 && (a_page != b_page || a_at <= b_at); } }

    // what's being typed on a page
    private Gtk.Widget? editor = null;
    private Rect editor_box;
    private int editor_on = -1;
    private Mark? editor_mark = null;
    private Field? editor_field = null;
    private Gtk.CssProvider editor_css = new Gtk.CssProvider ();
    private string focus_field = "";            // key and widget the keyboard is on
    private int focus_widget = 0;

    static construct {
        set_css_name ("pageview");
        set_accessible_role (Gtk.AccessibleRole.DOCUMENT);
    }

    public PageView (Work work, Gtk.ScrolledWindow scroller) {
        this.work = work;
        this.scroller = scroller;
        focusable = true;
        hexpand = vexpand = true;
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), editor_css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 5);
        work.changed.connect (() => refresh ());
        scroller.vadjustment.value_changed.connect (() => { queue_draw (); pump (); moved (); });
        scroller.hadjustment.value_changed.connect (() => { queue_draw (); pump (); });
        scroller.vadjustment.notify["page-size"].connect (() => refit_soon ());
        scroller.hadjustment.notify["page-size"].connect (() => refit_soon ());
        notify["scale-factor"].connect (() => { queue_draw (); pump (); });
        notify["filling"].connect (() => { queue_draw (); });
        listen ();
        lay_out ();
    }

    public override void dispose () {
        if (editor != null) { editor.unparent (); editor = null; }
        if (get_display () != null) Gtk.StyleContext.remove_provider_for_display (get_display (), editor_css);
        base.dispose ();
    }

    // ── where the pages are ──

    private State now { get { return work.now; } }
    private double k { get { return zoom * POINT; } }

    /// Works out every page's place, in the widget's own units.
    private void lay_out () {
        double y = GAP, widest = 0;
        double[] t = {}, l = {};
        int n = now.places.length;
        for (int i = 0; i < n; i += side_by_side ? 2 : 1) {
            double w = now.places[i].w * k, h = now.places[i].h * k;
            if (side_by_side && i + 1 < n) { w += now.places[i + 1].w * k + GAP / 2; h = double.max (h, now.places[i + 1].h * k); }
            widest = double.max (widest, w);
        }
        full_w = (int) Math.ceil (widest + 2 * GAP);
        double room = double.max (full_w, get_width ());
        for (int i = 0; i < n; i += side_by_side ? 2 : 1) {
            double w = now.places[i].w * k, h = now.places[i].h * k;
            bool two = side_by_side && i + 1 < n;
            double both = two ? w + now.places[i + 1].w * k + GAP / 2 : w;
            t += y;
            l += Math.floor ((room - both) / 2);
            if (two) { t += y; l += Math.floor ((room - both) / 2) + w + GAP / 2; h = double.max (h, now.places[i + 1].h * k); }
            y += h + GAP;
        }
        tops = t;
        lefts = l;
        full_h = (int) Math.ceil (y);
    }

    public override Gtk.SizeRequestMode get_request_mode () { return Gtk.SizeRequestMode.CONSTANT_SIZE; }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_base, out int nat_base) {
        min = nat = o == Gtk.Orientation.HORIZONTAL ? full_w : full_h;
        min_base = nat_base = -1;
    }

    public override void size_allocate (int w, int h, int baseline) {
        lay_out ();
        if (anchor_page >= 0) {
            // (the scrollbars learn the new size after this)
            Idle.add (() => { settle_anchor (); return GLib.Source.REMOVE; }, Priority.HIGH_IDLE);
        }
        if (editor != null) place_editor ();
    }

    private void settle_anchor () {
        if (anchor_page < 0) return;
        int i = ((int) anchor_page).clamp (0, tops.length - 1);
        anchor_page = -1;
        if (i < 0) return;
        scroller.vadjustment.value = tops[i] + anchor_down * k - (anchor_down <= 0 ? GAP / 2 : 0);
    }

    /// The size on screen changes; what's at the top stays there.
    private void keep_place () {
        if (anchor_page >= 0 || tops.length == 0) return;
        double y = scroller.vadjustment.value;
        int i = page_at (y + 1);
        anchor_page = i;
        anchor_down = (y - tops[i]) / k;
    }

    private int page_at (double y) {
        int lo = 0, hi = tops.length - 1;
        while (lo < hi) {
            int mid = (lo + hi + 1) / 2;
            if (tops[mid] <= y) lo = mid; else hi = mid - 1;
        }
        if (side_by_side && lo % 2 == 1) lo--;
        return int.max (0, lo);
    }

    /// The page being read: the one across the upper third of the view.
    public int current { get {
        if (tops.length == 0) return 0;
        if (anchor_page >= 0) return ((int) anchor_page).clamp (0, tops.length - 1);
        double y = scroller.vadjustment.value;
        if (y > 0 && y + scroller.vadjustment.page_size >= full_h - 1) {
            // at the foot, the last page counts, if the one above isn't what fills the view
            int last = tops.length - 1;
            if (tops[last] < y + scroller.vadjustment.page_size * 0.6) return last;
        }
        return page_at (y + scroller.vadjustment.page_size / 3).clamp (0, tops.length - 1);
    } }

    private Graphene.Rect page_rect (int i) {
        return Graphene.Rect ().init ((float) lefts[i], (float) tops[i], (float) (now.places[i].w * k), (float) (now.places[i].h * k));
    }

    private bool in_view (int i, double more = 0) {
        if (i < 0 || i >= tops.length) return false;
        double y = scroller.vadjustment.value, h = scroller.vadjustment.page_size;
        return tops[i] < y + h + more && tops[i] + now.places[i].h * k > y - more;
    }

    /// Which page a point is on, and where on it in the file's points. Off the pages, the nearest.
    private int locate (double x, double y, out double fx, out double fy) {
        int i = page_at (y);
        if (side_by_side && i + 1 < tops.length && x > lefts[i + 1] - GAP / 4) i++;
        inward (i, x, y, out fx, out fy);
        return i;
    }

    private void inward (int i, double x, double y, out double fx, out double fy) {
        now.places[i].inward ((x - lefts[i]) / k, (y - tops[i]) / k, out fx, out fy);
    }

    private Rect on_screen (int i, Rect r) {
        var b = now.places[i].rect_outward (r);
        return Rect (lefts[i] + b.x * k, tops[i] + b.y * k, b.w * k, b.h * k);
    }

    public Gdk.Rectangle spot (Mark m) {
        int i = now.index_of (m.on);
        if (i < 0) return { 0, 0, 1, 1 };
        var r = on_screen (i, m.extent);
        return { (int) r.x, (int) r.y, int.max (1, (int) r.w), int.max (1, (int) r.h) };
    }

    // ── moving about ──

    public void go (int page, double down = 0) {
        if (tops.length == 0) return;
        int i = page.clamp (0, tops.length - 1);
        anchor_page = -1;
        if (get_height () < full_h && !get_mapped ()) { anchor_page = i; anchor_down = down; return; }
        double x, y;
        now.places[i].outward (0, down, out x, out y);
        if (now.places[i].turn != 0) y = 0;
        scroller.vadjustment.value = tops[i] + y * k - (down <= 0 ? GAP / 2 : GAP);
        moved ();
    }

    public void show_mark (string id) {
        var m = now.mark (id);
        if (m == null) return;
        int i = now.index_of (m.on);
        if (i < 0) return;
        chosen = { id };
        bring (i, m.extent);
        queue_draw ();
        moved ();
    }

    /// Scrolls no more than it takes for this part of a page to be in view.
    private void bring (int i, Rect r, double above = 40) {
        var s = on_screen (i, r);
        var v = scroller.vadjustment;
        var h = scroller.hadjustment;
        if (s.y < v.value + above || s.y + s.h > v.value + v.page_size - 40) v.value = s.y + s.h / 2 - v.page_size / 3;
        if (s.x < h.value || s.x + s.w > h.value + h.page_size) h.value = s.x + s.w / 2 - h.page_size / 2;
    }

    public void show_hit (int n) {
        if (n < 0 || n >= hits.length) return;
        hit = n;
        int i = now.index_of (hits[n].place);
        if (i >= 0) bring (i, hits[n].box, 130);        // clear of where the words are typed
        queue_draw ();
        moved ();
    }

    private bool refit_waiting = false;
    private void refit_soon () {
        if (refit_waiting) return;
        refit_waiting = true;
        Idle.add (() => { refit_waiting = false; if (fit != Fit.NONE) fit_to (fit); else { queue_resize (); pump (); } return GLib.Source.REMOVE; }, Priority.HIGH_IDLE);
    }

    public void fit_to (Fit f) {
        fit = f;
        if (f == Fit.NONE || now.places.length == 0) { moved (); return; }
        double w = scroller.hadjustment.page_size, h = scroller.vadjustment.page_size;
        if (w < 40 || h < 40) return;
        var p = now.places[current];
        double pw = side_by_side ? p.w * 2 : p.w;
        double z = (w - 2 * GAP - (side_by_side ? GAP / 2 : 0) - 2) / (pw * POINT);
        if (f == Fit.PAGE) z = double.min (z, (h - 1.5 * GAP) / (p.h * POINT));
        rescale (z.clamp (LEAST, f == Fit.WIDTH ? 3 : MOST));
    }

    public void pair_pages (bool on) {
        if (side_by_side == on) return;
        keep_place ();
        side_by_side = on;
        lay_out ();
        queue_resize ();
        if (fit != Fit.NONE) fit_to (fit);
        moved ();
    }

    private void rescale (double z) {
        if (Math.fabs (z - zoom) < 0.0005) { moved (); return; }
        keep_place ();
        zoom = z;
        patch = null;
        lay_out ();
        queue_resize ();
        queue_draw ();
        style_editor ();
        pump ();
        moved ();
    }

    /// Closer or further, keeping what's at a point of the view where it is.
    public void zoom_to (double z, double vx = -1, double vy = -1) {
        z = z.clamp (LEAST, MOST);
        if (tops.length == 0) return;
        var v = scroller.vadjustment;
        var h = scroller.hadjustment;
        if (vx < 0) { vx = h.page_size / 2; vy = v.page_size / 2; }
        double fx, fy;
        int i = locate (h.value + vx, v.value + vy, out fx, out fy);
        fit = Fit.NONE;
        zoom = z;
        patch = null;
        anchor_page = -1;
        lay_out ();
        queue_resize ();
        style_editor ();
        moved ();
        Idle.add (() => {
            if (i >= tops.length) return GLib.Source.REMOVE;
            var s = on_screen (i, Rect (fx, fy, 0, 0));
            v.value = s.y - vy;
            h.value = s.x - vx;
            pump ();
            return GLib.Source.REMOVE;
        }, Priority.HIGH_IDLE);
    }

    public void use_tool (Tool t) {
        commit ();
        tool = t;
        if (t != Tool.CHOOSE) { chosen = {}; if (!t.on_words ()) drop_words (); }
        cursor_for (pointer_x, pointer_y);
        queue_draw ();
        moved ();
    }

    // ── drawing ──

    private void refresh () {
        // what's chosen may have gone
        string[] still = {};
        foreach (var c in chosen) if (now.mark (c) != null) still += c;
        chosen = still;
        double was_h = full_h, was_w = full_w;
        int was = tops.length;
        lay_out ();
        if (full_h != was_h || full_w != was_w || tops.length != was) {
            drop_words ();
            // pages that are no more
            foreach (int id in shown.get_keys ()) if (now.place (id) == null) shown.remove (id);
            queue_resize ();
        }
        bake ();
        queue_draw ();
        pump ();
        moved ();
    }

    /// Dots per point for a page's picture; the least of what's wanted and what's allowed.
    private double dots (Place p, out bool enough) {
        double want = k * scale_factor, most = Math.sqrt (DOTS / (p.w * p.h));
        enough = want <= most;
        return double.min (want, most);
    }

    private static string picture_key (Place p, double s, Look look) { return "%d %d %d %.4f %s".printf (p.source.id, p.page, p.turn, s, look.key); }

    private Shown shown_for (int id) {
        if (!shown.contains (id)) shown[id] = new Shown ();
        return shown[id];
    }

    /// The marks onto the pictures that are there, where they've changed.
    private void bake () {
        shown.foreach ((id, s) => {
            var p = now.place (id);
            if (p == null || s.bare == null) return;
            var without = live != null && (doing == Act.MOVE || doing == Act.SIZE) ? live.id : editor_mark != null ? editor_mark.id : "";
            foreach (var r in rubbed) without += r;
            if (s.picture != null && s.state == now && s.left_out == without) return;
            s.picture = finished (p, s.bare, s.scale, 0, 0, without);
            s.state = now;
            s.left_out = without;
        });
    }

    private Gdk.Texture finished (Place p, Cairo.ImageSurface bare, double scale, double x, double y, string without) {
        var s = new Cairo.ImageSurface (Cairo.Format.ARGB32, bare.get_width (), bare.get_height ());
        var cr = new Cairo.Context (s);
        cr.set_operator (Cairo.Operator.SOURCE);
        cr.set_source_surface (bare, 0, 0);
        cr.paint ();
        cr.set_operator (Cairo.Operator.OVER);
        cr.translate (-x, -y);
        cr.scale (scale, scale);
        turn_to (cr, p);
        var look = new Look (now, p, without);
        look.draw (cr);
        return texture_of (s);
    }

    /// Has the reader draw what's missing: what's in view first, then the pages either side.
    private void pump () {
        if (pumping || !get_realized ()) return;
        pumping = true;
        pump_on.begin ();
    }

    public bool busy { get { return pumping; } }
    public signal void idle ();

    private async void pump_on () {
        while (true) {
            int next = wanted ();
            if (next < 0) break;
            var p = now.places[next];
            bool enough;
            double s = dots (p, out enough);
            var look = new Look (now, p);
            var key = picture_key (p, s, look);
            var to = shown_for (p.id);
            try {
                var i = yield p.source.picture (p.page, s, 0, 0, int.max (1, (int) Math.ceil (p.w * s)), int.max (1, (int) Math.ceil (p.h * s)), p.turn, look.hide, look.ticks);
                to.bare = i;
                to.scale = s;
                to.failed = false;
            } catch (Error e) {
                to.bare = null;
                to.failed = true;
                to.picture = null;
            }
            to.key = key;
            to.state = null;
            bake ();
            queue_draw ();
            yield know (p);
        }
        // far pages' pictures go
        int c = current;
        foreach (int id in shown.get_keys ()) { int i = now.index_of (id); if (i < 0 || (i - c).abs () > 6) shown.remove (id); }
        yield sharpen ();
        pumping = false;
        describe ();
        if (wanted () >= 0) { pump (); return; }
        idle ();
    }

    private int wanted () {
        int c = current;
        for (int d = 0; d < 8; d++) foreach (int i in new int[] { c + d, c - d }) {
            if (i < 0 || i >= now.places.length || (d > 2 && !in_view (i))) continue;
            var p = now.places[i];
            bool enough;
            if (shown[p.id] == null || shown[p.id].key != picture_key (p, dots (p, out enough), new Look (now, p))) return i;
        }
        return -1;
    }

    /// A page's words and links, for what the pointer does on it.
    private async void know (Place p) {
        try {
            yield p.source.words (p.page);
            int key = p.source.id * 100000 + p.page;
            if (!links.contains (key)) links[key] = yield p.source.links (p.page);
        } catch (Error e) { debug ("no words: %s", e.message); }
    }

    /// What's in view of a page too large to be sharp whole.
    private async void sharpen () {
        int i = current;
        if (i >= now.places.length) return;
        var p = now.places[i];
        bool enough;
        dots (p, out enough);
        if (enough) { patch = null; patch_key = ""; return; }
        double s = k * scale_factor;
        double x = double.max (0, scroller.hadjustment.value - lefts[i]), y = double.max (0, scroller.vadjustment.value - tops[i]);
        double w = double.min (p.w * k - x, scroller.hadjustment.page_size), h = double.min (p.h * k - y, scroller.vadjustment.page_size);
        if (w < 1 || h < 1) return;
        var look = new Look (now, p);
        var key = "%s %.0f %.0f %.0f %.0f".printf (picture_key (p, s, look), x, y, w, h);
        if (key == patch_key && patch != null) return;
        var was = now;
        try {
            int sx = (int) (x * scale_factor), sy = (int) (y * scale_factor);
            var bare = yield p.source.picture (p.page, s, sx, sy, (int) Math.ceil (w * scale_factor), (int) Math.ceil (h * scale_factor), p.turn, look.hide, look.ticks);
            if (now != was || Math.fabs (k * scale_factor - s) > 1e-9) return;
            patch = finished (p, bare, s, sx, sy, editor_mark != null ? editor_mark.id : "");
            patch_at = Graphene.Rect ().init ((float) (lefts[i] + sx / (double) scale_factor), (float) (tops[i] + sy / (double) scale_factor), (float) (bare.get_width () / (double) scale_factor), (float) (bare.get_height () / (double) scale_factor));
            patch_key = key;
            queue_draw ();
        } catch (Error e) { }
    }

    private void describe () {
        if (now.places.length == 0) return;
        int i = current;
        var p = now.places[i];
        var t = p.source.words_now (p.page);
        update_property (Gtk.AccessibleProperty.LABEL, "Page %d of %d".printf (i + 1, now.places.length), Gtk.AccessibleProperty.DESCRIPTION, t == null ? "" : t.text.strip () == "" ? "No text on this page" : t.text, -1);
    }

    public override void snapshot (Gtk.Snapshot snap) {
        var white = Gdk.RGBA () { red = 1, green = 1, blue = 1, alpha = 1 };
        var shade = Gdk.RGBA () { alpha = 0.45f };
        var line = Gdk.RGBA () { alpha = 0.6f };
        for (int i = page_at (scroller.vadjustment.value); i < tops.length; i++) {
            if (!in_view (i)) { if (tops[i] > scroller.vadjustment.value) break; continue; }
            var p = now.places[i];
            var r = page_rect (i);
            var round = Gsk.RoundedRect ().init_from_rect (r, 0);
            snap.append_outset_shadow (round, line, 0, 0, 1, 0);
            snap.append_outset_shadow (round, shade, 0, 3, 0, 9);
            snap.append_color (white, r);
            var s = shown[p.id];
            if (s != null && s.picture != null) snap.append_scaled_texture (s.picture, Gsk.ScalingFilter.TRILINEAR, r);
            else if (s != null && s.failed) {
                var cr = snap.append_cairo (r);
                cr.translate (lefts[i], tops[i]);
                cr.set_source_rgb (0.35, 0.35, 0.38);
                cr.move_to (24, 24);
                Pango.cairo_show_layout (cr, Drawing.layout (cr, "This page can’t be shown.", "Sans", 14, r.get_width () - 48));
            }
        }
        if (patch != null && doing != Act.MOVE && doing != Act.SIZE && doing != Act.RUB) snap.append_texture (patch, patch_at);
        for (int i = page_at (scroller.vadjustment.value); i < tops.length; i++) {
            if (!in_view (i)) { if (tops[i] > scroller.vadjustment.value) break; continue; }
            over (snap, i);
        }
        if (editor != null) snapshot_child (editor, snap);
    }

    private void wash (Gtk.Snapshot snap, Rect r, Gdk.RGBA c) { snap.append_color (c, Graphene.Rect ().init ((float) r.x, (float) r.y, (float) r.w, (float) r.h)); }

    /// What isn't in the file: what's chosen, found or being drawn, and the form's fields.
    private void over (Gtk.Snapshot snap, int i) {
        var p = now.places[i];
        var accent = Crimson.Theme.accent_rgba ();
        if (filling) foreach (var f in p.source.fields_on (p.page)) {
            if (f.fixed_value || f.kind == FieldKind.BUTTON) continue;
            for (int n = 0; n < f.widgets.length; n++) if (f.widgets[n].page == p.page) {
                var r = on_screen (i, f.widgets[n].box);
                var c = accent;
                c.alpha = 0.10f;
                wash (snap, r, c);
                if (f.key == focus_field && n == focus_widget && editor == null && has_focus) edge (snap, r.grown (2), accent, 2);
            }
        }
        for (int n = 0; n < hits.length; n++) if (hits[n].place == p.id) {
            var c = Gdk.RGBA () { red = 1, green = 0.75f, blue = 0, alpha = 0.38f };
            wash (snap, on_screen (i, hits[n].box), c);
            if (n == hit) edge (snap, on_screen (i, hits[n].box).grown (2), accent, 2);
        }
        if (has_words && i >= a_page && i <= b_page) {
            var t = p.source.words_now (p.page);
            if (t != null) {
                var b = t.boxes (i == a_page ? a_at : 0, i == b_page ? b_at : t.letters.length - 1);
                var c = tool == Tool.REDACT ? Gdk.RGBA () { alpha = 0.55f } : accent;
                if (tool != Tool.REDACT) c.alpha = 0.30f;
                for (int n = 0; n + 3 < b.length; n += 4) wash (snap, on_screen (i, Rect (b[n], b[n + 1], b[n + 2], b[n + 3])), c);
            }
        }
        if (live != null && live.on == p.id) {
            var cr = snap.append_cairo (page_rect (i));
            cr.translate (lefts[i], tops[i]);
            cr.scale (k, k);
            turn_to (cr, p);
            Drawing.draw (cr, live);
        }
        foreach (var id in chosen) {
            var m = live != null && live.id == id ? live : now.mark (id);
            if (m == null || m.on != p.id || (editor_mark != null && editor_mark.id == id)) continue;
            var r = on_screen (i, m.extent).grown (3);
            edge (snap, r, accent, 1.5f);
            if (sizeable (m)) foreach (int h in HANDLES) {
                double x, y;
                corner (r, h, out x, out y);
                var knob = Gsk.RoundedRect ().init_from_rect (Graphene.Rect ().init ((float) x - 5, (float) y - 5, 10, 10), 5);
                snap.push_rounded_clip (knob);
                wash (snap, Rect (x - 5, y - 5, 10, 10), Gdk.RGBA () { red = 1, green = 1, blue = 1, alpha = 1 });
                snap.pop ();
                snap.append_border (knob, { 2, 2, 2, 2 }, { accent, accent, accent, accent });
            }
        }
    }

    private static void edge (Gtk.Snapshot snap, Rect r, Gdk.RGBA c, float w) {
        snap.append_border (Gsk.RoundedRect ().init_from_rect (Graphene.Rect ().init ((float) r.x, (float) r.y, (float) r.w, (float) r.h), 3), { w, w, w, w }, { c, c, c, c });
    }

    // the corners, then the middles of the sides
    private const int[] HANDLES = { 0, 1, 2, 3 };

    private static void corner (Rect r, int h, out double x, out double y) {
        x = h % 2 == 0 ? r.x : r.x + r.w;
        y = h < 2 ? r.y : r.y + r.h;
    }

    private static bool sizeable (Mark m) { return !m.still && (m.kind.has_box () || m.kind == Kind.PEN || m.kind == Kind.LINE || m.kind == Kind.ARROW) && m.kind != Kind.REDACT; }
    private static bool movable (Mark m) { return !m.still && !m.kind.on_words (); }

    // ── the pointer ──

    private void listen () {
        var drag = new Gtk.GestureDrag ();
        drag.button = 0;
        drag.drag_begin.connect ((x, y) => {
            uint b = drag.get_current_button ();
            if (b > 2 || (editor != null && in_editor (x, y))) { drag.set_state (Gtk.EventSequenceState.DENIED); return; }
            drag.set_state (Gtk.EventSequenceState.CLAIMED);
            commit ();
            grab_focus ();
            press (x, y, b == 2, (drag.get_current_event_state () & Gdk.ModifierType.SHIFT_MASK) != 0);
        });
        drag.drag_update.connect ((dx, dy) => {
            double sx, sy;
            if (drag.get_start_point (out sx, out sy)) drag_to (sx + dx, sy + dy, dx, dy, (drag.get_current_event_state () & Gdk.ModifierType.SHIFT_MASK) != 0);
        });
        drag.drag_end.connect ((dx, dy) => release (Math.hypot (dx, dy) < 4));
        drag.cancel.connect (() => drop ());
        add_controller (drag);

        var click = new Gtk.GestureClick ();
        click.pressed.connect ((n, x, y) => {
            if (n < 2 || tops.length == 0) return;
            double fx, fy;
            int i = locate (x, y, out fx, out fy);
            var m = mark_at (i, fx, fy);
            if (tool == Tool.CHOOSE && m != null) { if (n == 2) to_open = m.id; return; }
            if (tool == Tool.CHOOSE || tool.on_words ()) widen (i, fx, fy, n == 2 ? 2 : 3);
        });
        add_controller (click);
        drag.group (click);

        var right = new Gtk.GestureClick ();
        right.button = 3;
        right.pressed.connect ((n, x, y) => {
            grab_focus ();
            double fx, fy;
            if (tops.length > 0) {
                int i = locate (x, y, out fx, out fy);
                var m = mark_at (i, fx, fy);
                if (m != null && !(m.id in chosen)) { chosen = { m.id }; queue_draw (); moved (); }
            }
            menu (x, y);
        });
        add_controller (right);

        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((x, y) => { pointer_x = x; pointer_y = y; if (doing == Act.NOTHING) cursor_for (x, y); });
        add_controller (motion);

        var wheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        wheel.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        wheel.scroll.connect ((dx, dy) => {
            if ((wheel.get_current_event_state () & Gdk.ModifierType.CONTROL_MASK) == 0) return false;
            zoom_to (zoom * Math.pow (1.15, -dy), pointer_x - scroller.hadjustment.value, pointer_y - scroller.vadjustment.value);
            return true;
        });
        add_controller (wheel);

        var pinch = new Gtk.GestureZoom ();
        double start = 1;
        pinch.begin.connect (() => { drop (); start = zoom; });
        pinch.scale_changed.connect ((s) => {
            double cx, cy;
            if (pinch.get_bounding_box_center (out cx, out cy)) zoom_to (start * s, cx - scroller.hadjustment.value, cy - scroller.vadjustment.value);
        });
        add_controller (pinch);

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((v, c, m) => key (v, m));
        add_controller (keys);
    }

    private Mark? mark_at (int i, double fx, double fy) {
        var all = now.marks_on (now.places[i].id);
        for (int n = all.length - 1; n >= 0; n--) if (all[n].kind != Kind.REPLY && all[n].near (fx, fy, 3 / k)) return all[n];
        return null;
    }

    private Link? link_at (int i, double fx, double fy) {
        var p = now.places[i];
        var all = links[p.source.id * 100000 + p.page];
        if (all != null) foreach (var l in all) if (l.area.holds (fx, fy)) return l;
        return null;
    }

    private Field? field_at (int i, double fx, double fy, out int which) {
        which = 0;
        var p = now.places[i];
        foreach (var f in p.source.fields_on (p.page)) for (int n = 0; n < f.widgets.length; n++)
            if (f.widgets[n].page == p.page && f.widgets[n].box.holds (fx, fy, 1)) { which = n; return f; }
        return null;
    }

    private int handle_at (double x, double y) {
        if (chosen.length != 1) return -1;
        var m = now.mark (chosen[0]);
        int i = m == null ? -1 : now.index_of (m.on);
        if (i < 0 || !sizeable (m)) return -1;
        var r = on_screen (i, m.extent).grown (3);
        foreach (int h in HANDLES) { double cx, cy; corner (r, h, out cx, out cy); if (Math.hypot (x - cx, y - cy) < 9) return h; }
        return -1;
    }

    private void cursor_for (double x, double y) {
        if (tops.length == 0) return;
        string name = "default";
        double fx, fy;
        int i = locate (x, y, out fx, out fy);
        var p = now.places[i];
        bool inside = Rect (0, 0, p.file_w, p.file_h).holds (fx, fy);
        if (tool == Tool.HAND) name = "grab";
        else if (!inside) name = "default";
        else if (tool == Tool.CHOOSE) {
            int h = handle_at (x, y), which;
            var m = mark_at (i, fx, fy);
            var f = field_at (i, fx, fy, out which);
            if (h >= 0) name = h == 0 || h == 3 ? "nwse-resize" : "nesw-resize";
            else if (m != null) name = movable (m) && m.id in chosen ? "move" : "pointer";
            else if (f != null && !f.fixed_value) name = f.kind == FieldKind.TEXT ? "text" : "pointer";
            else if (link_at (i, fx, fy) != null) name = "pointer";
            else if (over_words (p, fx, fy)) name = "text";
        }
        else if (tool == Tool.TEXT) name = "text";
        else if (tool.on_words ()) name = over_words (p, fx, fy) ? "text" : "crosshair";
        else name = "crosshair";
        set_cursor_from_name (name);
    }

    private bool over_words (Place p, double fx, double fy) {
        var t = p.source.words_now (p.page);
        if (t == null) return false;
        double off;
        t.nearest (fx, fy, out off);
        return off < 4;
    }

    private void press (double x, double y, bool pan, bool shift) {
        if (tops.length == 0) return;
        path = {};
        live = null;
        on = locate (x, y, out from_x, out from_y);
        at_x = from_x;
        at_y = from_y;
        var p = now.places[on];
        if (pan || tool == Tool.HAND) {
            doing = Act.PAN;
            set_cursor_from_name ("grabbing");
            return;
        }
        switch (tool) {
        case Tool.CHOOSE:
            handle = handle_at (x, y);
            if (handle >= 0) { live = now.mark (chosen[0]).copy (); doing = Act.SIZE; return; }
            var m = mark_at (on, from_x, from_y);
            if (m != null) {
                drop_words ();
                if (shift) { string[] c = {}; bool was = false; foreach (var i in chosen) if (i == m.id) was = true; else c += i; if (!was) c += m.id; chosen = c; }
                else if (!(m.id in chosen)) chosen = { m.id };
                doing = movable (m) && chosen.length == 1 ? Act.MOVE : Act.NOTHING;
                if (doing == Act.MOVE) live = now.mark (chosen[0]).copy ();
                queue_draw ();
                moved ();
                return;
            }
            chosen = {};
            int which;
            var f = field_at (on, from_x, from_y, out which);
            if (f != null && !f.fixed_value) { drop_words (); doing = Act.NOTHING; enter (f, which, on); moved (); return; }
            pressed_link = link_at (on, from_x, from_y);
            begin_words (shift);
            moved ();
            return;
        case Tool.HIGHLIGHT: case Tool.UNDERLINE: case Tool.STRIKE: case Tool.REDACT:
            if (over_words (p, from_x, from_y)) begin_words (false);
            else { drop_words (); doing = Act.AREA; }
            return;
        case Tool.PEN: doing = Act.DRAW; path = { from_x, from_y }; show_path (false); return;
        case Tool.LINE: case Tool.ARROW: case Tool.BOX: case Tool.OVAL: doing = Act.AREA; return;
        case Tool.RUBBER: doing = Act.RUB; rubbed = {}; rub (from_x, from_y); return;
        default: doing = Act.AREA; return;        // set down when it's let go
        }
    }

    private void drag_to (double x, double y, double dx, double dy, bool shift) {
        if (doing == Act.NOTHING) return;
        if (doing == Act.PAN) {
            // (the widget moves under the pointer as it scrolls, so what counts is how far it has gone on the screen)
            scroller.hadjustment.value -= dx;
            scroller.vadjustment.value -= dy;
            return;
        }
        if (doing == Act.WORDS) { extend (x, y); scroll_near (y); return; }
        inward (on, x, y, out at_x, out at_y);
        var p = now.places[on];
        switch (doing) {
        case Act.DRAW:
            int n = path.length;
            double px = path[n - 2], py = path[n - 1];
            if (Math.hypot (at_x - px, at_y - py) * k < 1.5) return;
            path += at_x;
            path += at_y;
            show_path (shift);
            break;
        case Act.AREA: show_area (shift); break;
        case Act.MOVE:
            var m = now.mark (chosen[0]);
            live = m.moved (at_x - from_x, at_y - from_y);
            break;
        case Act.SIZE:
            live = sized (now.mark (chosen[0]), shift);
            break;
        case Act.RUB: rub (at_x, at_y); break;
        default: break;
        }
        if (p == null) return;
        if (doing == Act.MOVE || doing == Act.SIZE || doing == Act.RUB) bake ();
        queue_draw ();
    }

    private Mark sized (Mark m, bool free) {
        // the handles are of the page as it's turned
        var p = now.places[on];
        var r = p.rect_outward (m.box);
        double x, y;
        p.outward (at_x, at_y, out x, out y);
        double fx = handle % 2 == 0 ? r.x + r.w : r.x, fy = handle < 2 ? r.y + r.h : r.y;
        double w = double.max (4, handle % 2 == 0 ? fx - x : x - fx), h = double.max (4, handle < 2 ? fy - y : y - fy);
        bool shape = m.kind == Kind.STAMP || m.kind == Kind.SIGNATURE || m.kind == Kind.TICK || m.kind == Kind.CROSS;
        if (shape != free && r.w > 0 && r.h > 0) { double s = double.max (w / r.w, h / r.h); w = r.w * s; h = r.h * s; }
        return m.fitted (p.rect_inward (Rect (handle % 2 == 0 ? fx - w : fx, handle < 2 ? fy - h : fy, w, h)));
    }

    private Mark fresh (Kind kind) {
        var m = new Mark (kind, now.places[on].id);
        m.colour = colour;
        m.width = kind == Kind.TEXT ? 0 : thick;
        m.size = letters;
        m.turn = now.places[on].turn;
        m.who = who;
        return m;
    }

    private void show_path (bool shift) {
        live = fresh (Kind.PEN);
        live.runs.add (new Run (path));
        live.measure ();
        queue_draw ();
    }

    private void show_area (bool shift) {
        double x = at_x, y = at_y;
        if (tool == Tool.LINE || tool == Tool.ARROW) {
            if (shift) { double l = Math.hypot (x - from_x, y - from_y), a = Math.round (Math.atan2 (y - from_y, x - from_x) / (Math.PI / 12)) * Math.PI / 12; x = from_x + l * Math.cos (a); y = from_y + l * Math.sin (a); }
            live = fresh (tool.kind ());
            live.runs.add (new Run ({ from_x, from_y, x, y }));
            live.measure ();
        } else if (tool == Tool.BOX || tool == Tool.OVAL) {
            if (shift) { double s = double.max (Math.fabs (x - from_x), Math.fabs (y - from_y)); x = from_x + (x < from_x ? -s : s); y = from_y + (y < from_y ? -s : s); }
            live = fresh (tool.kind ());
            live.box = Rect.between (from_x, from_y, x, y);
        } else if (tool.on_words ()) {
            live = fresh (tool.kind ());
            var r = Rect.between (from_x, from_y, x, y);
            live.runs.add (new Run ({ r.x, r.y, r.w, r.h }));
            live.measure ();
        }
    }

    private void rub (double x, double y) {
        foreach (var m in now.marks_on (now.places[on].id))
            if (m.kind != Kind.REPLY && !(m.id in rubbed) && m.near (x, y, 4 / k)) rubbed += m.id;
        bake ();
        queue_draw ();
    }

    private void drop () {
        doing = Act.NOTHING;
        live = null;
        rubbed = {};
        pressed_link = null;
        bake ();
        queue_draw ();
    }

    private string to_open = "";                // the mark pressed twice, opened once it's let go

    private void release (bool still) {
        if (to_open != "") {
            var it = now.mark (to_open);
            to_open = "";
            if (still && it != null) { drop (); open_mark (it); return; }
        }
        var was = doing;
        var m = live;
        var link = pressed_link;
        var gone = rubbed;
        doing = Act.NOTHING;
        live = null;
        rubbed = {};
        pressed_link = null;
        cursor_for (pointer_x, pointer_y);
        switch (was) {
        case Act.WORDS:
            if (still && grain == 1) {
                drop_words ();
                if (link != null && tool == Tool.CHOOSE) { if (link.web != "") follow (link.web); else go_to (link); }
            } else if (tool.on_words () && has_words) mark_words (tool.kind ());
            break;
        case Act.DRAW: if (m != null) work.add (m); break;
        case Act.AREA:
            if (still) set_down ();
            else if (m != null) work.add (m);
            break;
        case Act.MOVE:
        case Act.SIZE:
            if (!still && m != null) work.change (m, was == Act.MOVE ? "move" : "resize");
            break;
        case Act.RUB: if (gone.length > 0) work.remove (gone); break;
        default: break;
        }
        bake ();
        queue_draw ();
        moved ();
    }

    private void go_to (Link l) {
        // the first page of the document that shows the page it goes to
        var from = now.places[on].source;
        for (int i = 0; i < now.places.length; i++) if (now.places[i].source == from && now.places[i].page == l.page) { go (i, l.down); return; }
    }

    /// A click with a tool that puts something down.
    private void set_down () {
        if (!Rect (0, 0, now.places[on].file_w, now.places[on].file_h).holds (from_x, from_y)) return;
        var p = now.places[on];
        Mark m;
        double w = 0, h = 0;
        switch (tool) {
        case Tool.NOTE:
            m = fresh (Kind.NOTE);
            m.box = Rect (from_x - 10, from_y - 10, 20, 20);
            m.id = Uuid.string_random ();
            write (m, true, spot (m));
            return;
        case Tool.TEXT:
            m = fresh (Kind.TEXT);
            double tx, ty;
            p.outward (from_x, from_y, out tx, out ty);
            m.box = p.rect_inward (Rect (tx - Drawing.PAD, ty - m.size * 0.8, double.max (40, double.min (220, p.w - tx - 10)), m.size * 1.5 + 2 * Drawing.PAD));
            type_text (m, true);
            return;
        case Tool.STAMP: m = fresh (Kind.STAMP); m.text = stamp; h = 34; w = h * Drawing.stamp_shape (stamp); break;
        case Tool.TICK: case Tool.CROSS: m = fresh (tool.kind ()); w = h = 14; break;
        case Tool.SIGNATURE:
            if (signature == null) return;
            m = signature.copy ();
            m.on = p.id;
            m.turn = p.turn;
            m.who = who;
            h = 44;
            w = h * signature.box.w / double.max (1, signature.box.h);
            if (w > 200) { h *= 200 / w; w = 200; }
            break;
        default: return;
        }
        double x, y;
        p.outward (from_x, from_y, out x, out y);
        m.box = p.rect_inward (Rect ((x - w / 2).clamp (0, double.max (0, p.w - w)), (y - h / 2).clamp (0, double.max (0, p.h - h)), w, h));
        work.add (m);
        if (tool == Tool.SIGNATURE || tool == Tool.STAMP) { var id = work.now.marks[work.now.marks.length - 1].id; use_tool (Tool.CHOOSE); chosen = { id }; }
    }

    /// Opens a mark for changing: a text's words where they are, anything else's comment.
    public void open_mark (Mark m) {
        chosen = { m.id };
        if (m.kind == Kind.TEXT && !m.still) type_text (m, false);
        else if (m.commented) write (m, false, spot (m));
        queue_draw ();
    }

    // ── choosing words ──

    private void begin_words (bool shift) {
        var p = now.places[on];
        var t = p.source.words_now (p.page);
        doing = Act.WORDS;
        grain = 1;
        if (t == null || t.letters.length == 0) { drop_words (); return; }
        double off;
        int at = t.nearest (from_x, from_y, out off);
        if (shift && has_words) { extend_to (on, at); return; }
        a_page = b_page = on;
        a_at = at;
        b_at = at - 1;          // none yet
        first_a = at;
        first_b = at;
        first_page = on;
        queue_draw ();
    }

    private int first_page = -1;

    private void widen (int i, double fx, double fy, int how) {
        var p = now.places[i];
        var t = p.source.words_now (p.page);
        if (t == null) return;
        double off;
        int at = t.nearest (fx, fy, out off);
        if (at < 0 || off > 6) return;
        if (how == 2) t.word (at, out first_a, out first_b); else t.line (at, out first_a, out first_b);
        grain = how;
        first_page = a_page = b_page = i;
        a_at = first_a;
        b_at = first_b;
        doing = Act.WORDS;
        queue_draw ();
        moved ();
    }

    private void extend (double x, double y) {
        double fx, fy;
        int i = locate (x, y, out fx, out fy);
        var p = now.places[i];
        var t = p.source.words_now (p.page);
        if (t == null || first_page < 0) return;
        double off;
        extend_to (i, t.nearest (fx, fy, out off));
    }

    private void extend_to (int i, int at) {
        var t = now.places[i].source.words_now (now.places[i].page);
        if (at < 0 || t == null) return;
        int a = at, b = at;
        if (grain == 2) t.word (at, out a, out b); else if (grain == 3) t.line (at, out a, out b);
        if (i < first_page || (i == first_page && a < first_a)) { a_page = i; a_at = a; b_page = first_page; b_at = first_b; }
        else { a_page = first_page; a_at = first_a; b_page = i; b_at = int.max (b, i == first_page ? first_b : 0); }
        queue_draw ();
    }

    private void scroll_near (double y) {
        var v = scroller.vadjustment;
        if (y < v.value + 20) v.value -= 14;
        else if (y > v.value + v.page_size - 20) v.value += 14;
    }

    public void drop_words () {
        a_page = b_page = first_page = -1;
        queue_draw ();
    }

    /// All the words of the page being read.
    public void choose_page () {
        int i = current;
        var t = now.places[i].source.words_now (now.places[i].page);
        if (t == null || t.letters.length == 0) return;
        first_page = a_page = b_page = i;
        a_at = first_a = 0;
        b_at = first_b = t.letters.length - 1;
        queue_draw ();
        moved ();
    }

    public async string words () {
        var s = new StringBuilder ();
        int b = b_page;
        for (int i = a_page; i >= 0 && i <= b; i++) try {
            var t = yield now.places[i].source.words (now.places[i].page);
            if (s.len > 0) s.append_c ('\n');
            s.append (t.between (i == a_page ? a_at : 0, i == b ? b_at : t.letters.length - 1));
        } catch (Error e) { }
        return s.str;
    }

    /// Marks the words chosen, on every page they're on.
    public void mark_words (Kind kind) {
        if (!has_words) return;
        var all = new GenericArray<Mark> ();
        for (int i = a_page; i <= b_page; i++) {
            var p = now.places[i];
            var t = p.source.words_now (p.page);
            if (t == null) continue;
            var boxes = t.boxes (i == a_page ? a_at : 0, i == b_page ? b_at : t.letters.length - 1);
            if (boxes.length == 0) continue;
            on = i;
            var m = fresh (kind);
            // a little room above and below, so nothing of a letter shows past what's black
            if (kind == Kind.REDACT) for (int n = 0; n + 3 < boxes.length; n += 4) { boxes[n] -= 1; boxes[n + 1] -= 1; boxes[n + 2] += 2; boxes[n + 3] += 2; }
            m.runs.add (new Run (boxes));
            m.measure ();
            all.add (m);
        }
        drop_words ();
        work.add_all (all);
    }

    // ── typing on a page ──

    private void place_editor () {
        if (editor == null || editor_on < 0 || editor_on >= tops.length) return;
        var r = on_screen (editor_on, editor_box);
        int min_w, min_h, nat;
        editor.measure (Gtk.Orientation.HORIZONTAL, -1, out min_w, out nat, null, null);
        int w = int.max (min_w, (int) Math.ceil (r.w));
        editor.measure (Gtk.Orientation.VERTICAL, w, out min_h, out nat, null, null);
        int h = int.max (editor_mark != null ? nat : min_h, (int) Math.ceil (r.h));
        var t = new Gsk.Transform ().translate (Graphene.Point ().init ((float) r.x, (float) r.y));
        editor.allocate (w, h, -1, t);
    }

    private bool in_editor (double x, double y) {
        Graphene.Rect r;
        return editor.compute_bounds (this, out r) && r.contains_point (Graphene.Point ().init ((float) x, (float) y));
    }

    private void style_editor () {
        if (editor == null) return;
        string font = "Sans", ink = "#000000";
        double size = 12;
        if (editor_mark != null) { font = editor_mark.font; size = editor_mark.size; ink = editor_mark.colour; }
        else if (editor_field != null) {
            var w = editor_field.widgets[focus_widget];
            size = Drawing.letters (editor_field, w.box.w, w.box.h, "");
            ink = editor_field.colour;
        }
        var family = font == "Serif" ? "Serif" : font == "Monospace" ? "Monospace" : "Sans";
        // on the page's paper, whatever the theme
        editor_css.load_from_string ("""
            .on-paper, .on-paper text, .on-paper textview { font-family: %s; font-size: %dpx; color: %s; caret-color: %s; background: #FFFFFF; background-image: none; border: none; border-radius: 0; min-height: 0; padding: 0 2px; text-shadow: none; }
            .on-paper { box-shadow: 0 0 0 2px @accent; }
            .on-paper text { padding: 0; box-shadow: none; }""".printf (family, int.max (4, (int) Math.round (size * k)), ink, ink));
        queue_resize ();
    }

    private void open_editor (Gtk.Widget w, int page, Rect box) {
        editor = w;
        editor_on = page;
        editor_box = box;
        w.add_css_class ("on-paper");
        w.set_parent (this);
        style_editor ();
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((v, c, m) => {
            if (v == Gdk.Key.Escape) { commit (); grab_focus (); return true; }
            if (editor_field == null) return false;
            if (v == Gdk.Key.Tab || v == Gdk.Key.ISO_Left_Tab) { commit (); step_field (v == Gdk.Key.Tab && (m & Gdk.ModifierType.SHIFT_MASK) == 0 ? 1 : -1); return true; }
            return false;
        });
        w.add_controller (keys);
        bake ();
        bring (page, box);
        w.grab_focus ();
    }

    private void type_text (Mark m, bool is_new) {
        commit ();
        editor_mark = m.copy ();
        if (is_new) editor_mark.id = "";
        var v = new Gtk.TextView ();
        v.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        v.buffer.text = m.text;
        v.top_margin = v.bottom_margin = (int) (Drawing.PAD * k);
        v.left_margin = v.right_margin = (int) (Drawing.PAD * k);
        v.accepts_tab = false;
        v.update_property (Gtk.AccessibleProperty.LABEL, "Words to put on the page", -1);
        v.buffer.changed.connect (() => queue_resize ());
        open_editor (v, now.index_of (m.on), m.box);
    }

    /// Keeps what was being typed.
    public void commit () {
        if (editor == null) return;
        var w = editor;
        var m = editor_mark;
        var f = editor_field;
        editor = null;
        editor_mark = null;
        editor_field = null;
        string text = (w is Gtk.TextView) ? ((Gtk.TextView) w).buffer.text : (w is Gtk.Entry) ? ((Gtk.Entry) w).text : "";
        w.unparent ();
        if (f != null) work.answer (f.key, text);
        else if (m != null) {
            var before = m.id == "" ? null : now.mark (m.id);
            m.text = text.strip ();
            if (m.text == "") { if (before != null) work.remove ({ m.id }); }
            else if (before == null || before.text != m.text || before.size != m.size || before.colour != m.colour) {
                // as wide as it was, and as high as the words need; a new one no wider than they are
                var p = now.place (m.on);
                double tw, th;
                bool across = m.turn % 2 == 0;
                Drawing.text_size (m, before == null ? (across ? m.box.w : m.box.h) : double.max (20, across ? m.box.w : m.box.h), out tw, out th);
                if (before != null) tw = across ? m.box.w : m.box.h;
                if (p != null) {
                    var r = p.rect_outward (m.box);
                    // (its own turn is the page's when it was put there)
                    if (p.turn == m.turn) m.box = p.rect_inward (Rect (r.x, r.y, tw, th));
                    else m.box = across ? Rect (m.box.x, m.box.y, tw, th) : Rect (m.box.x, m.box.y, th, tw);
                }
                if (before == null) work.add (m);
                else work.change (m, "text");
            }
        }
        bake ();
        queue_draw ();
        moved ();
    }

    // ── the form ──

    private string value_of (Field f) { return now.answers[f.key] ?? f.value; }

    private void enter (Field f, int which, int page) {
        commit ();
        focus_field = f.key;
        focus_widget = which;
        var w = f.widgets[which];
        switch (f.kind) {
        case FieldKind.CHECK: work.answer (f.key, value_of (f) == w.on ? "" : w.on); break;
        case FieldKind.RADIO: work.answer (f.key, w.on); break;
        case FieldKind.CHOICE:
            if (f.editable) edit_line (f, w, page); else offer (f, w, page);
            break;
        case FieldKind.TEXT: edit_line (f, w, page); break;
        case FieldKind.SIGNATURE:
            if (signature != null && f.value == "") {
                var m = signature.copy ();
                m.on = now.places[page].id;
                m.turn = now.places[page].turn;
                m.who = who;
                double shape = signature.box.w / double.max (1, signature.box.h), h = double.min (w.box.h, w.box.w / shape);
                m.box = Rect (w.box.x + (w.box.w - h * shape) / 2, w.box.y + (w.box.h - h) / 2, h * shape, h);
                work.add (m);
            } else if (f.value == "") trouble ("Make your signature first, with the Signature key.");
            break;
        default: break;
        }
        queue_draw ();
    }

    private void edit_line (Field f, Widget w, int page) {
        editor_field = f;
        if (f.lines) {
            var v = new Gtk.TextView ();
            v.wrap_mode = Gtk.WrapMode.WORD_CHAR;
            v.buffer.text = value_of (f);
            v.accepts_tab = false;
            v.update_property (Gtk.AccessibleProperty.LABEL, f.label, -1);
            open_editor (v, page, w.box);
        } else {
            var e = new Gtk.Entry ();
            e.text = value_of (f);
            e.has_frame = false;
            e.width_chars = 1;
            e.max_width_chars = 1;
            if (f.most > 0) e.max_length = f.most;
            if (f.secret) e.visibility = false;
            if (f.align == 1) e.xalign = 0.5f; else if (f.align == 2) e.xalign = 1;
            e.update_property (Gtk.AccessibleProperty.LABEL, f.label, -1);
            e.activate.connect (() => { commit (); step_field (1); });
            open_editor (e, page, w.box);
        }
    }

    private void offer (Field f, Widget w, int page) {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        var value = value_of (f);
        for (int i = 0; i < f.options.length; i++) {
            var b = Crimson.nav (f.labels[i]);
            var o = f.options[i];
            if (o == value) b.add_css_class ("on");
            b.clicked.connect (() => { pop.popdown (); work.answer (f.key, o); });
            box.append (b);
        }
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.propagate_natural_height = s.propagate_natural_width = true;
        s.max_content_height = 320;
        s.child = box;
        pop.child = s;
        pop.set_parent (this);
        var r = on_screen (page, w.box);
        pop.pointing_to = { (int) r.x, (int) r.y, (int) r.w, (int) r.h };
        pop.position = Gtk.PositionType.BOTTOM;
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); grab_focus (); return GLib.Source.REMOVE; }));
        pop.popup ();
    }

    /// The field after this one, or before; typing starts where words go.
    public void step_field (int by) {
        // every place a field is, in the order of the pages
        var fields = new GenericArray<Field> ();
        int[] which = {}, pages = {};
        int at = -1;
        for (int i = 0; i < now.places.length; i++) {
            var p = now.places[i];
            foreach (var f in p.source.fields_on (p.page)) {
                if (f.fixed_value || f.kind == FieldKind.BUTTON || (f.kind == FieldKind.SIGNATURE && f.value != "")) continue;
                for (int n = 0; n < f.widgets.length; n++) if (f.widgets[n].page == p.page) {
                    if (f.key == focus_field && n == focus_widget) at = fields.length;
                    fields.add (f);
                    which += n;
                    pages += i;
                }
            }
        }
        if (fields.length == 0) return;
        if (at < 0) {
            // the first on the page being read, or after it
            at = by > 0 ? 0 : fields.length - 1;
            int c = current;
            for (int n = 0; by > 0 && n < pages.length; n++) if (pages[n] >= c) { at = n; break; }
        }
        else at = (at + by + fields.length) % fields.length;
        focus_field = fields[at].key;
        focus_widget = which[at];
        var f = fields[at];
        bring (pages[at], f.widgets[which[at]].box);
        if (f.kind == FieldKind.TEXT || (f.kind == FieldKind.CHOICE && f.editable)) enter (f, which[at], pages[at]);
        else {
            grab_focus ();
            update_property (Gtk.AccessibleProperty.LABEL, "%s, %s".printf (f.label, f.kind == FieldKind.CHOICE ? f.shown (value_of (f)) : f.kind == FieldKind.SIGNATURE ? "signature" : value_of (f) != "" && value_of (f) == f.widgets[which[at]].on ? "ticked" : "not ticked"), -1);
        }
        queue_draw ();
    }

    public bool has_fields { get {
        foreach (var p in now.places) foreach (var f in p.source.fields_on (p.page)) if (!f.fixed_value && f.kind != FieldKind.BUTTON) return true;
        return false;
    } }

    // ── the keys ──

    private bool key (uint v, Gdk.ModifierType m) {
        bool shift = (m & Gdk.ModifierType.SHIFT_MASK) != 0;
        if ((m & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) != 0) return false;
        var a = scroller.vadjustment;
        if (chosen.length > 0) {
            double dx = v == Gdk.Key.Left ? -1 : v == Gdk.Key.Right ? 1 : 0, dy = v == Gdk.Key.Up ? -1 : v == Gdk.Key.Down ? 1 : 0;
            var one = now.mark (chosen[0]);
            if ((dx != 0 || dy != 0) && one != null) {
                if (chosen.length == 1 && movable (one)) {
                    double s = shift ? 10 : 1, x0, y0, x1, y1;
                    var p = now.place (one.on);
                    p.inward (0, 0, out x0, out y0);
                    p.inward (dx * s, dy * s, out x1, out y1);
                    work.change (one.moved (x1 - x0, y1 - y0), "move");
                }
                return true;
            }
            if (v == Gdk.Key.Delete || v == Gdk.Key.BackSpace) { work.remove (chosen); return true; }
            if ((v == Gdk.Key.Return || v == Gdk.Key.KP_Enter) && one != null) { open_mark (one); return true; }
        }
        if (filling && focus_field != "" && (v == Gdk.Key.space || v == Gdk.Key.Return)) {
            for (int i = 0; i < now.places.length; i++) foreach (var f in now.places[i].source.fields_on (now.places[i].page))
                if (f.key == focus_field && f.widgets[focus_widget].page == now.places[i].page) { enter (f, focus_widget, i); return true; }
        }
        if (filling && (v == Gdk.Key.Tab || v == Gdk.Key.ISO_Left_Tab) && has_fields) { step_field (v == Gdk.Key.Tab && !shift ? 1 : -1); return true; }
        switch (v) {
        case Gdk.Key.Down: a.value += 48; return true;
        case Gdk.Key.Up: a.value -= 48; return true;
        case Gdk.Key.Left: scroller.hadjustment.value -= 48; return true;
        case Gdk.Key.Right: scroller.hadjustment.value += 48; return true;
        case Gdk.Key.space: a.value += (shift ? -1 : 1) * a.page_size * 0.9; return true;
        case Gdk.Key.Page_Down: go (current + (side_by_side ? 2 : 1)); return true;
        case Gdk.Key.Page_Up: go (current - (side_by_side ? 2 : 1)); return true;
        case Gdk.Key.Home: go (0); return true;
        case Gdk.Key.End: go (now.places.length - 1); return true;
        case Gdk.Key.Escape:
            if (doing != Act.NOTHING) { drop (); return true; }
            if (chosen.length > 0 || has_words) { chosen = {}; drop_words (); moved (); return true; }
            if (tool != Tool.CHOOSE) { use_tool (Tool.CHOOSE); return true; }
            return false;
        default: return false;
        }
    }
}

}
