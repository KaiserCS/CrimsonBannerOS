// SPDX-License-Identifier: GPL-3.0-or-later
// The on-screen keyboard: every key a press or two of an arrow from the last, what's being typed above them, and whole
// titles and sites to choose instead of typing them out. A real keyboard types into it as well.
namespace Theater {

public delegate void Typed (string? text);

/// What's wanted from the keyboard, and what happens with it.
public class Asked : Object {
    public string prompt;
    public string start = "";
    public string hint = "";            // shown while there's nothing typed
    public string done_word = "Done";
    public Kind kind = Kind.WORDS;
    public bool secret;
    public bool many;                   // more than one line
    public string early = "";           // pressed on a real keyboard before this was up; \b rubs out
    public Guesses? guesses;
    public Typed then;                  // null when it's given up
    public Asked (string prompt, string done_word, owned Typed then) { this.prompt = prompt; this.done_word = done_word; this.then = (owned) then; }
}

/// The words so far with the place the next letter goes, which stays in sight however long they are.
private class TypedLine : Gtk.Widget {
    private Pango.Layout layout;
    private int at;
    private bool empty;

    construct {
        add_css_class ("keyboard-text");
        overflow = Gtk.Overflow.HIDDEN;
        hexpand = true;
        layout = create_pango_layout ("");
        layout.set_single_paragraph_mode (true);
    }

    public void show_words (string before, string after, string hint) {
        empty = before == "" && after == "";
        layout.set_text (empty ? hint : before + after, -1);
        at = before.length;
        queue_draw ();
    }

    public override void css_changed (Gtk.CssStyleChange change) { base.css_changed (change); layout.context_changed (); queue_resize (); }
    public override void measure (Gtk.Orientation o, int for_size, out int least, out int natural, out int least_base, out int natural_base) {
        least_base = natural_base = -1;
        least = natural = 0;
        if (o == Gtk.Orientation.HORIZONTAL) return;
        int w, h;
        create_pango_layout ("Åg").get_pixel_size (out w, out h);
        least = natural = h;
    }
    public override void snapshot (Gtk.Snapshot s) {
        layout.context_changed ();
        var caret = layout.index_to_pos (at);
        int w = get_width (), thick = int.max (2, u (4));
        float x = (float) caret.x / Pango.SCALE, along = float.max (0, x + u (40) - w);
        var ink = get_color ();
        s.save ();
        s.translate ({ -along, 0 });
        var faint = ink;
        if (empty) faint.alpha *= 0.62f;
        s.save ();
        if (empty) s.translate ({ u (14), 0 });
        s.append_layout (layout, faint);
        s.restore ();
        s.append_color (ink, { { x, u (4) }, { thick, get_height () - u (8) } });
        s.restore ();
    }
}

public class KeyboardSheet : Gtk.Box, Sheet {
    private const int GUESSES = 4;
    private Asked asked;
    private Typing line;
    private TypedLine shown = new TypedLine ();
    private Gtk.Box guess_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Grid letters = new Gtk.Grid ();
    private Gtk.Grid edits = new Gtk.Grid ();
    private Gtk.Box legend = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private GenericArray<Gtk.Button> guess_keys = new GenericArray<Gtk.Button> ();
    private GenericArray<GenericArray<Gtk.Button>> rows = new GenericArray<GenericArray<Gtk.Button>> ();
    private Gtk.Button? now;            // the key the ring is on
    private double column = -1;         // where across the keys up and down go, whatever the width of those between
    private Kind kind;
    private Face face = Face.LETTERS;
    private int capitals;               // 1 for the next letter, 2 until it's turned off
    private bool bare;                  // a password shown as it is
    private bool typed_last;

