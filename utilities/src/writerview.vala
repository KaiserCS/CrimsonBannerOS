// SPDX-License-Identifier: GPL-3.0-or-later
// Writer's page: the document laid out on real pages with Pango (a line that doesn't fit goes to the next page,
// a table row moves whole, a picture too), drawn with cairo for the screen, the printer and PDF alike; and the
// editing: the cursor and selection, typing (through the input method), formats, lists, tables, pictures, undo,
// the clipboard, find, and spelling's underlines.
namespace Utility {

const double WPT = 96.0 / 72.0;          // pixels a point, at 100%
const double PAGE_GAP = 28;
const double PAGE_PAD = 32;
const double MARGIN_X = 76;              // 2 cm
const double MARGIN_TOP = 76;
const double MARGIN_BOTTOM = 76;
const double CELL_PAD = 6;
const string WRITER_FONT = "Noto Serif";

/// A place in the document: a paragraph and a byte offset in it.
public struct WPos {
    public unowned WPara? p;
    public int off;
}

public WPos wpos (WPara? p, int off) {
    WPos w = { p, off };
    return w;
}

/// One paragraph as laid out.
class ParaLayout {
    public Pango.Layout? layout;
    public int ver = -1;
    public double width = -1;
    public double x;                       // left of its text, page coordinates (all pages share x)
    public double[] line_y = {};           // each line's top, document coordinates
    public double[] line_ly = {};          // each line's top inside the layout
    public double[] line_x = {};           // where each line starts across, past x when centred or right-aligned
    public double[] line_h = {};
    public int[] line_page = {};
    public string? marker;
    public double marker_x;
    public bool in_cell;
    public int block;
    public int row = -1;
    public int col = -1;
    public double cell_x;
    public double cell_w;
}

class BlockLayout {
    public WBlock b;
    public double y;                       // document coordinates
    public double h;
    public double x;
    public double w;
    public int page;
    public double[] col_x = {};
    public double[] row_y = {};
    public double[] row_h = {};
    public int[] row_page = {};
    public Gdk.Texture? texture;
}

class Snap {
    public WDoc doc;
    public int caret_i;
    public int caret_off;
    public int anchor_i;
    public int anchor_off;
}

/// Selected words in one paragraph (byte offsets, as in the model).
public class WPiece : Object {
    public WPara para;
    public int start;
    public string text;
}

public class WriterView : Gtk.Widget {
    public WDoc doc { get; private set; default = WDoc.empty (); }
    public signal void changed ();
    public signal void selection_changed ();
    public signal void zoom_changed ();
    public signal void link_activated (string url);
    public signal void context_menu (double x, double y, string? word, WPara? p, int start, int end);

    private Gtk.Adjustment? _h;
    private Gtk.Adjustment? _v;

    private Pango.Context pctx;
    private HashTable<WPara, ParaLayout> pl = new HashTable<WPara, ParaLayout> (direct_hash, direct_equal);
    private GenericArray<BlockLayout> bl = new GenericArray<BlockLayout> ();
    private GenericArray<WPara> flat = new GenericArray<WPara> ();
    private HashTable<WPara, int> flat_index = new HashTable<WPara, int> (direct_hash, direct_equal);
    private HashTable<WBlock, Gdk.Texture> textures = new HashTable<WBlock, Gdk.Texture> (direct_hash, direct_equal);
    private bool dirty = true;
    public int pages { get; private set; default = 1; }
    private double _zoom = 1.0;

    private WPos caret;
    private WPos anchor;
    public WBlock? picked;                 // a picture or line selected as a whole
    private WRun? pending;                 // the format typed text takes, after B or I with nothing selected
    private double goal_x = -1;
    private bool caret_on = true;
    private uint blink;
    private Gtk.IMContext im;
    private GenericArray<Snap> undo_list = new GenericArray<Snap> ();
    private GenericArray<Snap> redo_list = new GenericArray<Snap> ();
    private string last_kind = "";
    private int64 last_at;
    public bool modified;

    // find
    private GenericArray<WPara> match_p = new GenericArray<WPara> ();
    private int[] match_s = {};
    private int[] match_e = {};
    public int match_cur = -1;

    // spelling: a checker the window gives it, and the words it says are wrong, kept per paragraph version
    public delegate bool WordCheck (string word);
    private WordCheck? check_word;
    private HashTable<WPara, SpellMarks> marks = new HashTable<WPara, SpellMarks> (direct_hash, direct_equal);

    private static GenericArray<WPara>? rich_clip;
    private static string? rich_clip_text;

    public double zoom {
        get { return _zoom; }
        set { _zoom = wclamp (value, 0.5, 3.0); queue_resize (); zoom_changed (); }
    }

    public double page_w { get { return Math.round (doc.page_width * WPT); } }
    public double page_h { get { return Math.round (doc.page_height * WPT); } }
    private double content_w { get { return page_w - 2 * MARGIN_X; } }

    construct {
        focusable = true;
        can_focus = true;
        overflow = Gtk.Overflow.HIDDEN;
        add_css_class ("writer-view");
        set_cursor_from_name ("text");
        pctx = Pango.cairo_font_map_get_default ().create_context ();
        Pango.cairo_context_set_resolution (pctx, 96);
        var fo = new Cairo.FontOptions ();
        fo.set_hint_metrics (Cairo.HintMetrics.OFF);
        fo.set_hint_style (Cairo.HintStyle.NONE);
        Pango.cairo_context_set_font_options (pctx, fo);
        pctx.set_round_glyph_positions (false);

        im = new Gtk.IMMulticontext ();
        im.set_client_widget (this);
        im.commit.connect ((s) => { type_text (s); });
        var keys = new Gtk.EventControllerKey ();
        keys.set_im_context (im);
        keys.key_pressed.connect (on_key);
        add_controller (keys);
        var focus = new Gtk.EventControllerFocus ();
        focus.enter.connect (() => { im.focus_in (); caret_on = true; start_blink (); queue_draw (); });
        focus.leave.connect (() => { im.focus_out (); stop_blink (); queue_draw (); });
        add_controller (focus);

        var click = new Gtk.GestureClick ();
        click.button = 0;
        click.pressed.connect (on_press);
        add_controller (click);
        var drag = new Gtk.GestureDrag ();
        drag.drag_update.connect (on_drag);
        add_controller (drag);
        var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        scroll.scroll.connect ((dx, dy) => {
            var st = scroll.get_current_event_state ();
            if ((st & Gdk.ModifierType.CONTROL_MASK) != 0) { zoom = zoom * (dy < 0 ? 1.1 : 1 / 1.1); return true; }
            return false;
        });
        add_controller (scroll);
        show_doc (WDoc.empty ());
    }

    /// The scrolled window it's in: what's in view is drawn, and the caret kept in view.
    public void use_scroller (Gtk.ScrolledWindow sw) {
        _h = sw.hadjustment;
        _v = sw.vadjustment;
        _v.value_changed.connect (() => queue_draw ());
        _h.value_changed.connect (() => queue_draw ());
        _h.changed.connect (() => {
            if (!fit_later || _h.page_size <= 1) return;
            fit_later = false;
            Idle.add (() => { fit_width (); return GLib.Source.REMOVE; });
        });
    }

    private bool fit_later;
    private double fitted;                 // the zoom fit_width () chose, and the one before it
    private double before_fit;

    /// Zooms out until the page's whole width is in view; one that is already stays as it is.
    public void fit_width () {
        if (_h == null || _h.page_size <= 1) { fit_later = true; return; }      // not on the screen yet
        double z = _h.page_size / (page_w + 2 * PAGE_PAD);
        if (z >= _zoom) return;
        if (_zoom != fitted) before_fit = _zoom;
        zoom = z;
        fitted = _zoom;
    }

    public void set_spelling (owned WordCheck? c) {
        check_word = (owned) c;
        marks.remove_all ();
        queue_draw ();
    }

    // ── the document ──

    public void show_doc (WDoc d) {
        d.ensure_valid ();
        doc = d;
        pl.remove_all ();
        textures.remove_all ();
        marks.remove_all ();
        undo_list = new GenericArray<Snap> ();
        redo_list = new GenericArray<Snap> ();
        modified = false;
        picked = null;
        pending = null;
        relayout ();
        var first = flat[0];
        caret = wpos (first, 0);
        anchor = caret;
        clear_find ();
        queue_resize ();
        selection_changed ();
    }

    private void reindex () {
        flat = doc.all_paras ();
        flat_index.remove_all ();
        for (int i = 0; i < flat.length; i++) flat_index.insert (flat[i], i);
    }

    private ParaLayout layout_of (WPara p, double width) {
        var l = pl.lookup (p);
        if (l == null) { l = new ParaLayout (); pl.insert (p, l); }
        if (l.ver == p.version && l.width == width && l.layout != null) return l;
        l.ver = p.version;
        l.width = width;
        var lay = new Pango.Layout (pctx);
        lay.set_width ((int) (width * Pango.SCALE));
        lay.set_wrap (Pango.WrapMode.WORD_CHAR);
        var text = p.text ();
        lay.set_text (text, text.length);
        lay.set_alignment (p.align == WAlign.CENTER ? Pango.Alignment.CENTER : p.align == WAlign.RIGHT ? Pango.Alignment.RIGHT : Pango.Alignment.LEFT);
        lay.set_justify (p.align == WAlign.JUSTIFY);
        if (p.spacing != 1.0) lay.set_line_spacing ((float) (p.spacing * 1.15));
        else lay.set_line_spacing (1.15f);
        var base_font = Pango.FontDescription.from_string (p.style == WStyle.CODE ? "Noto Sans Mono" : WRITER_FONT);
        base_font.set_size ((int) (wstyle_size (p.style) * Pango.SCALE));
        if (wstyle_bold (p.style)) base_font.set_weight (Pango.Weight.BOLD);
        if (wstyle_italic (p.style)) base_font.set_style (Pango.Style.ITALIC);
        lay.set_font_description (base_font);
        var attrs = new Pango.AttrList ();
        int pos = 0;
        foreach (var r in p.runs) {
            int a = pos, b = pos + r.text.length;
            pos = b;
            run_attrs (attrs, p, r, a, b);
        }
        if (p.style == WStyle.QUOTE) { var c = Pango.attr_foreground_new (0x5555, 0x5555, 0x5555); c.start_index = 0; c.end_index = uint.MAX; attrs.insert ((owned) c); }
        lay.set_attributes (attrs);
        l.layout = lay;
        // the lines, for paging and finding a place
        int n = lay.get_line_count ();
        l.line_ly = new double[n];
        l.line_x = new double[n];
        l.line_h = new double[n];
        var iter = lay.get_iter ();
        int i = 0;
        do {
            Pango.Rectangle ink, logical;
            iter.get_line_extents (out ink, out logical);
            if (i < n) { l.line_x[i] = logical.x / (double) Pango.SCALE; l.line_ly[i] = logical.y / (double) Pango.SCALE; l.line_h[i] = logical.height / (double) Pango.SCALE; }
            i++;
        } while (iter.next_line ());
        return l;
    }

