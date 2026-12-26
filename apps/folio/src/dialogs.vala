// SPDX-License-Identifier: GPL-3.0-or-later
// Folio's questions: a password, the details, which pages, how to export, and a signature.
namespace Folio.Dialogs {

/// Says what's wrong with what's filled in, or "" when it can go ahead.
public delegate string Check ();

/// A question with fields of its own, as Crimson.ask looks. True when the person goes ahead. With no <act>, only Done.
public async bool put (Gtk.Window? parent, string heading, string? detail, Gtk.Widget body, string? act, owned Check? check = null, int width = 460) {
    bool yes = false;
    SourceFunc done = put.callback;
    var w = new Gtk.Window ();
    w.transient_for = parent;
    w.modal = parent != null;
    w.resizable = false;
    w.title = "Folio";
    w.default_width = width;
    w.add_css_class ("crimson-ask");
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    box.margin_start = box.margin_end = 24;
    box.margin_top = 22;
    box.margin_bottom = 20;
    var h = Parts.plain (heading);
    h.add_css_class ("ask-heading");
    h.max_width_chars = 44;
    box.append (h);
    if (detail != null && detail != "") { var d = Crimson.muted (detail); d.max_width_chars = 56; box.append (d); }
    box.append (body);
    var wrong = Parts.plain ("");
    wrong.visible = false;
    wrong.max_width_chars = 56;
    wrong.accessible_role = Gtk.AccessibleRole.ALERT;
    box.append (wrong);
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    row.halign = Gtk.Align.END;
    var shut = Crimson.pill (act == null ? "Done" : "Cancel", act == null);
    shut.clicked.connect (() => w.close ());
    row.append (shut);
    if (act != null) {
        var go = Crimson.pill (act, true);
        go.clicked.connect (() => {
            var why = check == null ? "" : check ();
            wrong.label = why;
            wrong.visible = why != "";
            if (why != "") return;
            yes = true;
            w.close ();
        });
        row.append (go);
        w.default_widget = go;
    }
    box.append (row);
    var keys = new Gtk.EventControllerKey ();
    keys.key_pressed.connect ((k, c, m) => { if (k != Gdk.Key.Escape) return false; w.close (); return true; });
    box.add_controller (keys);
    w.close_request.connect (() => { Idle.add (() => { done (); return GLib.Source.REMOVE; }); return false; });
    w.child = Crimson.glass_page (w, box, null, row);
    Crimson.last_ask = w;
    w.present ();
    body.child_focus (Gtk.DirectionType.TAB_FORWARD);
    yield;
    if (Crimson.last_ask == w) Crimson.last_ask = null;
    return yes;
}

private Gtk.PasswordEntry secret () {
    var e = new Gtk.PasswordEntry ();
    e.show_peek_icon = true;
    e.activates_default = true;
    return e;
}

private Gtk.Entry line (string text, string hint = "") {
    var e = new Gtk.Entry ();
    e.text = text;
    e.placeholder_text = hint;
    e.activates_default = true;
    return e;
}

/// The password a PDF asks for, or null.
public async string? password (Gtk.Window parent, string name, bool wrong) {
    var e = secret ();
    bool go = yield put (parent, "%s is locked".printf (name), wrong ? "That isn’t the password. Try again." : "Whoever made it gave it a password. Folio doesn’t keep it.",
        Parts.named ("Password", e), "Open");
    return go ? e.text : null;
}

/// A new password, "" to take the one it has off, or null for neither.
public async string? protect (Gtk.Window parent, bool has_one) {
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    var a = secret (), b = secret ();
    var off = new Gtk.CheckButton.with_label ("Take the password off");
    if (has_one) box.append (off);
    box.append (Parts.named (has_one ? "New password" : "Password", a));
    box.append (Parts.named ("The same again", b));
    off.toggled.connect (() => { a.sensitive = b.sensitive = !off.active; });
    bool go = yield put (parent, has_one ? "Change the password" : "Lock with a password",
        "The PDF is encrypted (AES-256) the next time it’s saved, and nobody can open it without the password. If it’s forgotten there’s no way back in.", box, "Lock", () => {
            if (off.active) return "";
            if (a.text == "") return "Write a password first.";
            if (a.text != b.text) return "The two aren’t the same.";
            return "";
        });
    return !go ? null : off.active ? "" : a.text;
}

/// Title, author and the rest, to be changed; and what there is to know about the file.
public async void details (Gtk.Window parent, Work work, string size, string signatures) {
    var s = work.now;
    var first = work.sources[0];
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    var title = line (s.title), author = line (s.author), subject = line (s.subject), words = line (s.keywords);
    box.append (Parts.named ("Title", title));
    box.append (Parts.named ("Author", author));
    box.append (Parts.named ("Subject", subject));
    box.append (Parts.named ("Keywords", words));
    var known = new Gtk.Grid ();
    known.column_spacing = 14;
    known.row_spacing = 6;
    int n = 0;
    var p = s.places[0];
    string[] facts = { "Pages", "%d".printf (s.places.length), "First page", "%.0f × %.0f mm".printf (p.w * 25.4 / 72, p.h * 25.4 / 72), "File", size,
        "Made with", first.about.get_string_member_with_default ("creator", ""), "Signatures", signatures };
    for (int i = 0; i + 1 < facts.length; i += 2) if (facts[i + 1] != "") {
        var k = Crimson.muted (facts[i]);
        k.valign = Gtk.Align.START;
        known.attach (k, 0, n);
        var v = Parts.plain (facts[i + 1]);
        v.selectable = true;
        v.focusable = false;
        v.width_chars = 34;
        v.max_width_chars = 40;
        v.hexpand = true;
        known.attach (v, 1, n++);
    }
    string[] asks = {};
    if (!first.allows ("print")) asks += "printed";
    if (!first.allows ("copy")) asks += "copied from";
    if (!first.allows ("change")) asks += "changed";
    box.append (known);
    if (asks.length > 0) box.append (Crimson.muted ("Its author asks that it isn’t %s. Folio tells you so and leaves it to you.".printf (string.joinv (" or ", asks))));
    if (yield put (parent, "Details", "Anyone given the PDF can read these.", box, "Change")) work.set_about (title.text, author.text, subject.text, words.text);
}

public class Pages : Object {
    public int[] which;
    public int each = 0;            // pages to a file, or 0: all in one
}

/// Which pages, and whether they go into files of their own.
public async Pages? extract (Gtk.Window parent, int count, int[] chosen, bool split) {
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    var said = new StringBuilder ();
    // the ones chosen, runs of them as 3-7
    for (int i = 0; i < chosen.length; i++) {
        int j = i;
        while (j + 1 < chosen.length && chosen[j + 1] == chosen[j] + 1) j++;
        if (said.len > 0) said.append (", ");
        said.append (j > i ? "%d-%d".printf (chosen[i] + 1, chosen[j] + 1) : "%d".printf (chosen[i] + 1));
        i = j;
    }
    var pages = line (said.len > 0 ? said.str : "1-%d".printf (count), "1-3, 7");
    box.append (Parts.named ("Pages (of %d)".printf (count), pages));
    var one = new Gtk.CheckButton.with_label ("All in one new PDF");
    var many = new Gtk.CheckButton.with_label ("Split, a new PDF for every");
    many.group = one;
    var each = new Gtk.SpinButton.with_range (1, int.max (1, count), 1);
    each.update_property (Gtk.AccessibleProperty.LABEL, "Pages in each PDF", -1);
    each.valign = Gtk.Align.CENTER;
    var unit = new Gtk.Label ("page");
    each.value_changed.connect (() => { many.active = true; unit.label = each.value == 1 ? "page" : "pages"; });
    if (split) many.active = true; else one.active = true;
    box.append (one);
    box.append (Parts.row ({ many, each, unit }, 8));
    var r = new Pages ();
    bool go = yield put (parent, split ? "Split" : "Extract pages", "This document stays as it is.", box, split ? "Split…" : "Extract…", () => {
        var w = pages_from (pages.text, count);
        if (w == null) return "Write pages from 1 to %d, like 1-3, 7.".printf (count);
        r.which = w;
        return "";
    });
    if (!go) return null;
    r.each = many.active ? each.get_value_as_int () : 0;
    return r;
}

/// How fine the pictures are to be, in dots an inch, or 0.
public async int picture_dots (Gtk.Window parent) {
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    int[] sizes = { 96, 150, 300 };
    string[] names = { "For a screen (96 dots an inch)", "For most uses (150)", "For printing (300)" };
    Gtk.CheckButton[] all = {};
    for (int i = 0; i < 3; i++) {
        var c = new Gtk.CheckButton.with_label (names[i]);
        if (i > 0) c.group = all[0];
        all += c;
        box.append (c);
    }
    all[1].active = true;
    if (!yield put (parent, "Save the pages as pictures", "A PNG for each page, in a folder you choose.", box, "Choose the folder…")) return 0;
    for (int i = 0; i < 3; i++) if (all[i].active) return sizes[i];
    return 150;
}

/// A line of words, or null.
public async string? words (Gtk.Window parent, string heading, string name, string text, string act) {
    var e = line (text);
    if (!yield put (parent, heading, null, Parts.named (name, e), act, () => e.text.strip () == "" ? "Write something first." : "")) return null;
    return e.text.strip ();
}

// ── a signature ──

public class Signed : Object { public Mark mark; public bool keep; }

/// Somewhere to write with the pointer, a pen or a finger.
private class Pad : Gtk.DrawingArea {
    public GenericArray<Run> runs = new GenericArray<Run> ();
    private double[] path = {};
    public string ink = "#101A4A";
    public signal void drawn ();