    public KeyboardSheet (Asked asked, bool pad) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.asked = asked;
        kind = asked.kind;
        line = new Typing (asked.start);
        foreach (var c in new string[] { "sheet", "pane", "solid", "keyboard" }) add_css_class (c);
        halign = Gtk.Align.CENTER;
        valign = Gtk.Align.END;
        var p = new Gtk.Label (asked.prompt);
        p.add_css_class ("keyboard-prompt");
        p.ellipsize = Pango.EllipsizeMode.END;
        p.max_width_chars = 1;
        p.xalign = 0;
        append (p);
        append (shown);
        if (asked.guesses != null) {
            guess_row.add_css_class ("guesses");
            guess_row.spacing = u (18);
            guess_row.height_request = u (68);
            append (guess_row);
        }
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, u (36));
        keys.halign = Gtk.Align.CENTER;
        foreach (var g in new Gtk.Grid[] { letters, edits }) {
            g.row_homogeneous = g.column_homogeneous = true;
            g.row_spacing = g.column_spacing = u (12);
            keys.append (g);
        }
        append (keys);
        legend.add_css_class ("keyboard-legend");
        legend.halign = Gtk.Align.CENTER;
        append (legend);
        hints (pad);
        lay ();
        // the middle of the keys, from where none is far
        now = kind == Kind.NUMBER ? rows[1][1] : rows[2][4];
        map.connect (() => Idle.add (() => { now.grab_focus (); return Source.REMOVE; }));
        unichar c;
        for (int i = 0; asked.early.get_next_char (ref i, out c);) if (c == '\b') line.rub_out (); else line.type (c.to_string ());
        typed_last = asked.early != "";
        show_text ();
    }

    /// What the buttons do that aren't the arrows or OK.
    public void hints (bool pad) {
        if (pad) lay_caps (legend, { { "X", "Delete" }, { "Y", "Space" }, { "LB RB", "Move in the words" }, { "☰", asked.done_word }, { "B", "Cancel" } });
        else lay_caps (legend, { { "Page up, Page down", "Move in the words" }, { "Menu", asked.done_word }, { "Esc", "Cancel" } });
    }

    // ── the keys ──

    private static string name_of (string word, string done_word, bool bare, int capitals) {
        switch (word) {
        case "delete": return "Delete";
        case "clear": return "Clear";
        case "shift": return capitals == 2 ? "Caps" : "Shift";
        case "symbols": return "!?#";
        case "accents": return "áé";
        case "space": return "Space";
        case "line": return "New line";
        case "show": return bare ? "Hide" : "Show";
        case "done": return done_word;
        default: return word;
        }
    }
    private static string? spoken (string word, int capitals) {
        switch (word) {
        case "left": return "Move left";
        case "right": return "Move right";
        case "symbols": return "Symbols";
        case "accents": return "Accented letters";
        case "abc": return "Letters";
        case "shift": return capitals == 2 ? "Capitals, on" : capitals == 1 ? "Shift, on" : "Shift";
        default: return null;
        }
    }

    private Gtk.Button make (string word) {
        Gtk.Button k;
        if (word == "left" || word == "right") {
            k = new Gtk.Button.from_icon_name (word == "left" ? "go-previous-symbolic" : "go-next-symbolic");
            ((Gtk.Image) k.child).pixel_size = u (30);
        } else {
            k = new Gtk.Button.with_label (name_of (word, asked.done_word, bare, capitals));
            var l = (Gtk.Label) k.child;
            l.ellipsize = Pango.EllipsizeMode.END;
        }
        k.add_css_class ("letter-key");
        k.add_css_class (word == "done" ? "main" : "quiet");
        if (word.char_count () > 1 && word != "space") k.add_css_class ("named");
        if (word == "done" || word == "space") k.add_css_class (word);
        if ((word == "shift" && capitals > 0) || (word == "show" && bare)) k.add_css_class ("on");
        var said = spoken (word, capitals);
        if (said != null) k.update_property (Gtk.AccessibleProperty.LABEL, said, -1);
        k.clicked.connect (() => press (word));
        return k;
    }

    /// The keys again, with the ring where it was.
    private void lay () {
        int r = 0, c = 0;
        find (now, out r, out c);
        foreach (var g in new Gtk.Grid[] { letters, edits }) { Gtk.Widget? w; while ((w = g.get_first_child ()) != null) g.remove (w); }
        rows = new GenericArray<GenericArray<Gtk.Button>> ();
        int across = kind == Kind.NUMBER && face == Face.LETTERS ? PAD_ACROSS : KEYS_ACROSS;
        Gtk.Button? done = null;
        var lines = keyboard_rows (kind, face, capitals > 0, asked.secret, asked.many);
        for (int i = 0; i < lines.length; i++) {
            var these = new GenericArray<Gtk.Button> ();
            var words = lines[i].split (" ");
            int taken = 0, x = 0;
            foreach (var w in words) taken += key_span (w, kind, face);
            foreach (var w in words) {
                int wide = w == "space" ? across - taken : key_span (w, kind, face);
                var k = make (w);
                letters.attach (k, x, i, wide, 1);
                x += wide;
                these.add (k);
            }
            var beside = EDIT_ROWS[i].split (" ");
            for (int e = 0; e < beside.length; e++) {
                bool tall = beside[e] == "done";
                if (tall && done != null) { these.add (done); continue; }
                var k = make (beside[e]);
                edits.attach (k, e, i, 2 / beside.length, tall ? 2 : 1);
                if (tall) done = k;
                these.add (k);
            }
            rows.add (these);
        }
        if (now == null) return;
        if (r < 0 || r >= rows.length) r = 2;
        now = rows[r][c.clamp (0, rows[r].length - 1)];
        now.grab_focus ();
    }

    private void show_text () {
        bool hide = asked.secret && !bare;
        shown.show_words (as_shown (line.before, hide), as_shown (line.after, hide), asked.hint);
        // a password isn't read out
        shown.update_property (Gtk.AccessibleProperty.LABEL, asked.secret ? "%d characters".printf (line.text.char_count ()) : line.text != "" ? line.text : asked.hint, -1);
        if (asked.guesses != null) guess ();
    }
    private static string as_shown (string s, bool hide) { return hide ? string.nfill (s.char_count (), '*').replace ("*", "•") : s.replace ("\r", "").replace ("\n", " ↵ "); }

    private void guess () {
        bool on = false;
        foreach (var k in guess_keys) if (k == now) on = true;
        Gtk.Widget? c;
        while ((c = guess_row.get_first_child ()) != null) guess_row.remove (c);
        guess_keys = new GenericArray<Gtk.Button> ();
        foreach (var g in asked.guesses.best (line.text, GUESSES)) {
            var k = new Gtk.Button.with_label (g.label);
            var l = (Gtk.Label) k.child;
            l.ellipsize = Pango.EllipsizeMode.END;
            l.max_width_chars = 16;          // four of the longest are no wider than the keys
            k.add_css_class ("guess-key");
            var text = g.text;
            k.clicked.connect (() => finish (text));
            guess_keys.add (k);
            guess_row.append (k);
        }
        if (guess_keys.length == 0) {
            var none = new Gtk.Label (line.text == "" ? "Matches show here as you type" : "Nothing here begins like that");
            none.add_css_class ("guess-none");
            guess_row.append (none);
        }
        if (on) { now = rows[2][4]; now.grab_focus (); }
    }

    // ── typing ──

    private void press (string key) {
        typed_last = false;
        switch (key) {
        case "delete": rub_out (); return;
        case "clear": line.clear (); show_text (); return;
        case "left": line.left (); show_text (); return;
        case "right": line.right (); show_text (); return;
        case "space": type (" "); return;
        case "line": type ("\n"); return;
        case "done": finish (line.text); return;
        case "show": bare = !bare; show_text (); break;
        case "shift": capitals = (capitals + 1) % 3; break;
        case "symbols": face = Face.SYMBOLS; break;
        case "accents": face = Face.ACCENTS; break;
        case "abc":
            if (face == Face.LETTERS) kind = Kind.WORDS;        // from the pad of numbers
            face = Face.LETTERS;
            break;
        default:
            type (key);
            if (capitals != 1 || face == Face.SYMBOLS || !key.get_char ().isalpha ()) return;
            capitals = 0;           // one capital, as on a phone
            break;
        }
        lay ();
    }
    private void type (string s) { line.type (s); show_text (); }
    private void rub_out () { line.rub_out (); show_text (); }
    private void finish (string? t) { gone (); asked.then (t); }

    // ── going round ──

    private GenericArray<GenericArray<Gtk.Button>> lines () {
        var all = new GenericArray<GenericArray<Gtk.Button>> ();
        foreach (var r in rows) all.add (r);
        if (guess_keys.length > 0) all.insert (0, guess_keys);
        return all;
    }
    private bool find (Gtk.Button? key, out int row, out int col) {
        row = col = -1;
        for (int r = 0; r < rows.length; r++) for (int c = 0; c < rows[r].length; c++) if (rows[r][c] == key) { row = r; col = c; return true; }
        return false;
    }
    private double middle (Gtk.Widget k) {
        Graphene.Rect b;
        return k.compute_bounds (this, out b) ? b.get_x () + b.get_width () / 2 : 0;
    }

    private void step (Action a) {
        var all = lines ();
        int row = -1, col = 0;
        // (a mouse may have moved the focus; the tall key is in two rows, and leaves from the nearer)
        for (int r = 0; r < all.length; r++) for (int c = 0; c < all[r].length; c++) if (all[r][c].has_css_class ("here")) {
            if (row < 0 || a == Action.DOWN) { row = r; col = c; }
        }
        if (row < 0) { now.grab_focus (); return; }
        now = all[row][col];
        if (a == Action.LEFT || a == Action.RIGHT) {
            int n = all[row].length;
            now = all[row][(col + (a == Action.LEFT ? n - 1 : 1)) % n];
            column = -1;
        } else {
            if (column < 0) column = middle (now);
            int to = row + (a == Action.UP ? -1 : 1);
            if (to < 0 || to >= all.length) return;
            double[] starts = {}, widths = {};
            foreach (var k in all[to]) { Graphene.Rect b; k.compute_bounds (this, out b); starts += b.get_x (); widths += b.get_width (); }
            now = all[to][nearest (starts, widths, column)];
        }
        now.grab_focus ();
    }

    public bool act (Action a) {
        switch (a) {
        case Action.LEFT: case Action.RIGHT: case Action.UP: case Action.DOWN: step (a); break;
        case Action.OK:
            foreach (var r in lines ()) foreach (var k in r) if (k.has_css_class ("here")) { now = k; k.clicked (); return true; }
            break;
        // the gamepad's others, as consoles have them
        case Action.PLAY: rub_out (); break;
        case Action.SEARCH: type (" "); break;
        case Action.PREVIOUS: line.left (); show_text (); break;
        case Action.NEXT: line.right (); show_text (); break;
        case Action.OPTIONS: finish (line.text); break;
        case Action.BACK: finish (null); break;
        default: break;
        }
        return true;
    }

    /// A real keyboard's keys, typed straight in.
    public bool key (uint value, Gdk.ModifierType state) {
        if ((state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) != 0) return false;
        switch (value) {
        case Gdk.Key.BackSpace: rub_out (); return true;
        case Gdk.Key.Delete: case Gdk.Key.KP_Delete: line.rub_out_after (); show_text (); return true;
        case Gdk.Key.Home: case Gdk.Key.KP_Home: line.to_start (); show_text (); return true;
        case Gdk.Key.End: case Gdk.Key.KP_End: line.to_end (); show_text (); return true;
        case Gdk.Key.Return: case Gdk.Key.KP_Enter:
            // Enter presses the key the arrows went to; straight after typing, it's done
            if (asked.many && (state & Gdk.ModifierType.SHIFT_MASK) != 0) type ("\n");
            else if (typed_last) finish (line.text); else act (Action.OK);
            return true;
        default: break;
        }
        unichar c = Gdk.keyval_to_unicode (value);
        if (c < 0x20 || c == 0x7f) { typed_last = false; return false; }
        type (c.to_string ());
        typed_last = true;
        return true;
    }
}

/// Which button does what, along the foot: the button as a cap, then the words.
public void lay_caps (Gtk.Box legend, string[,] keys) {
    Gtk.Widget? c;
    while ((c = legend.get_first_child ()) != null) legend.remove (c);
    for (int i = 0; i < keys.length[0]; i++) {
        var k = new Gtk.Label (keys[i, 0]);
        k.add_css_class ("cap");
        legend.append (k);
        var w = new Gtk.Label (keys[i, 1]);
        w.add_css_class ("cap-words");
        legend.append (w);
    }
}

}