    private void run_attrs (Pango.AttrList attrs, WPara p, WRun r, int a, int b) {
        Act1 add = (x) => { x.start_index = a; x.end_index = b; attrs.insert (x.copy ()); };
        double size = r.size > 0 ? r.size : wstyle_size (p.style);
        if (r.sup || r.sub) {
            add (Pango.AttrSize.@new ((int) (size * 0.7 * Pango.SCALE)));
            add (Pango.attr_rise_new ((int) ((r.sup ? 0.38 : -0.12) * size * Pango.SCALE)));
        } else if (r.size > 0) add (Pango.AttrSize.@new ((int) (size * Pango.SCALE)));
        if (r.bold) add (Pango.attr_weight_new (Pango.Weight.BOLD));
        if (r.italic) add (Pango.attr_style_new (Pango.Style.ITALIC));
        if (r.underline || r.link != null) add (Pango.attr_underline_new (Pango.Underline.SINGLE));
        if (r.strike) add (Pango.attr_strikethrough_new (true));
        if (r.font != null) add (Pango.attr_family_new (r.font));
        var fg = r.color ?? (r.link != null ? "#0b57d0" : null);
        if (fg != null) { uint16 rr, gg, bb; hex16 (fg, out rr, out gg, out bb); add (Pango.attr_foreground_new (rr, gg, bb)); }
        if (r.highlight != null) { uint16 rr, gg, bb; hex16 (r.highlight, out rr, out gg, out bb); add (Pango.attr_background_new (rr, gg, bb)); }
    }

    private static void hex16 (string hex, out uint16 r, out uint16 g, out uint16 b) {
        r = (uint16) (whex (hex.substring (1, 2)) * 257);
        g = (uint16) (whex (hex.substring (3, 2)) * 257);
        b = (uint16) (whex (hex.substring (5, 2)) * 257);
    }

    private delegate void Act1 (Pango.Attribute a);

    private double page_top (int page) { return page * (page_h + PAGE_GAP); }
    private double content_top (int page) { return page_top (page) + MARGIN_TOP; }
    private double content_bottom (int page) { return page_top (page) + page_h - MARGIN_BOTTOM; }

    /// Lays the document out on pages.
    public void relayout () {
        reindex ();
        bl = new GenericArray<BlockLayout> ();
        int page = 0;
        double y = content_top (0);
        int[] counters = new int[9];
        for (int bi = 0; bi < doc.blocks.length; bi++) {
            var b = doc.blocks[bi];
            var L = new BlockLayout ();
            L.b = b;
            switch (b.kind) {
            case WKind.PARA: {
                var p = b.para;
                double left = 0, mk = 0;
                if (p.list != WList.NONE) { left = 28 * (p.level + 1); mk = left - 22; }
                else if (p.level > 0) left = 28 * p.level;
                if (p.style == WStyle.QUOTE) left += 24;
                if (p.list == WList.NUMBER) {
                    int lv = clamp_int (p.level, 0, 8);
                    counters[lv]++;
                    for (int k = lv + 1; k < 9; k++) counters[k] = 0;
                } else if (p.list == WList.NONE) for (int k = 0; k < 9; k++) counters[k] = 0;
                var l = layout_of (p, content_w - left - (p.style == WStyle.QUOTE ? 24 : 0));
                l.x = MARGIN_X + left;
                l.in_cell = false;
                l.block = bi;
                l.marker = p.list == WList.BULLET ? (p.level % 2 == 0 ? "•" : "◦") : p.list == WList.NUMBER ? "%d.".printf (counters[clamp_int (p.level, 0, 8)]) : null;
                l.marker_x = MARGIN_X + mk;
                if (y > content_top (page) + 0.5) y += wstyle_before (p.style) * WPT;
                int n = l.line_ly.length;
                l.line_y = new double[n];
                l.line_page = new int[n];
                // a heading's first line stays with the next line
                double need_first = n > 0 ? l.line_h[0] : 0;
                if ((p.style == WStyle.H1 || p.style == WStyle.H2 || p.style == WStyle.H3) && n > 0) need_first += 24 * WPT;
                for (int i = 0; i < n; i++) {
                    double h = l.line_h[i];
                    double need = i == 0 ? need_first : h;
                    if (y + need > content_bottom (page) && y > content_top (page) + 0.5) { page++; y = content_top (page); }
                    l.line_y[i] = y;
                    l.line_page[i] = page;
                    y += h;
                }
                L.y = n > 0 ? l.line_y[0] : y;
                L.page = n > 0 ? l.line_page[0] : page;
                L.h = y - L.y;
                y += wstyle_after (p.style) * WPT;
                break;
            }
            case WKind.TABLE: {
                for (int k = 0; k < 9; k++) counters[k] = 0;
                int cols = b.columns ();
                double cw = content_w / cols;
                L.x = MARGIN_X;
                L.w = content_w;
                L.col_x = new double[cols + 1];
                for (int c = 0; c <= cols; c++) L.col_x[c] = MARGIN_X + c * cw;
                L.row_y = new double[b.rows.length];
                L.row_h = new double[b.rows.length];
                L.row_page = new int[b.rows.length];
                if (y > content_top (page) + 0.5) y += 4;
                L.y = y;
                L.page = page;
                for (int r = 0; r < b.rows.length; r++) {
                    var row = b.rows[r];
                    double rh = 0;
                    for (int c = 0; c < row.length; c++) {
                        var cl = layout_of (row[c], cw - 2 * CELL_PAD);
                        double h = 0;
                        for (int i = 0; i < cl.line_h.length; i++) h += cl.line_h[i];
                        rh = double.max (rh, h);
                    }
                    rh += 2 * CELL_PAD;
                    if (y + rh > content_bottom (page) && y > content_top (page) + 0.5) { page++; y = content_top (page); }
                    L.row_y[r] = y;
                    L.row_h[r] = rh;
                    L.row_page[r] = page;
                    for (int c = 0; c < row.length; c++) {
                        var cl = pl.lookup (row[c]);
                        cl.x = MARGIN_X + c * cw + CELL_PAD;
                        cl.in_cell = true;
                        cl.block = bi;
                        cl.row = r;
                        cl.col = c;
                        cl.cell_x = MARGIN_X + c * cw;
                        cl.cell_w = cw;
                        cl.marker = null;
                        int n = cl.line_ly.length;
                        cl.line_y = new double[n];
                        cl.line_page = new int[n];
                        double ly = y + CELL_PAD;
                        for (int i = 0; i < n; i++) { cl.line_y[i] = ly; cl.line_page[i] = page; ly += cl.line_h[i]; }
                    }
                    y += rh;
                }
                L.h = y - L.y;
                y += 10;
                break;
            }
            case WKind.IMAGE: {
                for (int k = 0; k < 9; k++) counters[k] = 0;
                double w, h;
                wimage_points (b, content_w / WPT, out w, out h);
                w *= WPT;
                h *= WPT;
                double maxh = page_h - MARGIN_TOP - MARGIN_BOTTOM;
                if (h > maxh) { w *= maxh / h; h = maxh; }
                if (y + h > content_bottom (page) && y > content_top (page) + 0.5) { page++; y = content_top (page); }
                L.w = w;
                L.h = h;
                L.y = y;
                L.page = page;
                L.x = b.img_align == WAlign.CENTER ? MARGIN_X + (content_w - w) / 2 : b.img_align == WAlign.RIGHT ? MARGIN_X + content_w - w : MARGIN_X;
                L.texture = texture_of (b);
                y += h + 8;
                break;
            }
            case WKind.RULE:
                for (int k = 0; k < 9; k++) counters[k] = 0;
                if (y + 18 > content_bottom (page)) { page++; y = content_top (page); }
                L.y = y; L.h = 18; L.page = page; L.x = MARGIN_X; L.w = content_w;
                y += 18;
                break;
            case WKind.BREAK:
                L.y = y; L.h = 0; L.page = page;
                page++;
                y = content_top (page);
                break;
            }
            bl.add (L);
        }
        pages = page + 1;
        dirty = false;
    }

    private Gdk.Texture? texture_of (WBlock b) {
        var t = textures.lookup (b);
        if (t != null || b.image == null) return t;
        try { t = Gdk.Texture.from_bytes (b.image); } catch (Error e) { t = null; }
        if (t != null) textures.insert (b, t);
        return t;
    }

    private double doc_h { get { return pages * (page_h + PAGE_GAP) - PAGE_GAP; } }

    // ── size and scrolling ──

    public override Gtk.SizeRequestMode get_request_mode () { return Gtk.SizeRequestMode.CONSTANT_SIZE; }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_base, out int nat_base) {
        if (dirty) relayout ();
        if (o == Gtk.Orientation.HORIZONTAL) min = (int) ((page_w + 2 * PAGE_PAD) * _zoom);
        else min = (int) ((doc_h + 2 * PAGE_PAD) * _zoom);
        nat = min;
        min_base = -1;
        nat_base = -1;
    }

    private double origin_x () {
        double total_w = (page_w + 2 * PAGE_PAD) * _zoom;
        double w = get_width ();
        return total_w < w ? (w - total_w) / 2 : 0;
    }

    private double origin_y () { return 0; }

    /// Widget coordinates to document ones.
    private void to_doc (double wx, double wy, out double dx, out double dy) {
        dx = (wx - origin_x ()) / _zoom - PAGE_PAD;
        dy = (wy - origin_y ()) / _zoom - PAGE_PAD;
    }

