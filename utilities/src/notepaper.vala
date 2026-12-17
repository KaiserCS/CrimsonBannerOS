// SPDX-License-Identifier: GPL-3.0-or-later
// Notes' paper: the page of a ruled notepad (blue rules under every line, a double margin line, the first line set
// as the note's heading) and the ribbon that marks a pinned note. The rest of the notepad is CSS in common.vala.
// Skeuomorphic on purpose (DESIGN.md, "Notepad"): the paper keeps its colours in both themes, as the LCD readout does.

/// A text view drawn on ruled paper. The rules follow the laid-out lines, so a wrapped line or the larger heading
/// still sits on its rule; below the text they carry on at the body's line height to the foot of the page.
public class RuledPage : Gtk.TextView {
    // the paper's own inks, fixed like the LCD's glass: a faded blue rule and a red margin
    private const float[] RULE = { 0.43f, 0.60f, 0.80f, 0.42f };
    private const float[] MARGIN = { 0.86f, 0.33f, 0.36f, 0.55f };
    /// where the margin's two lines stand, left of the text
    public const int MARGIN_X = 40;
    /// the gap between lines: half above, half below, and as much between the lines of a wrapped paragraph
    public const int GAP = 6;

    private Gtk.TextTag heading;

    public RuledPage () {
        wrap_mode = Gtk.WrapMode.WORD_CHAR;
        left_margin = MARGIN_X + 16; right_margin = 22; top_margin = 18; bottom_margin = 18;
        pixels_above_lines = GAP / 2; pixels_below_lines = GAP / 2; pixels_inside_wrap = GAP;
        heading = buffer.create_tag ("heading", "weight", Pango.Weight.BOLD, "scale", 1.2);
        buffer.changed.connect (mark_heading);
    }

    /// The first line is the note's title (the list shows it so), and on the page it reads as one.
    private void mark_heading () {
        Gtk.TextIter start, end, line_end;
        buffer.get_bounds (out start, out end);
        buffer.remove_tag (heading, start, end);
        line_end = start;
        if (!line_end.ends_line ()) line_end.forward_to_line_end ();
        buffer.apply_tag (heading, start, line_end);
    }

    private bool high_contrast () {
        var root = get_root () as Gtk.Widget;
        return root != null && root.has_css_class ("high-contrast");
    }

    public override void snapshot_layer (Gtk.TextViewLayer layer, Gtk.Snapshot snapshot) {
        if (layer != Gtk.TextViewLayer.BELOW_TEXT) return;
        Gdk.Rectangle vis;
        get_visible_rect (out vis);
        bool hc = high_contrast ();
        var rule = hc ? Gdk.RGBA () { red = 1, green = 1, blue = 1, alpha = 0.35f }
                      : Gdk.RGBA () { red = RULE[0], green = RULE[1], blue = RULE[2], alpha = RULE[3] };
        var margin = hc ? Gdk.RGBA () { red = 1, green = 1, blue = 1, alpha = 0.5f }
                        : Gdk.RGBA () { red = MARGIN[0], green = MARGIN[1], blue = MARGIN[2], alpha = MARGIN[3] };
        float left = vis.x, width = vis.width, bottom = vis.y + vis.height;

        // a rule under each line on show, at the foot of the line's own height
        Gtk.TextIter it;
        int line_top;
        get_line_at_y (out it, vis.y, out line_top);
        int last = -1, step = 0;
        while (true) {
            Gdk.Rectangle r;
            get_iter_location (it, out r);
            if (r.y > bottom) break;
            int y = r.y + r.height + GAP / 2;
            if (y > last) {
                snapshot.append_color (rule, Graphene.Rect () { origin = { left, y }, size = { width, 1 } });
                last = y;
                step = r.height + GAP;
            }
            if (!forward_display_line (ref it)) break;
        }
        // and on down the empty paper, at the body's spacing (the heading's is larger)
        int body = body_line_height () + GAP;
        if (step <= 0 || step > body) step = body;
        if (last < 0) last = top_margin - GAP / 2;
        for (int y = last + step; y < bottom; y += step)
            if (y >= vis.y) snapshot.append_color (rule, Graphene.Rect () { origin = { left, y }, size = { width, 1 } });

        // the margin: two lines, top to bottom
        float top = vis.y;
        snapshot.append_color (margin, Graphene.Rect () { origin = { MARGIN_X, top }, size = { 1, vis.height } });
        snapshot.append_color (margin, Graphene.Rect () { origin = { MARGIN_X + 3, top }, size = { 1, vis.height } });
    }

    /// One line of body text, from the font's own measures.
    private int body_line_height () {
        var metrics = get_pango_context ().get_metrics (null, null);
        return (int) Math.ceil ((metrics.get_ascent () + metrics.get_descent ()) / (double) Pango.SCALE);
    }
}

/// The ribbon that hangs from the notepad's binding while its note is pinned, in the accent (its CSS colour).
public class NoteRibbon : Gtk.DrawingArea {
    public NoteRibbon () {
        add_css_class ("note-ribbon");
        content_width = 20; content_height = 50;
        halign = Gtk.Align.END; valign = Gtk.Align.START;
        can_target = false;
        set_draw_func ((area, cr, w, h) => {
            var c = area.get_color ();
            double notch = 9;
            // its shadow on the paper, then the ribbon, then light along its left edge and shade on its right
            cr.move_to (2, 0); cr.line_to (w + 2, 0); cr.line_to (w + 2, h); cr.line_to (w / 2.0 + 2, h - notch);
            cr.line_to (2, h); cr.close_path ();
            cr.set_source_rgba (0, 0, 0, 0.18);
            cr.fill ();
            cr.move_to (0, 0); cr.line_to (w, 0); cr.line_to (w, h - 2); cr.line_to (w / 2.0, h - notch - 2);
            cr.line_to (0, h - 2); cr.close_path ();
            cr.set_source_rgba (c.red, c.green, c.blue, 1);
            cr.fill_preserve ();
            var sheen = new Cairo.Pattern.linear (0, 0, w, 0);
            sheen.add_color_stop_rgba (0, 1, 1, 1, 0.22);
            sheen.add_color_stop_rgba (0.45, 1, 1, 1, 0);
            sheen.add_color_stop_rgba (1, 0, 0, 0, 0.30);
            cr.set_source (sheen);
            cr.fill ();
            // where it comes out from under the binding
            var under = new Cairo.Pattern.linear (0, 0, 0, 8);
            under.add_color_stop_rgba (0, 0, 0, 0, 0.40);
            under.add_color_stop_rgba (1, 0, 0, 0, 0);
            cr.rectangle (0, 0, w, 8);
            cr.set_source (under);
            cr.fill ();
        });
    }
}