    public Pad () {
        content_width = 440;
        content_height = 150;
        add_css_class ("deck-sunk");
        update_property (Gtk.AccessibleProperty.LABEL, "Write your signature here", -1);
        set_cursor_from_name ("crosshair");
        set_draw_func ((a, cr, w, h) => {
            // paper, whatever the theme, as it will be
            cr.set_source_rgb (1, 1, 1);
            cr.paint ();
            cr.set_source_rgba (0, 0, 0, 0.25);
            cr.set_line_width (1);
            cr.move_to (24, h - 34.5);
            cr.line_to (w - 24, h - 34.5);
            cr.stroke ();
            Drawing.draw (cr, strokes ());
        });
        var drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect ((x, y) => { path = { x, y }; queue_draw (); });
        drag.drag_update.connect ((dx, dy) => {
            double x, y;
            drag.get_start_point (out x, out y);
            path += x + dx;
            path += y + dy;
            queue_draw ();
        });
        drag.drag_end.connect (() => { if (path.length > 0) runs.add (new Run (path)); path = {}; drawn (); queue_draw (); });
        add_controller (drag);
    }

    public Mark strokes () {
        var m = new Mark (Kind.PEN, 0);
        m.colour = ink;
        m.width = 3;
        foreach (var r in runs) m.runs.add (r);
        if (path.length > 0) m.runs.add (new Run (path));
        m.measure ();
        return m;
    }
}

public async Signed? signature (Gtk.Window parent) {
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    var ways = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    ways.add_css_class ("deck-seg");
    ways.halign = Gtk.Align.START;
    var stack = new Gtk.Stack ();
    Gtk.ToggleButton? group = null;
    foreach (var n in new string[] { "Draw", "Type", "Picture" }) {
        var b = new Gtk.ToggleButton.with_label (n);
        if (group == null) group = b; else b.group = group;
        var name = n;
        b.toggled.connect (() => { if (b.active) stack.visible_child_name = name; });
        ways.append (b);
    }
    box.append (ways);

    var draw = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    var pad = new Pad ();
    draw.append (pad);
    var again = Parts.key ("Start over", "", () => { pad.runs = new GenericArray<Run> (); pad.queue_draw (); });
    again.halign = Gtk.Align.START;
    draw.append (again);
    stack.add_named (draw, "Draw");

    var type = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    var name = line (Environment.get_real_name () == "Unknown" ? "" : Environment.get_real_name ());
    type.append (Parts.named ("Your name", name));
    string[] fonts = {};
    var show = new Gtk.DrawingArea ();
    // handwriting there may be, and always the italic
    Pango.FontFamily[] families;
    show.get_pango_context ().list_families (out families);
    foreach (var f in families) foreach (var want in new string[] { "Dancing Script", "Great Vibes", "Caveat", "Homemade Apple", "Z003", "URW Chancery L" })
        if (f.get_name () == want) fonts += want;
    fonts += "Serif Italic";
    int font = 0;
    show.content_width = 440;
    show.content_height = 90;
    show.set_draw_func ((a, cr, w, h) => {
        cr.set_source_rgb (1, 1, 1);
        cr.paint ();
        if (name.text.strip () == "") return;
        var m = typed (name.text.strip (), fonts[font], pad.ink);
        double high = double.min (h - 16, (w - 30) / (m.box.w / m.box.h));
        m.box = Rect ((w - high * m.box.w / m.box.h) / 2, (h - high) / 2, high * m.box.w / m.box.h, high);
        Drawing.draw (cr, m);
    });
    name.changed.connect (() => show.queue_draw ());
    type.append (show);
    if (fonts.length > 1) {
        var other = Parts.key ("Another hand", "", () => { font = (font + 1) % fonts.length; show.queue_draw (); });
        other.halign = Gtk.Align.START;
        type.append (other);
    }
    stack.add_named (type, "Type");

    var from = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    from.append (Crimson.muted ("A photo or scan of your signature on white paper. The paper is made clear."));
    var seen = new Gtk.Picture ();
    seen.set_size_request (-1, 100);
    seen.can_shrink = true;
    Bytes? picture = null;
    double shape = 3;
    var pick = Parts.key ("Choose a picture…", "", () => {
        choose_picture.begin (parent, (o, r) => {
            double s;
            var b = choose_picture.end (r, out s);
            if (b == null) return;
            picture = b;
            shape = s;
            try { seen.paintable = Gdk.Texture.from_bytes (b); } catch (Error e) { }
        });
    });
    pick.halign = Gtk.Align.START;
    from.append (pick);
    from.append (seen);
    stack.add_named (from, "Picture");
    box.append (stack);

    var black = new Gtk.CheckButton.with_label ("Black ink rather than blue");
    black.toggled.connect (() => { pad.ink = black.active ? "#101010" : "#101A4A"; pad.queue_draw (); show.queue_draw (); });
    box.append (black);
    var keep = new Gtk.CheckButton.with_label ("Keep it on this computer for next time");
    box.append (keep);
    group.active = true;

    var made = new Signed ();
    bool go = yield put (parent, "Your signature", "It looks like one written on paper. It doesn’t prove who signed, as a signature made with a certificate does.", box, "Use it", () => {
        switch (stack.visible_child_name) {
        case "Draw":
            if (pad.runs.length == 0) return "Write your signature in the box first.";
            var m = pad.strokes ();
            var s = new Mark (Kind.SIGNATURE, 0);
            s.colour = pad.ink;
            s.runs = m.runs;
            s.box = Rect (0, 0, m.box.w + 6, m.box.h + 6);
            // as thick for its size on the page as it was in the box (it's put down 44 points high)
            s.width = 1.4;
            made.mark = s;
            return "";
        case "Type":
            if (name.text.strip () == "") return "Write your name first.";
            made.mark = typed (name.text.strip (), fonts[font], pad.ink);
            return "";
        default:
            if (picture == null) return "Choose a picture first.";
            made.mark = new Mark (Kind.SIGNATURE, 0);
            made.mark.picture = picture;
            made.mark.box = Rect (0, 0, 44 * shape, 44);
            return "";
        }
    }, 500);
    made.keep = keep.active;
    return go ? made : null;
}

private Mark typed (string words, string font, string ink) {
    var m = new Mark (Kind.SIGNATURE, 0);
    m.text = words;
    m.font = font;
    m.colour = ink;
    m.box = Rect (0, 0, 44 * Drawing.typed_shape (words, font), 44);
    return m;
}

/// A signature on paper, cut to its ink and the paper made clear.
private async Bytes? choose_picture (Gtk.Window parent, out double shape) {
    shape = 1;
    var d = new Gtk.FileDialog ();
    d.title = "A picture of your signature";
    d.filters = filters ("Pictures", { "image/png", "image/jpeg", "image/webp", "image/gif", "image/bmp", "image/tiff" });
    try {
        var f = yield d.open (parent, null);
        uint8[] data;
        yield f.load_contents_async (null, out data, null);
        var p = new Gdk.Pixbuf.from_stream_at_scale (new MemoryInputStream.from_data (data), 1000, 1000, true, null).apply_embedded_orientation ();
        var i = Make.without_paper (Make.image (p));
        if (i == null) { yield Crimson.tell (parent, "There’s nothing to see in that picture", "It’s all as light as paper."); return null; }
        shape = i.get_width () / (double) i.get_height ();
        return Drawing.to_png (i);
    } catch (Gtk.DialogError e) {
    } catch (Error e) { yield Crimson.tell (parent, "That picture can’t be read", e.message); }
    return null;
}

public ListStore filters (string name, string[] kinds) {
    var f = new Gtk.FileFilter ();
    f.name = name;
    foreach (var k in kinds) f.add_mime_type (k);
    var l = new ListStore (typeof (Gtk.FileFilter));
    l.append (f);
    return l;
}

}