    // ── drawing ──

    public override void snapshot (Gtk.Snapshot s) {
        if (dirty) relayout ();
        int w = get_width (), h = get_height ();
        // only what's in view: the widget is as tall as the document
        double vy = _v != null ? _v.value : 0, vh = _v != null && _v.page_size > 0 ? _v.page_size : h;
        double vx = _h != null ? _h.value : 0, vw = _h != null && _h.page_size > 0 ? _h.page_size : w;
        Graphene.Rect all = { { (float) vx, (float) vy }, { (float) double.min (vw, w), (float) double.min (vh, h) } };
        var cr = s.append_cairo (all);
        cr.set_source_rgb (0.165, 0.165, 0.18);
        cr.paint ();
        cr.translate (origin_x () + PAGE_PAD * _zoom, origin_y () + PAGE_PAD * _zoom);
        cr.scale (_zoom, _zoom);
        double top = vy / _zoom - PAGE_PAD, bottom = top + vh / _zoom;
        for (int pg = 0; pg < pages; pg++) {
            double pt = page_top (pg);
            if (pt > bottom || pt + page_h < top) continue;
            // the sheet, with a soft shadow
            cr.set_source_rgba (0, 0, 0, 0.35);
            cr.rectangle (2, pt + 3, page_w, page_h);
            cr.fill ();
            cr.set_source_rgb (1, 1, 1);
            cr.rectangle (0, pt, page_w, page_h);
            cr.fill ();
            draw_page (cr, pg, false);
        }
    }

    /// One page's content at document coordinates (the page's own sheet already drawn). For printing and PDF, `print`
    /// leaves out the cursor, the selection, find's marks and spelling's underlines.
    public void draw_page (Cairo.Context cr, int pg, bool print) {
        if (dirty) relayout ();
        WPos a, b;
        ordered (out a, out b);
        bool has_sel = !print && (a.p != b.p || a.off != b.off);
        int ia = has_sel ? flat_index.lookup (a.p) : -1, ib = has_sel ? flat_index.lookup (b.p) : -1;
        foreach (var L in bl) {
            switch (L.b.kind) {
            case WKind.PARA:
                draw_para (cr, L.b.para, pg, print, has_sel, ia, ib, a, b);
                break;
            case WKind.TABLE:
                cr.set_source_rgb (0.45, 0.45, 0.48);
                cr.set_line_width (0.8);
                for (int r = 0; r < L.row_y.length; r++) {
                    if (L.row_page[r] != pg) continue;
                    var row = L.b.rows[r];
                    if (r == 0 && L.b.header_row) { cr.set_source_rgb (0.94, 0.94, 0.95); cr.rectangle (L.x, L.row_y[r], L.w, L.row_h[r]); cr.fill (); cr.set_source_rgb (0.45, 0.45, 0.48); }
                    for (int c = 0; c < row.length; c++) {
                        cr.rectangle (L.col_x[c] + 0.4, L.row_y[r] + 0.4, L.col_x[c + 1] - L.col_x[c], L.row_h[r]);
                        cr.stroke ();
                    }
                    foreach (var cell in row) draw_para (cr, cell, pg, print, has_sel, ia, ib, a, b);
                }
                break;
            case WKind.IMAGE:
                if (L.page != pg) break;
                if (L.texture != null) {
                    cr.save ();
                    cr.translate (L.x, L.y);
                    cr.scale (L.w / L.texture.width, L.h / L.texture.height);
                    var surf = texture_surface (L.texture);
                    if (surf != null) { cr.set_source_surface (surf, 0, 0); cr.paint (); }
                    cr.restore ();
                } else {
                    cr.set_source_rgb (0.7, 0.7, 0.7);
                    cr.rectangle (L.x, L.y, L.w, L.h);
                    cr.stroke ();
                }
                if (!print && picked == L.b) {
                    cr.set_source_rgb (0.1, 0.45, 0.91);
                    cr.set_line_width (2);
                    cr.rectangle (L.x - 1, L.y - 1, L.w + 2, L.h + 2);
                    cr.stroke ();
                }
                break;
            case WKind.RULE:
                if (L.page != pg) break;
                cr.set_source_rgb (picked == L.b && !print ? 0.1 : 0.47, picked == L.b && !print ? 0.45 : 0.47, picked == L.b && !print ? 0.91 : 0.47);
                cr.set_line_width (picked == L.b && !print ? 2 : 0.8);
                cr.move_to (L.x, L.y + 9);
                cr.line_to (L.x + L.w, L.y + 9);
                cr.stroke ();
                break;
            case WKind.BREAK:
                if (L.page != pg || print) break;
                cr.set_source_rgb (0.6, 0.6, 0.62);
                cr.set_line_width (0.8);
                cr.set_dash ({ 3, 3 }, 0);
                cr.move_to (MARGIN_X, L.y + 6);
                cr.line_to (MARGIN_X + content_w, L.y + 6);
                cr.stroke ();
                cr.set_dash (null, 0);
                small_text (cr, "Page break", page_w / 2, L.y + 10, 0.55);
                break;
            }
        }
        if (doc.page_numbers) small_text (cr, (pg + 1).to_string (), page_w / 2, page_top (pg) + page_h - MARGIN_BOTTOM / 2 - 6, 0.4);
        // the cursor
        if (!print && has_focus && caret_on && !has_sel && picked == null && caret.p != null) {
            double x, y, h;
            int cpg;
            caret_rect (caret, out x, out y, out h, out cpg);
            if (cpg == pg) {
                cr.set_source_rgb (0.1, 0.1, 0.12);
                cr.rectangle (Math.round (x * _zoom) / _zoom, y, 1.5 / _zoom, h);
                cr.fill ();
            }
        }
    }

    private HashTable<Gdk.Texture, Cairo.ImageSurface> surfaces = new HashTable<Gdk.Texture, Cairo.ImageSurface> (direct_hash, direct_equal);

    private Cairo.ImageSurface? texture_surface (Gdk.Texture t) {
        var s = surfaces.lookup (t);
        if (s != null) return s;
        s = new Cairo.ImageSurface (Cairo.Format.ARGB32, t.width, t.height);
        s.flush ();
        unowned uchar[] data = s.get_data ();
        data.length = s.get_stride () * t.height;
        t.download ((uint8[]) data, s.get_stride ());
        s.mark_dirty ();
        surfaces.insert (t, s);
        return s;
    }

    private void small_text (Cairo.Context cr, string t, double cx, double y, double grey) {
        var lay = new Pango.Layout (pctx);
        var fd = Pango.FontDescription.from_string ("Noto Sans 8");
        lay.set_font_description (fd);
        lay.set_text (t, -1);
        int w, h;
        lay.get_pixel_size (out w, out h);
        cr.set_source_rgb (grey, grey, grey + 0.02);
        cr.move_to (cx - w / 2.0, y);
        Pango.cairo_show_layout (cr, lay);
    }

    private void draw_para (Cairo.Context cr, WPara p, int pg, bool print, bool has_sel, int ia, int ib, WPos a, WPos b) {
        var l = pl.lookup (p);
        if (l == null || l.layout == null) return;
        int idx = flat_index.lookup (p);
        bool on_page = false;
        foreach (var lp in l.line_page) if (lp == pg) on_page = true;
        if (!on_page) return;
        unowned SList<Pango.LayoutLine> lines = l.layout.get_lines_readonly ();
        int i = 0;
        // the selection behind the text
        int s0 = -1, s1 = -1;
        if (has_sel && idx >= ia && idx <= ib) {
            s0 = idx == ia ? a.off : 0;
            s1 = idx == ib ? b.off : p.length () + (idx < ib ? 1 : 0);
        }
        var sp = print || check_word == null ? null : spell_of (p);
        foreach (unowned Pango.LayoutLine line in lines) {
            if (i >= l.line_y.length) break;
            if (l.line_page[i] != pg) { i++; continue; }
            double ly = l.line_y[i];
            // find's marks and the selection
            if (!print) {
                for (int m = 0; m < match_p.length; m++) {
                    if (match_p[m] != p) continue;
                    ranges (cr, line, l, ly, i, match_s[m], match_e[m], m == match_cur ? 0xFF9F43 : 0xFFE08A, 1);
                }
                if (s0 >= 0) ranges (cr, line, l, ly, i, s0, s1, 0x9EC3FF, 0.9);
            }
            if (i == 0 && l.marker != null) {
                var mk = new Pango.Layout (pctx);
                mk.set_font_description (l.layout.get_font_description ());
                mk.set_text (l.marker, -1);
                cr.set_source_rgb (0.11, 0.11, 0.12);
                cr.move_to (l.marker_x, ly);
                Pango.cairo_show_layout (cr, mk);
            }
            cr.set_source_rgb (0.11, 0.11, 0.12);
            // a line drawn on its own starts at the point it's given, whatever the paragraph's alignment
            cr.move_to (l.x + l.line_x[i], ly + (line_baseline (l, i)));
            Pango.cairo_show_layout_line (cr, line);
            if (sp != null) {
                for (int k = 0; k + 1 < sp.spans.length; k += 2) squiggle (cr, line, l, ly, i, sp.spans[k], sp.spans[k + 1]);
            }
            i++;
        }
    }

    private double line_baseline (ParaLayout l, int i) {
        var iter = l.layout.get_iter ();
        for (int k = 0; k < i; k++) iter.next_line ();
        return iter.get_baseline () / (double) Pango.SCALE - l.line_ly[i];
    }

    private void ranges (Cairo.Context cr, Pango.LayoutLine line, ParaLayout l, double ly, int i, int start, int end, uint rgb, double alpha) {
        int ls = line.start_index, le = line.start_index + line.length;
        if (end < ls || start > le) return;
        int[] xr;
        line.get_x_ranges (int.max (start, ls), int.min (end, le), out xr);
        // the array's length is the number of ranges; each is two numbers
        xr.length = xr.length * 2;
        cr.set_source_rgba (((rgb >> 16) & 255) / 255.0, ((rgb >> 8) & 255) / 255.0, (rgb & 255) / 255.0, alpha);
        for (int k = 0; k + 1 < xr.length; k += 2) {
            // these count from the paragraph's left, so its alignment is in them already
            double x0 = l.x + xr[k] / (double) Pango.SCALE, x1 = l.x + xr[k + 1] / (double) Pango.SCALE;
            if (end > le && k + 2 >= xr.length) x1 += 4;
            cr.rectangle (x0, ly, double.max (x1 - x0, 2), l.line_h[i]);
        }
        cr.fill ();
    }

    private void squiggle (Cairo.Context cr, Pango.LayoutLine line, ParaLayout l, double ly, int i, int start, int end) {
        int ls = line.start_index, le = line.start_index + line.length;
        if (end <= ls || start >= le) return;
        int[] xr;
        line.get_x_ranges (int.max (start, ls), int.min (end, le), out xr);
        // the array's length is the number of ranges; each is two numbers
        xr.length = xr.length * 2;
        double base_y = ly + line_baseline (l, i) + 2.5;
        cr.set_source_rgb (0.85, 0.1, 0.15);
        cr.set_line_width (1);
        for (int k = 0; k + 1 < xr.length; k += 2) {
            double x0 = l.x + xr[k] / (double) Pango.SCALE, x1 = l.x + xr[k + 1] / (double) Pango.SCALE;
            cr.move_to (x0, base_y);
            bool up = true;
            for (double x = x0 + 2; x <= x1; x += 2) { cr.line_to (x, base_y + (up ? -1.5 : 0)); up = !up; }
            cr.stroke ();
        }
    }

    // ── positions ──

    private void caret_rect (WPos pos, out double x, out double y, out double h, out int page) {
        x = 0; y = 0; h = 16; page = 0;
        var l = pl.lookup (pos.p);
        if (l == null || l.layout == null) return;
        int line, xpos;
        l.layout.index_to_line_x (clamp_int (pos.off, 0, pos.p.length ()), false, out line, out xpos);
        line = clamp_int (line, 0, l.line_y.length - 1);
        if (l.line_y.length == 0) return;
        // counted from the line's own start
        x = l.x + l.line_x[line] + xpos / (double) Pango.SCALE;
        y = l.line_y[line];
        h = l.line_h[line];
        page = l.line_page[line];
    }

    /// The place under a point in document coordinates.
    private WPos hit (double dx, double dy, out WBlock? whole) {
        whole = null;
        // pictures and lines are picked whole
        foreach (var L in bl) {
            if ((L.b.kind == WKind.IMAGE || L.b.kind == WKind.RULE) && dx >= L.x && dx <= L.x + L.w && dy >= L.y && dy <= L.y + L.h) whole = L.b;
        }
        // the paragraph whose line is nearest, in a table the cell under the point
        WPara? best = null;
        int best_line = 0;
        double best_d = double.MAX;
        foreach (var p in flat) {
            var l = pl.lookup (p);
            if (l == null) continue;
            if (l.in_cell && (dx < l.cell_x || dx > l.cell_x + l.cell_w)) {
                // only when the point is in the cell's column; else it counts less
                for (int i = 0; i < l.line_y.length; i++) {
                    double d = dist (dy, l.line_y[i], l.line_h[i]) + 10000;
                    if (d < best_d) { best_d = d; best = p; best_line = i; }
                }
                continue;
            }
            for (int i = 0; i < l.line_y.length; i++) {
                double d = dist (dy, l.line_y[i], l.line_h[i]);
                if (d < best_d) { best_d = d; best = p; best_line = i; }
            }
        }
        if (best == null) return wpos (flat[0], 0);
        var bl2 = pl.lookup (best);
        int index, trailing;
        bl2.layout.xy_to_index ((int) ((dx - bl2.x) * Pango.SCALE), (int) ((bl2.line_ly[best_line] + bl2.line_h[best_line] / 2) * Pango.SCALE), out index, out trailing);
        var t = best.text ();
        int off = index;
        for (int k = 0; k < trailing && off < t.length; k++) { unichar c = 0; t.get_next_char (ref off, out c); }
        return wpos (best, clamp_int (off, 0, t.length));
    }

    private static double dist (double y, double top, double h) {
        if (y < top) return top - y;
        if (y > top + h) return y - top - h;
        return 0;
    }

    private void ordered (out WPos a, out WPos b) {
        int ic = caret.p != null ? flat_index.lookup (caret.p) : 0, ian = anchor.p != null ? flat_index.lookup (anchor.p) : 0;
        if (ic < ian || (ic == ian && caret.off < anchor.off)) { a = caret; b = anchor; }
        else { a = anchor; b = caret; }
    }

    public bool has_selection { get { return caret.p != anchor.p || caret.off != anchor.off; } }

    public WPara? caret_para { get { return caret.p; } }
    public int caret_offset { get { return caret.off; } }

    /// The block a paragraph is in, and where in a table.
    public WBlock? block_of (WPara? p, out int row, out int col) {
        row = -1;
        col = -1;
        if (p == null) return null;
        var l = pl.lookup (p);
        if (l == null) return null;
        row = l.in_cell ? l.row : -1;
        col = l.in_cell ? l.col : -1;
        return l.block >= 0 && l.block < doc.blocks.length ? doc.blocks[l.block] : null;
    }

    private void set_caret (WPos p, bool extend, bool keep_goal = false) {
        caret = p;
        if (!extend) anchor = p;
        picked = null;
        if (!keep_goal) goal_x = -1;
        pending = null;
        caret_on = true;
        reveal ();
        queue_draw ();
        selection_changed ();
    }

    public void reveal () {
        if (_v == null || caret.p == null) return;
        if (dirty) relayout ();
        double x, y, h;
        int pg;
        caret_rect (caret, out x, out y, out h, out pg);
        double top = (y + PAGE_PAD) * _zoom, bottom = (y + h + PAGE_PAD) * _zoom;
        if (top < _v.value + 20) _v.value = double.max (0, top - 40);
        else if (bottom > _v.value + _v.page_size - 20) _v.value = bottom - _v.page_size + 40;
    }

    // ── the pointer ──

    private int clicks;

    private void on_press (Gtk.GestureClick g, int n, double x, double y) {
        grab_focus ();
        double dx, dy;
        to_doc (x, y, out dx, out dy);
        WBlock? whole;
        var pos = hit (dx, dy, out whole);
        uint button = g.get_current_button ();
        var st = g.get_current_event_state ();
        if (button == Gdk.BUTTON_SECONDARY) {
            WPara? wp = null;
            int ws = 0, we = 0;
            string? word = null;
            if (!has_selection) { set_caret (pos, false); }
            if (pos.p != null) { word = word_at (pos, out ws, out we); wp = pos.p; }
            context_menu (x, y, word, wp, ws, we);
            return;
        }
        if (whole != null) {
            picked = whole;
            queue_draw ();
            selection_changed ();
            return;
        }
        clicks = n;
        if (n == 2) { select_word (pos); return; }
        if (n >= 3) { set_caret (wpos (pos.p, 0), false); caret = wpos (pos.p, pos.p.length ()); queue_draw (); selection_changed (); return; }
        if ((st & Gdk.ModifierType.CONTROL_MASK) != 0) {
            var r = pos.p != null ? pos.p.run_at (pos.off) : null;
            if (r != null && r.link != null) { link_activated (r.link); return; }
        }
        set_caret (pos, (st & Gdk.ModifierType.SHIFT_MASK) != 0);
    }

    private void on_drag (Gtk.GestureDrag g, double ox, double oy) {
        if (clicks > 1 || picked != null) return;
        double sx, sy;
        g.get_start_point (out sx, out sy);
        double dx, dy;
        to_doc (sx + ox, sy + oy, out dx, out dy);
        WBlock? whole;
        var pos = hit (dx, dy, out whole);
        caret = pos;
        caret_on = true;
        reveal ();
        queue_draw ();
        selection_changed ();
    }

    private static bool word_char (unichar c) { return c.isalnum () || c == '\'' || c == '’' || c == '-' || c == '_'; }

    public string? word_at (WPos pos, out int start, out int end) {
        var t = pos.p.text ();
        start = clamp_int (pos.off, 0, t.length);
        end = start;
        while (start > 0) {
            int k = start;
            unichar c = 0;
            t.get_prev_char (ref k, out c);
            if (!word_char (c)) break;
            start = k;
        }
        while (end < t.length) {
            int k = end;
            unichar c = 0;
            t.get_next_char (ref k, out c);
            if (!word_char (c)) break;
            end = k;
        }
        return end > start ? t.substring (start, end - start) : null;
    }

    private void select_word (WPos pos) {
        int s, e;
        word_at (pos, out s, out e);
        anchor = wpos (pos.p, s);
        caret = wpos (pos.p, e);
        picked = null;
        queue_draw ();
        selection_changed ();
    }

    public void select_all () {
        anchor = wpos (flat[0], 0);
        var last = flat[flat.length - 1];
        caret = wpos (last, last.length ());
        picked = null;
        queue_draw ();
        selection_changed ();
    }

    public void select_range (WPara p, int s, int e) {
        anchor = wpos (p, s);
        caret = wpos (p, e);
        picked = null;
        reveal ();
        queue_draw ();
        selection_changed ();
    }

    /// All of the paragraphs from one to another.
    public void select_between (WPara from, WPara to) {
        anchor = wpos (from, 0);
        caret = wpos (to, to.length ());
        picked = null;
        queue_draw ();
        selection_changed ();
    }

    // ── keys ──

    private bool on_key (uint key, uint code, Gdk.ModifierType mods) {
        bool ctrl = (mods & Gdk.ModifierType.CONTROL_MASK) != 0, shift = (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
        caret_on = true;
        switch (key) {
        case Gdk.Key.Left: case Gdk.Key.KP_Left: move_h (-1, ctrl, shift); return true;
        case Gdk.Key.Right: case Gdk.Key.KP_Right: move_h (1, ctrl, shift); return true;
        case Gdk.Key.Up: case Gdk.Key.KP_Up: move_v (-1, shift, false); return true;
        case Gdk.Key.Down: case Gdk.Key.KP_Down: move_v (1, shift, false); return true;
        case Gdk.Key.Page_Up: move_v (-1, shift, true); return true;
        case Gdk.Key.Page_Down: move_v (1, shift, true); return true;
        case Gdk.Key.Home: case Gdk.Key.KP_Home:
            if (ctrl) set_caret (wpos (flat[0], 0), shift); else line_edge (true, shift);
            return true;
        case Gdk.Key.End: case Gdk.Key.KP_End:
            if (ctrl) { var l = flat[flat.length - 1]; set_caret (wpos (l, l.length ()), shift); } else line_edge (false, shift);
            return true;
        case Gdk.Key.BackSpace: backspace (ctrl); return true;
        case Gdk.Key.Delete: case Gdk.Key.KP_Delete: delete_forward (ctrl); return true;
        case Gdk.Key.Return: case Gdk.Key.KP_Enter:
            if (shift) type_text ("\n"); else enter ();
            return true;
        case Gdk.Key.Tab: tab (false); return true;
        case Gdk.Key.ISO_Left_Tab: tab (true); return true;
        default: break;
        }
        if (ctrl) {
            switch (Gdk.keyval_to_lower (key)) {
            case Gdk.Key.a: select_all (); return true;
            case Gdk.Key.c: copy (); return true;
            case Gdk.Key.x: cut (); return true;
            case Gdk.Key.v: paste (); return true;
            case Gdk.Key.z: if (shift) redo (); else undo (); return true;
            case Gdk.Key.y: redo (); return true;
            case Gdk.Key.b: toggle ("bold"); return true;
            case Gdk.Key.i: toggle ("italic"); return true;
            case Gdk.Key.u: toggle ("underline"); return true;
            default: break;
            }
        }
        return false;
    }

    private void move_h (int dir, bool word, bool extend) {
        if (picked != null) { picked = null; queue_draw (); }
        if (!extend && has_selection) {
            WPos a, b;
            ordered (out a, out b);
            set_caret (dir < 0 ? a : b, false);
            return;
        }
        var p = caret.p;
        var t = p.text ();
        int off = caret.off;
        if (dir < 0) {
            if (off == 0) { int i = flat_index.lookup (p); if (i > 0) { var q = flat[i - 1]; set_caret (wpos (q, q.length ()), extend); } return; }
            if (word) { off = word_left (t, off); }
            else { unichar c = 0; t.get_prev_char (ref off, out c); }
        } else {
            if (off >= t.length) { int i = flat_index.lookup (p); if (i + 1 < flat.length) set_caret (wpos (flat[i + 1], 0), extend); return; }
            if (word) { off = word_right (t, off); }
            else { unichar c = 0; t.get_next_char (ref off, out c); }
        }
        set_caret (wpos (p, off), extend);
    }

    private static int word_left (string t, int off) {
        unichar c = 0;
        int k = off;
        while (k > 0) { int j = k; t.get_prev_char (ref j, out c); if (word_char (c)) break; k = j; }
        while (k > 0) { int j = k; t.get_prev_char (ref j, out c); if (!word_char (c)) break; k = j; }
        return k;
    }

    private static int word_right (string t, int off) {
        unichar c = 0;
        int k = off;
        while (k < t.length) { int j = k; t.get_next_char (ref j, out c); if (word_char (c)) break; k = j; }
        while (k < t.length) { int j = k; t.get_next_char (ref j, out c); if (!word_char (c)) break; k = j; }
        return k;
    }

    private void move_v (int dir, bool extend, bool page) {
        if (dirty) relayout ();
        double x, y, h;
        int pg;
        caret_rect (caret, out x, out y, out h, out pg);
        if (goal_x < 0) goal_x = x;
        double step = page ? (_v != null ? _v.page_size / _zoom * 0.9 : 600) : h * 0.6 + 2;
        double ty = dir < 0 ? y - step : y + h + step;
        if (!page) ty = dir < 0 ? y - 3 : y + h + 3;
        WBlock? whole;
        var pos = hit (goal_x, ty, out whole);
        // the same line again: past the start or the end
        if (pos.p == caret.p && pos.off == caret.off) {
            if (dir < 0) pos = wpos (flat[0], 0);
            else { var l = flat[flat.length - 1]; pos = wpos (l, l.length ()); }
        }
        double keep = goal_x;
        set_caret (pos, extend, true);
        goal_x = keep;
    }

    private void line_edge (bool start, bool extend) {
        var l = pl.lookup (caret.p);
        if (l == null) return;
        int line, xp;
        l.layout.index_to_line_x (caret.off, false, out line, out xp);
        unowned Pango.LayoutLine? ll = l.layout.get_line_readonly (line);
        if (ll == null) return;
        int off = start ? ll.start_index : ll.start_index + ll.length;
        var t = caret.p.text ();
        // the end of a wrapped line is before its space, not after
        if (!start && off < t.length && off > ll.start_index) { int k = off; unichar c = 0; t.get_prev_char (ref k, out c); if (c == ' ' || c == '\n') off = k; }
        set_caret (wpos (caret.p, clamp_int (off, 0, t.length)), extend);
    }

    // ── undo ──

    private Snap capture () {
        var s = new Snap ();
        s.doc = doc.copy ();
        s.caret_i = caret.p != null ? flat_index.lookup (caret.p) : 0;
        s.caret_off = caret.off;
        s.anchor_i = anchor.p != null ? flat_index.lookup (anchor.p) : 0;
        s.anchor_off = anchor.off;
        return s;
    }

    /// Before each change: a step to go back to, typing gathered into one step a second.
    private void push (string kind) {
        var now = get_monotonic_time ();
        if (kind == "type" && last_kind == "type" && now - last_at < 1000000) { last_at = now; return; }
        last_kind = kind;
        last_at = now;
        undo_list.add (capture ());
        if (undo_list.length > 200) undo_list.remove_index (0);
        redo_list = new GenericArray<Snap> ();
    }

    private void restore (Snap s) {
        doc = s.doc;
        pl.remove_all ();
        marks.remove_all ();
        picked = null;
        relayout ();
        var ci = clamp_int (s.caret_i, 0, flat.length - 1), ai = clamp_int (s.anchor_i, 0, flat.length - 1);
        caret = wpos (flat[ci], clamp_int (s.caret_off, 0, flat[ci].length ()));
        anchor = wpos (flat[ai], clamp_int (s.anchor_off, 0, flat[ai].length ()));
        after_change ();
    }

    public bool can_undo { get { return undo_list.length > 0; } }
    public bool can_redo { get { return redo_list.length > 0; } }

    public void undo () {
        if (undo_list.length == 0) return;
        redo_list.add (capture ());
        var s = undo_list[undo_list.length - 1];
        undo_list.remove_index (undo_list.length - 1);
        last_kind = "";
        restore (s);
    }

    public void redo () {
        if (redo_list.length == 0) return;
        undo_list.add (capture ());
        var s = redo_list[redo_list.length - 1];
        redo_list.remove_index (redo_list.length - 1);
        last_kind = "";
        restore (s);
    }

    private void after_change () {
        modified = true;
        dirty = true;
        relayout ();
        if (caret.p == null || !flat_index.contains (caret.p)) caret = wpos (flat[0], 0);
        if (anchor.p == null || !flat_index.contains (anchor.p)) anchor = caret;
        caret.off = clamp_int (caret.off, 0, caret.p.length ());
        anchor.off = clamp_int (anchor.off, 0, anchor.p.length ());
        queue_resize ();
        queue_draw ();
        refresh_find ();
        reveal ();
        changed ();
        selection_changed ();
    }

    // ── editing ──

    private WRun typing_format () {
        if (pending != null) return pending.copy ();
        return caret.p.format_at (caret.off);
    }

    public void type_text (string text) {
        if (text == "" || caret.p == null) return;
        push ("type");
        var fmt = typing_format ();
        if (picked != null) delete_picked ();
        if (has_selection) delete_selection_core ();
        // a table cell is one paragraph: a pasted line break stays a line break
        caret.p.insert (caret.off, text, fmt);
        caret.off += text.length;
        anchor = caret;
        pending = null;
        after_change ();
        // "- " or "1. " at the start of a paragraph makes a list
        var p = caret.p;
        int br, bc;
        var block = block_of (p, out br, out bc);
        if (block != null && block.kind == WKind.PARA && p.list == WList.NONE && text == " ") {
            var t = p.text ();
            if (t == "- " || t == "* ") { p.remove_range (0, 2); p.list = WList.BULLET; caret.off = 0; anchor = caret; after_change (); }
            else if (t == "1. ") { p.remove_range (0, 3); p.list = WList.NUMBER; caret.off = 0; anchor = caret; after_change (); }
        }
    }

    private void delete_picked () {
        int i = doc.blocks.find (picked) ? index_of_block (picked) : -1;
        if (i >= 0) {
            doc.blocks.remove_index (i);
            doc.ensure_valid ();
            relayout ();
            var next = i < doc.blocks.length ? first_para_from (i) : flat[flat.length - 1];
            caret = wpos (next, 0);
            anchor = caret;
        }
        picked = null;
    }

    private int index_of_block (WBlock b) {
        for (int i = 0; i < doc.blocks.length; i++) if (doc.blocks[i] == b) return i;
        return -1;
    }

    private WPara first_para_from (int bi) {
        for (int i = bi; i < doc.blocks.length; i++) {
            var b = doc.blocks[i];
            if (b.kind == WKind.PARA) return b.para;
            if (b.kind == WKind.TABLE) return b.rows[0][0];
        }
        return flat[flat.length - 1];
    }

    /// Takes out what's selected; the caret where it began.
    private void delete_selection_core () {
        WPos a, b;
        ordered (out a, out b);
        if (a.p == b.p) {
            a.p.remove_range (a.off, b.off - a.off);
            caret = a;
            anchor = a;
            return;
        }
        int ra, ca, rb, cb;
        var ba = block_of (a.p, out ra, out ca);
        var bb = block_of (b.p, out rb, out cb);
        int ia = flat_index.lookup (a.p), ib = flat_index.lookup (b.p);
        // the text of every paragraph between, cleared (cells keep their place)
        for (int i = ia; i <= ib; i++) {
            var p = flat[i];
            int s = i == ia ? a.off : 0, e = i == ib ? b.off : p.length ();
            p.remove_range (s, e - s);
        }
        if (ba != null && bb != null && ba.kind == WKind.PARA && bb.kind == WKind.PARA) {
            // two paragraphs become one; the blocks between go (a table only when wholly selected)
            int i0 = index_of_block (ba), i1 = index_of_block (bb);
            a.p.append (b.p);
            for (int i = i1; i > i0; i--) doc.blocks.remove_index (i);
        } else {
            // from or into a table: whole blocks wholly between go
            int i0 = index_of_block (ba), i1 = index_of_block (bb);
            for (int i = i1 - 1; i > i0; i--) doc.blocks.remove_index (i);
        }
        doc.ensure_valid ();
        caret = a;
        anchor = a;
        relayout ();
    }

    public void delete_selection () {
        if (!has_selection && picked == null) return;
        push ("delete");
        if (picked != null) delete_picked (); else delete_selection_core ();
        after_change ();
    }

    private void backspace (bool word) {
        if (picked != null || has_selection) { delete_selection (); return; }
        var p = caret.p;
        int r, c;
        var block = block_of (p, out r, out c);
        if (caret.off > 0) {
            push ("type");
            var t = p.text ();
            int off = caret.off;
            if (word) off = word_left (t, off);
            else { unichar ch = 0; t.get_prev_char (ref off, out ch); }
            p.remove_range (off, caret.off - off);
            caret.off = off;
            anchor = caret;
            after_change ();
            return;
        }
        // at the start: a list item stops being one, an indent goes, else join the paragraph before
        if (p.list != WList.NONE || (p.level > 0 && r < 0)) {
            push ("format");
            if (p.list != WList.NONE) p.list = WList.NONE; else p.level--;
            p.touch ();
            after_change ();
            return;
        }
        if (r >= 0) return;
        int bi = index_of_block (block);
        if (bi <= 0) return;
        var prev = doc.blocks[bi - 1];
        push ("delete");
        if (prev.kind == WKind.PARA) {
            int at = prev.para.length ();
            prev.para.append (p);
            doc.blocks.remove_index (bi);
            caret = wpos (prev.para, at);
            anchor = caret;
        } else if (prev.kind == WKind.TABLE) {
            var last = prev.rows[prev.rows.length - 1];
            var cell = last[last.length - 1];
            if (p.length () == 0) doc.blocks.remove_index (bi);
            caret = wpos (cell, cell.length ());
            anchor = caret;
        } else {
            doc.blocks.remove_index (bi - 1);
        }
        after_change ();
    }

    private void delete_forward (bool word) {
        if (picked != null || has_selection) { delete_selection (); return; }
        var p = caret.p;
        var t = p.text ();
        if (caret.off < t.length) {
            push ("type");
            int off = caret.off;
            if (word) off = word_right (t, off);
            else { unichar ch = 0; t.get_next_char (ref off, out ch); }
            p.remove_range (caret.off, off - caret.off);
            after_change ();
            return;
        }
        int r, c;
        var block = block_of (p, out r, out c);
        if (r >= 0) return;
        int bi = index_of_block (block);
        if (bi + 1 >= doc.blocks.length) return;
        var next = doc.blocks[bi + 1];
        push ("delete");
        if (next.kind == WKind.PARA) { p.append (next.para); doc.blocks.remove_index (bi + 1); }
        else if (next.kind != WKind.TABLE) doc.blocks.remove_index (bi + 1);
        doc.ensure_valid ();
        after_change ();
    }

    private void enter () {
        push ("split");
        if (picked != null) delete_picked ();
        if (has_selection) delete_selection_core ();
        var p = caret.p;
        int r, c;
        var block = block_of (p, out r, out c);
        if (r >= 0) {
            // in a table: a line break in the cell
            p.insert (caret.off, "\n", p.format_at (caret.off));
            caret.off++;
            anchor = caret;
            after_change ();
            return;
        }
        // an empty list item ends the list
        if (p.list != WList.NONE && p.length () == 0) { p.list = WList.NONE; p.level = 0; p.touch (); after_change (); return; }
        var fmt = typing_format ();
        var tail = p.split_at (caret.off);
        // after a heading comes body text
        if ((p.style == WStyle.H1 || p.style == WStyle.H2 || p.style == WStyle.H3) && tail.length () == 0) tail.style = WStyle.NORMAL;
        int bi = index_of_block (block);
        doc.blocks.insert (bi + 1, new WBlock.of (tail));
        caret = wpos (tail, 0);
        anchor = caret;
        if (tail.length () == 0) { fmt.link = null; pending = fmt.plain () ? null : fmt; }
        var keep = pending;
        after_change ();
        pending = keep;
    }

    private void tab (bool back) {
        var p = caret.p;
        int r, c;
        var block = block_of (p, out r, out c);
        if (r >= 0) {
            // through the cells; past the last one, a new row
            int idx = r * block.columns () + c + (back ? -1 : 1);
            int cols = block.columns ();
            if (idx < 0) return;
            if (idx >= block.rows.length * cols) { push ("table"); var row = new GenericArray<WPara> (); for (int k = 0; k < cols; k++) row.add (new WPara ()); block.rows.add (row); after_change (); }
            var cell = block.rows[idx / cols][idx % cols];
            set_caret (wpos (cell, 0), false);
            caret = wpos (cell, cell.length ());
            anchor = wpos (cell, 0);
            queue_draw ();
            return;
        }
        if (p.list != WList.NONE || back) { indent (back ? -1 : 1); return; }
        type_text ("\t");
    }

    // ── formats ──

    /// Each paragraph the selection touches (the caret's alone, when nothing's selected).
    public GenericArray<WPara> selected_paras () {
        var list = new GenericArray<WPara> ();
        WPos a, b;
        ordered (out a, out b);
        if (a.p == null) return list;
        int ia = flat_index.lookup (a.p), ib = flat_index.lookup (b.p);
        for (int i = ia; i <= ib; i++) list.add (flat[i]);
        return list;
    }

    /// The selected words, a piece for each paragraph that has any, without the spaces around them.
    public GenericArray<WPiece> selected_pieces () {
        var list = new GenericArray<WPiece> ();
        if (!has_selection) return list;
        WPos a, b;
        ordered (out a, out b);
        int ia = flat_index.lookup (a.p), ib = flat_index.lookup (b.p);
        for (int i = ia; i <= ib; i++) {
            var t = flat[i].text ();
            int s = i == ia ? a.off : 0, e = i == ib ? b.off : t.length;
            var part = t.substring (s, e - s);
            var words = part.strip ();
            if (words == "") continue;
            var piece = new WPiece ();
            piece.para = flat[i];
            piece.start = s + part.index_of (words);
            piece.text = words;
            list.add (piece);
        }
        return list;
    }

    /// Whether the pieces are still in the document as they were taken.
    public bool pieces_current (GenericArray<WPiece> pieces) {
        foreach (var p in pieces) {
            if (!flat_index.contains (p.para)) return false;
            var t = p.para.text ();
            if (p.start + p.text.length > t.length || t.substring (p.start, p.text.length) != p.text) return false;
        }
        return true;
    }

    /// Puts texts in the pieces' places, one for one, changing only the words that differ; one step to undo. The new
    /// text is left selected. False, and nothing changed, when the document has moved on.
    public bool revise_pieces (GenericArray<WPiece> pieces, string[] texts) {
        if (pieces.length == 0 || texts.length != pieces.length || !pieces_current (pieces)) return false;
        push ("revise");
        picked = null;
        for (int i = 0; i < texts.length; i++)
            revision_apply (pieces[i].para, pieces[i].start, revision_edits (pieces[i].text, texts[i]));
        int last = texts.length - 1;
        anchor = wpos (pieces[0].para, pieces[0].start);
        caret = wpos (pieces[last].para, pieces[last].start + texts[last].length);
        after_change ();
        return true;
    }

    /// Applies f to each run in the selection; with nothing selected, to what typing will be.
    public void format_runs (string kind, owned WRunFn f) {
        if (!has_selection) {
            if (pending == null) pending = typing_format ();
            f (pending);
            selection_changed ();
            return;
        }
        push (kind);
        WPos a, b;
        ordered (out a, out b);
        int ia = flat_index.lookup (a.p), ib = flat_index.lookup (b.p);
        for (int i = ia; i <= ib; i++) {
            var p = flat[i];
            int s = i == ia ? a.off : 0, e = i == ib ? b.off : p.length ();
            p.format (s, e - s, (r) => f (r));
        }
        after_change ();
    }

    public bool flag_on (string what) {
        if (caret.p == null) return false;
        if (!has_selection) return run_flag (pending ?? caret.p.format_at (caret.off), what);
        WPos a, b;
        ordered (out a, out b);
        int ia = flat_index.lookup (a.p), ib = flat_index.lookup (b.p);
        bool any = false;
        for (int i = ia; i <= ib; i++) {
            var p = flat[i];
            int s = i == ia ? a.off : 0, e = i == ib ? b.off : p.length ();
            if (e <= s) continue;
            any = true;
            if (!p.all_have (s, e, what)) return false;
        }
        return any;
    }

    public void toggle (string what) {
        bool on = !flag_on (what);
        format_runs (what, (r) => set_run_flag (r, what, on));
    }

    /// The format at the caret (or the start of the selection), for the tool row.
    public WRun current_format () {
        if (caret.p == null) return new WRun ();
        if (!has_selection) return pending ?? caret.p.format_at (caret.off);
        WPos a, b;
        ordered (out a, out b);
        return a.p.run_at (a.off) ?? a.p.format_at (a.off);
    }

    public void clear_formatting () {
        format_runs ("format", (r) => {
            r.bold = false; r.italic = false; r.underline = false; r.strike = false; r.sup = false; r.sub = false;
            r.font = null; r.size = 0; r.color = null; r.highlight = null;
        });
    }

    public void set_paras (string kind, owned ParaFn f) {
        push (kind);
        foreach (var p in selected_paras ()) { f (p); p.touch (); }
        after_change ();
    }

    public delegate void ParaFn (WPara p);

    public void set_style (WStyle s) {
        set_paras ("style", (p) => {
            p.style = s;
            if (s != WStyle.NORMAL) p.list = WList.NONE;
            // a heading's own boldness and size are the style's
            if (s != WStyle.NORMAL) foreach (var r in p.runs) { r.size = 0; if (wstyle_bold (s)) r.bold = false; }
        });
    }

    public void set_align (WAlign a) { set_paras ("align", (p) => { p.align = a; }); }

    public void set_spacing (double s) { set_paras ("spacing", (p) => { p.spacing = s; }); }

    public void toggle_list (WList kind) {
        bool all = true;
        foreach (var p in selected_paras ()) if (p.list != kind) all = false;
        set_paras ("list", (p) => {
            int r, c;
            var b = block_of (p, out r, out c);
            if (r >= 0 || b == null) return;
            p.list = all ? WList.NONE : kind;
            if (p.list != WList.NONE && p.style != WStyle.NORMAL) p.style = WStyle.NORMAL;
        });
    }

    public void indent (int by) {
        set_paras ("indent", (p) => { p.level = clamp_int (p.level + by, 0, 8); });
    }

    public void set_link (string? url) {
        if (!has_selection && caret.p != null) {
            // the link around the caret, else the word
            var r = caret.p.run_at (caret.off);
            if (r != null && r.link != null) {
                int pos = 0;
                foreach (var x in caret.p.runs) { if (x == r) break; pos += x.text.length; }
                anchor = wpos (caret.p, pos);
                caret = wpos (caret.p, pos + r.text.length);
            } else {
                int s, e;
                word_at (caret, out s, out e);
                if (e > s) { anchor = wpos (caret.p, s); caret = wpos (caret.p, e); }
                else if (url != null) {
                    push ("link");
                    var f = typing_format ();
                    f.link = url;
                    caret.p.insert (caret.off, url, f);
                    anchor = caret;
                    caret.off += url.length;
                    after_change ();
                    return;
                }
            }
        }
        var u = url;
        format_runs ("link", (r) => { r.link = u; });
    }

    public string? link_here () {
        var f = current_format ();
        return f.link;
    }

    // ── blocks ──

    /// Puts a block at the caret: after its paragraph (split there), or after the table it's in.
    public void insert_block (WBlock nb) {
        push ("insert");
        if (has_selection) delete_selection_core ();
        var p = caret.p;
        int r, c;
        var block = block_of (p, out r, out c);
        int bi = index_of_block (block);
        if (r >= 0) {
            doc.blocks.insert (bi + 1, nb);
        } else if (caret.off == 0 && p.length () > 0) {
            doc.blocks.insert (bi, nb);
        } else if (caret.off >= p.length ()) {
            doc.blocks.insert (bi + 1, nb);
            if (p.length () == 0 && bi + 2 >= doc.blocks.length) { }
        } else {
            var tail = p.split_at (caret.off);
            doc.blocks.insert (bi + 1, nb);
            doc.blocks.insert (bi + 2, new WBlock.of (tail));
        }
        // an empty paragraph the block went after goes
        if (p.length () == 0 && r < 0 && index_of_block (block) >= 0 && doc.blocks.length > 2 && index_of_block (block) + 1 < doc.blocks.length && doc.blocks[index_of_block (block) + 1] == nb)
            doc.blocks.remove_index (index_of_block (block));
        doc.ensure_valid ();
        relayout ();
        int ni = index_of_block (nb);
        if (nb.kind == WKind.TABLE) caret = wpos (nb.rows[0][0], 0);
        else caret = wpos (first_para_from (ni + 1), 0);
        anchor = caret;
        after_change ();
    }

    public WBlock? current_table (out int row, out int col) {
        var b = block_of (caret.p, out row, out col);
        return b != null && b.kind == WKind.TABLE && row >= 0 ? b : null;
    }

    public void table_op (string op) {
        int r, c;
        var t = current_table (out r, out c);
        if (t == null) return;
        push ("table");
        int cols = t.columns ();
        switch (op) {
        case "row-above":
        case "row-below": {
            var row = new GenericArray<WPara> ();
            for (int k = 0; k < cols; k++) row.add (new WPara ());
            t.rows.insert (op == "row-above" ? r : r + 1, row);
            caret = wpos (row[c], 0);
            break;
        }
        case "col-left":
        case "col-right":
            foreach (var row in t.rows) row.insert (op == "col-left" ? c : c + 1, new WPara ());
            caret = wpos (t.rows[r][op == "col-left" ? c : c + 1], 0);
            break;
        case "row-delete":
            if (t.rows.length <= 1) { remove_block (t); break; }
            t.rows.remove_index (r);
            caret = wpos (t.rows[int.min (r, t.rows.length - 1)][c], 0);
            break;
        case "col-delete":
            if (cols <= 1) { remove_block (t); break; }
            foreach (var row in t.rows) if (c < row.length) row.remove_index (c);
            caret = wpos (t.rows[r][int.min (c, cols - 2)], 0);
            break;
        case "delete":
            remove_block (t);
            break;
        case "header":
            t.header_row = !t.header_row;
            break;
        default: break;
        }
        anchor = caret;
        doc.ensure_valid ();
        after_change ();
    }

    private void remove_block (WBlock b) {
        int i = index_of_block (b);
        if (i < 0) return;
        doc.blocks.remove_index (i);
        doc.ensure_valid ();
        relayout ();
        caret = wpos (first_para_from (int.min (i, doc.blocks.length - 1)), 0);
        anchor = caret;
    }

    public void picture_op (string op) {
        var b = picked;
        if (b == null || b.kind != WKind.IMAGE) return;
        push ("picture");
        double w, h;
        wimage_points (b, content_w / WPT, out w, out h);
        switch (op) {
        case "smaller": b.img_w = w * 0.8; b.img_h = h * 0.8; break;
        case "larger": b.img_w = double.min (w * 1.25, content_w / WPT); b.img_h = b.img_w * h / w; break;
        case "full": b.img_w = content_w / WPT; b.img_h = b.img_w * h / w; break;
        case "left": b.img_align = WAlign.LEFT; break;
        case "center": b.img_align = WAlign.CENTER; break;
        case "right": b.img_align = WAlign.RIGHT; break;
        case "delete": delete_picked (); break;
        default: break;
        }
        var keep = picked;
        after_change ();
        picked = keep;
        queue_draw ();
        selection_changed ();
    }

    public void set_page (bool letter, bool landscape, bool numbers) {
        if (doc.letter == letter && doc.landscape == landscape && doc.page_numbers == numbers) return;
        double was = page_w;
        push ("page");
        doc.letter = letter;
        doc.landscape = landscape;
        doc.page_numbers = numbers;
        pl.remove_all ();
        after_change ();
        if (landscape && page_w != was) fit_width ();
        else if (!landscape && fitted > 0 && _zoom == fitted) { zoom = before_fit; fitted = 0; }     // upright again, as it was
    }

    // ── the clipboard ──

    private GenericArray<WPara> selection_fragment () {
        var list = new GenericArray<WPara> ();
        WPos a, b;
        ordered (out a, out b);
        int ia = flat_index.lookup (a.p), ib = flat_index.lookup (b.p);
        for (int i = ia; i <= ib; i++) {
            var p = flat[i].copy ();
            int s = i == ia ? a.off : 0, e = i == ib ? b.off : flat[i].length ();
            p.remove_range (e, p.length () - e);
            p.remove_range (0, s);
            list.add (p);
        }
        return list;
    }

    public string selected_text () {
        if (!has_selection) return "";
        var s = new StringBuilder ();
        var frag = selection_fragment ();
        for (int i = 0; i < frag.length; i++) { if (i > 0) s.append_c ('\n'); s.append (frag[i].text ()); }
        return s.str;
    }

    public void copy () {
        if (!has_selection) return;
        rich_clip = selection_fragment ();
        rich_clip_text = selected_text ();
        var d = new WDoc ();
        foreach (var p in rich_clip) d.blocks.add (new WBlock.of (p.copy ()));
        var html = wdoc_to_html (d, "");
        var providers = new Gdk.ContentProvider[] {
            new Gdk.ContentProvider.for_bytes ("text/html", new Bytes (html.data)),
            new Gdk.ContentProvider.for_value (rich_clip_text)
        };
        get_clipboard ().set_content (new Gdk.ContentProvider.union (providers));
    }

    public void cut () {
        if (!has_selection) return;
        copy ();
        delete_selection ();
    }

    public void paste () {
        var cb = get_clipboard ();
        cb.read_text_async.begin (null, (o, r) => {
            string? text = null;
            try { text = cb.read_text_async.end (r); } catch (Error e) { }
            if (text == null) return;
            if (rich_clip != null && text == rich_clip_text) { paste_paras (rich_clip); return; }
            // from elsewhere: formatted text when it comes as HTML, else the words
            paste_html.begin (text);
        });
    }

    private async void paste_html (string text) {
        var cb = get_clipboard ();
        var formats = cb.get_formats ();
        if (formats != null && formats.contain_mime_type ("text/html")) {
            try {
                string mime;
                var stream = yield cb.read_async ({ "text/html" }, Priority.DEFAULT, null, out mime);
                var bytes = yield stream.read_bytes_async (16 * 1024 * 1024, Priority.DEFAULT, null);
                var d = wdoc_from_html (wbytes_text (bytes));
                var paras = new GenericArray<WPara> ();
                foreach (var b in d.blocks) if (b.kind == WKind.PARA) paras.add (b.para);
                while (paras.length > 1 && paras[paras.length - 1].length () == 0) paras.remove_index (paras.length - 1);
                if (paras.length > 0) { paste_paras (paras); return; }
            } catch (Error e) { }
        }
        var t = text.replace ("\r\n", "\n");
        var lines = t.split ("\n");
        if (lines.length == 1) { type_text (t); return; }
        var paras = new GenericArray<WPara> ();
        foreach (var l in lines) paras.add (new WPara.of_text (l));
        paste_paras (paras);
    }

    private void paste_paras (GenericArray<WPara> src) {
        if (src.length == 0) return;
        push ("paste");
        if (picked != null) delete_picked ();
        if (has_selection) delete_selection_core ();
        var p = caret.p;
        int r, c;
        var block = block_of (p, out r, out c);
        if (src.length == 1 || r >= 0) {
            // into one paragraph (a cell takes all of it, its lines joined)
            int at = caret.off;
            for (int i = 0; i < src.length; i++) {
                if (i > 0) { p.insert (at, "\n", p.format_at (at)); at++; }
                foreach (var run in src[i].runs) { p.insert (at, run.text, run); at += run.text.length; }
            }
            caret = wpos (p, at);
            anchor = caret;
            after_change ();
            return;
        }
        int bi = index_of_block (block);
        var tail = p.split_at (caret.off);
        var first = src[0];
        foreach (var run in first.runs) p.insert (p.length (), run.text, run);
        int at = bi + 1;
        for (int i = 1; i < src.length; i++) doc.blocks.insert (at++, new WBlock.of (src[i].copy ()));
        var last = doc.blocks[at - 1].para;
        int end = last.length ();
        last.append (tail);
        caret = wpos (last, end);
        anchor = caret;
        after_change ();
    }

    // ── find ──

    public void find (string needle, bool match_case, bool whole) {
        match_p = new GenericArray<WPara> ();
        match_s = {};
        match_e = {};
        match_cur = -1;
        if (needle != "") {
            var n = match_case ? needle : needle.casefold ();
            foreach (var p in flat) {
                var t = p.text ();
                var hay = match_case ? t : t.casefold ();
                // casefold can change lengths; only search where it doesn't
                if (hay.length != t.length) hay = t.down ().length == t.length ? t.down () : t;
                int from = 0;
                while (true) {
                    int i = hay.index_of (match_case ? needle : (hay == t ? needle : n), from);
                    if (i < 0) break;
                    int e = i + needle.length;
                    bool ok = true;
                    if (whole) {
                        unichar c = 0;
                        int k = i;
                        if (k > 0 && t.get_prev_char (ref k, out c) && word_char (c)) ok = false;
                        k = e;
                        if (e < t.length && t.get_next_char (ref k, out c) && word_char (c)) ok = false;
                    }
                    if (ok) { match_p.add (p); match_s += i; match_e += e; }
                    from = e;
                }
            }
        }
        last_find = needle;
        last_case = match_case;
        last_whole = whole;
        // the first match at or after the caret
        if (match_p.length > 0) {
            int ci = flat_index.lookup (caret.p);
            match_cur = 0;
            for (int m = 0; m < match_p.length; m++) {
                int pi = flat_index.lookup (match_p[m]);
                if (pi > ci || (pi == ci && match_s[m] >= int.min (caret.off, anchor.off))) { match_cur = m; break; }
            }
            select_range (match_p[match_cur], match_s[match_cur], match_e[match_cur]);
        }
        queue_draw ();
    }

    private string last_find = "";
    private bool last_case;
    private bool last_whole;

    private void refresh_find () {
        if (last_find == "") return;
        int keep = match_cur;
        var a = anchor;
        var c = caret;
        find (last_find, last_case, last_whole);
        anchor = a;
        caret = c;
        if (keep >= 0 && keep < match_p.length) match_cur = keep;
    }

    public int match_count { get { return match_p.length; } }

    public void find_step (int dir) {
        if (match_p.length == 0) return;
        match_cur = (match_cur + dir + match_p.length) % match_p.length;
        select_range (match_p[match_cur], match_s[match_cur], match_e[match_cur]);
    }

    public void replace_one (string with) {
        if (match_cur < 0 || match_cur >= match_p.length) return;
        var p = match_p[match_cur];
        int s = match_s[match_cur], e = match_e[match_cur];
        push ("replace");
        var fmt = p.run_at (s) ?? p.format_at (s);
        var f = fmt.copy_with ("");
        p.remove_range (s, e - s);
        p.insert (s, with, f);
        caret = wpos (p, s + with.length);
        anchor = caret;
        int keep = match_cur;
        after_change ();
        if (match_p.length > 0) { match_cur = keep % match_p.length; select_range (match_p[match_cur], match_s[match_cur], match_e[match_cur]); }
    }

    public int replace_all (string with) {
        if (match_p.length == 0) return 0;
        push ("replace");
        int n = match_p.length;
        for (int m = match_p.length - 1; m >= 0; m--) {
            var p = match_p[m];
            var f = (p.run_at (match_s[m]) ?? p.format_at (match_s[m])).copy_with ("");
            p.remove_range (match_s[m], match_e[m] - match_s[m]);
            p.insert (match_s[m], with, f);
        }
        caret = wpos (caret.p, clamp_int (caret.off, 0, caret.p.length ()));
        anchor = caret;
        after_change ();
        return n;
    }

    public void clear_find () {
        last_find = "";
        match_p = new GenericArray<WPara> ();
        match_s = {};
        match_e = {};
        match_cur = -1;
        queue_draw ();
    }

    // ── spelling ──

    private SpellMarks? spell_of (WPara p) {
        if (p.style == WStyle.CODE) return null;
        var m = marks.lookup (p);
        if (m != null && m.ver == p.version) return m;
        m = new SpellMarks ();
        m.ver = p.version;
        var t = p.text ();
        int i = 0;
        while (i < t.length) {
            int start = i;
            unichar c = 0;
            int k = i;
            t.get_next_char (ref k, out c);
            if (!c.isalpha ()) { i = k; continue; }
            int end = start;
            bool digits = false;
            while (end < t.length) {
                int j = end;
                unichar d = 0;
                t.get_next_char (ref j, out d);
                if (d.isdigit ()) digits = true;
                if (!(d.isalnum () || d == '\'' || d == '’')) break;
                end = j;
            }
            // the word under the caret waits until it's finished
            bool typing = caret.p == p && caret.off >= start && caret.off <= end && has_focus;
            var word = t.substring (start, end - start).replace ("’", "'");
            while (word.has_suffix ("'")) word = word.substring (0, word.length - 1);
            var r = p.run_at (start);
            bool skip = digits || typing || word.char_count () < 2 || (r != null && r.link != null);
            if (!skip && check_word != null && !check_word (word)) { m.spans += start; m.spans += start + word.length; }
            i = end > start ? end : k;
        }
        marks.insert (p, m);
        return m;
    }

    public void respell () { marks.remove_all (); queue_draw (); }

    public void replace_range (WPara p, int s, int e, string with) {
        push ("replace");
        var f = (p.run_at (s) ?? p.format_at (s)).copy_with ("");
        p.remove_range (s, e - s);
        p.insert (s, with, f);
        caret = wpos (p, s + with.length);
        anchor = caret;
        after_change ();
    }

    public int misspelt_count () {
        if (check_word == null) return 0;
        int n = 0;
        foreach (var p in flat) { var m = spell_of (p); if (m != null) n += m.spans.length / 2; }
        return n;
    }

    // ── the outline: headings, and where they are ──

    public GenericArray<WPara> headings () {
        var list = new GenericArray<WPara> ();
        foreach (var b in doc.blocks) if (b.kind == WKind.PARA && (b.para.style == WStyle.H1 || b.para.style == WStyle.H2 || b.para.style == WStyle.H3) && b.para.text ().strip () != "") list.add (b.para);
        return list;
    }

    public void go_to (WPara p) {
        if (!flat_index.contains (p)) return;
        set_caret (wpos (p, 0), false);
        if (_v != null) {
            var l = pl.lookup (p);
            if (l != null && l.line_y.length > 0) _v.value = double.max (0, (l.line_y[0] + PAGE_PAD) * _zoom - 24);
        }
        grab_focus ();
    }

    /// Moves a heading's section (it and what follows, to the next heading of its level or above) before another heading's.
    public void move_section (WPara from, WPara? before) {
        int i0 = -1;
        for (int i = 0; i < doc.blocks.length; i++) if (doc.blocks[i].para == from) i0 = i;
        if (i0 < 0) return;
        int lv = from.style;
        int i1 = i0 + 1;
        while (i1 < doc.blocks.length) {
            var b = doc.blocks[i1];
            if (b.kind == WKind.PARA && b.para.style >= WStyle.H1 && b.para.style <= WStyle.H3 && b.para.style <= lv) break;
            i1++;
        }
        int target = doc.blocks.length;
        if (before != null) for (int i = 0; i < doc.blocks.length; i++) if (doc.blocks[i].para == before) target = i;
        if (target >= i0 && target <= i1) return;
        push ("move");
        var section = new GenericArray<WBlock> ();
        for (int i = i0; i < i1; i++) section.add (doc.blocks[i]);
        for (int i = i1 - 1; i >= i0; i--) doc.blocks.remove_index (i);
        if (target > i0) target -= (i1 - i0);
        for (int i = 0; i < section.length; i++) doc.blocks.insert (target + i, section[i]);
        doc.ensure_valid ();
        caret = wpos (from, 0);
        anchor = caret;
        after_change ();
    }

    /// The page the caret is on, from 1.
    public int caret_page () {
        double x, y, h;
        int pg;
        caret_rect (caret, out x, out y, out h, out pg);
        return pg + 1;
    }

    // ── printing and PDF ──

    public void write_pdf (string path) throws Error {
        if (dirty) relayout ();
        var surf = new Cairo.PdfSurface (path, page_w * 0.75, page_h * 0.75);
        var cr = new Cairo.Context (surf);
        for (int pg = 0; pg < pages; pg++) {
            cr.save ();
            cr.scale (0.75, 0.75);
            cr.translate (0, -page_top (pg));
            draw_page (cr, pg, true);
            cr.restore ();
            cr.show_page ();
        }
        surf.finish ();
        if (surf.status () != Cairo.Status.SUCCESS) throw new IOError.FAILED ("the PDF couldn't be written (%s)", surf.status ().to_string ());
    }

    /// One page, `width` wide. Leaves the scale as it set it.
    public void print_page (Cairo.Context cr, int pg, double width) {
        double sx = width / page_w;
        cr.scale (sx, sx);
        cr.translate (0, -page_top (pg));
        draw_page (cr, pg, true);
    }

    // ── the cursor's blink ──

    private void start_blink () {
        stop_blink ();
        var s = Gtk.Settings.get_default ();
        if (s != null && !s.gtk_cursor_blink) return;
        blink = Timeout.add (530, () => { caret_on = !caret_on; queue_draw (); return GLib.Source.CONTINUE; });
    }

    private void stop_blink () {
        if (blink != 0) { Source.remove (blink); blink = 0; }
        caret_on = true;
    }

    public override void dispose () {
        stop_blink ();
        base.dispose ();
    }
}

class SpellMarks {
    public int ver;
    public int[] spans = {};
}

}
