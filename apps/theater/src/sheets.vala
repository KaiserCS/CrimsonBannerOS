// SPDX-License-Identifier: GPL-3.0-or-later
// What comes up over the screen: a list to choose from, the keyboard, and a word at the top for a moment. Each takes the
// arrows until it's gone. They're the desktop's fixed smoked glass, as they lie over films and pages.
namespace Theater {

public delegate void Done ();
public delegate void Typed (string? text);

public interface Sheet : Gtk.Widget {
    public abstract bool act (Action a);
    /// It's finished with.
    public signal void gone ();
}

public class Option : Object {
    public string label;
    public string note;
    public bool on;
    public Done then;
    /// The list stays up after it's chosen, to be made again (a volume, a size).
    public bool stay;
    public Option (string label, owned Done then, string note = "", bool on = false) { this.label = label; this.then = (owned) then; this.note = note; this.on = on; }
}

public class ListSheet : Gtk.Box, Sheet {
    private GenericArray<Gtk.Button> keys = new GenericArray<Gtk.Button> ();
    private GenericArray<Option> options;
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box list = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private int at;

    public ListSheet (string title, string? body, GenericArray<Option> options, int at = 0) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.options = options;
        add_css_class ("sheet");
        add_css_class ("pane");
        add_css_class ("solid");
        add_css_class ("list-sheet");
        halign = Gtk.Align.END;
        width_request = u (620);
        var t = new Gtk.Label (title);
        t.add_css_class ("sheet-title");
        t.wrap = true;
        t.wrap_mode = Pango.WrapMode.WORD_CHAR;
        t.lines = 3;
        t.ellipsize = Pango.EllipsizeMode.END;
        t.xalign = 0;
        t.max_width_chars = 1;
        t.hexpand = true;
        append (t);
        if (body != null && body != "") {
            var b = new Gtk.Label (body);
            b.add_css_class ("sheet-body");
            b.wrap = true;
            b.wrap_mode = Pango.WrapMode.WORD_CHAR;
            b.lines = 12;
            b.ellipsize = Pango.EllipsizeMode.END;
            b.xalign = 0;
            b.max_width_chars = 1;
            append (b);
        }
        foreach (var o in options) {
            var k = new Gtk.Button ();
            k.add_css_class ("option");
            if (o.on) k.add_css_class ("on");
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, u (16));
            var l = new Gtk.Label (o.label);
            l.xalign = 0;
            l.hexpand = true;
            l.ellipsize = Pango.EllipsizeMode.END;
            row.append (l);
            if (o.note != "") { var n = new Gtk.Label (o.note); n.add_css_class ("option-note"); row.append (n); }
            if (o.on) { var i = new Gtk.Image.from_icon_name ("object-select-symbolic"); i.pixel_size = u (28); row.append (i); }
            k.child = row;
            k.update_property (Gtk.AccessibleProperty.LABEL, o.label + (o.note != "" ? ", " + o.note : "") + (o.on ? ", chosen" : ""), -1);
            var it = o;
            k.clicked.connect (() => { if (!it.stay) gone (); it.then (); });
            keys.add (k);
            list.append (k);
        }
        var port = new Gtk.Viewport (null, null);
        port.scroll_to_focus = true;
        port.child = list;
        scroll.child = port;
        scroll.vexpand = true;
        scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.EXTERNAL);
        append (scroll);
        this.at = at;
        map.connect (() => Idle.add (() => { choose (this.at); return Source.REMOVE; }));
    }

    private void choose (int i) { if (keys.length == 0) return; at = i.clamp (0, keys.length - 1); keys[at].grab_focus (); }
    public int place { get { return at; } }

    public bool act (Action a) {
        switch (a) {
        case Action.UP: choose (at - 1); break;
        case Action.DOWN: choose (at + 1); break;
        case Action.OK: if (keys.length > 0) keys[at].clicked (); else gone (); break;
        case Action.BACK: case Action.OPTIONS: gone (); break;
        default: break;
        }
        return true;
    }
}

public class KeyboardSheet : Gtk.Box, Sheet {
    private StringBuilder text;
    private Typed then;
    private Gtk.Label shown = new Gtk.Label ("");
    private Gtk.Box rows = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private GenericArray<GenericArray<Gtk.Button>> keys = new GenericArray<GenericArray<Gtk.Button>> ();
    private bool secret;
    private bool address;
    private bool shift;
    private bool symbols;
    private string done_word;
    private int row = 1;
    private int col = 0;

    public KeyboardSheet (string prompt, string start, bool secret, bool address, string done_word, owned Typed then) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.text = new StringBuilder (start);
        this.secret = secret;
        this.address = address;
        this.done_word = done_word;
        this.then = (owned) then;
        add_css_class ("sheet");
        add_css_class ("pane");
        add_css_class ("solid");
        add_css_class ("keyboard");
        valign = Gtk.Align.END;
        var p = new Gtk.Label (prompt);
        p.add_css_class ("keyboard-prompt");
        p.ellipsize = Pango.EllipsizeMode.END;
        p.halign = Gtk.Align.CENTER;
        append (p);
        shown.add_css_class ("keyboard-text");
        shown.ellipsize = Pango.EllipsizeMode.START;
        shown.xalign = 0;
        shown.halign = Gtk.Align.CENTER;
        shown.width_request = u (1160);
        shown.max_width_chars = 1;
        append (shown);
        rows.halign = Gtk.Align.CENTER;
        append (rows);
        lay ();
        map.connect (() => Idle.add (() => { choose (row, col); return Source.REMOVE; }));
        show_text ();
    }

    private void lay () {
        Gtk.Widget? c;
        while ((c = rows.get_first_child ()) != null) rows.remove (c);
        keys = new GenericArray<GenericArray<Gtk.Button>> ();
        foreach (var line in keyboard_rows (symbols, shift, address)) {
            var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, u (12));
            b.add_css_class ("keyboard-row");
            b.halign = Gtk.Align.CENTER;
            var these = new GenericArray<Gtk.Button> ();
            foreach (var word in line.split (" ")) {
                var name = word == "delete" ? "Delete" : word == "shift" ? "Shift" : word == "symbols" ? "?123" : word == "space" ? "Space" : word == "done" ? done_word : word;
                var k = new Gtk.Button.with_label (name);
                k.add_css_class ("letter-key");
                bool named = word.length > 1 && word.char_count () > 1;
                if (named) k.add_css_class ("named");
                if (word == "space") k.add_css_class ("space");
                if (word == "done") k.add_css_class ("done");
                if (word == "shift" && shift) k.add_css_class ("on");
                var w = word;
                k.clicked.connect (() => press (w));
                these.add (k);
                b.append (k);
            }
            keys.add (these);
            rows.append (b);
        }
    }

    private void show_text () {
        shown.label = secret ? string.nfill (text.str.char_count (), '*').replace ("*", "•") : text.str;
        if (text.len == 0) { shown.label = address ? "example.org, or words to search for" : " "; shown.add_css_class ("faint"); }
        else shown.remove_css_class ("faint");
        // a password isn't read out
        shown.update_property (Gtk.AccessibleProperty.LABEL, secret ? "%d characters".printf (text.str.char_count ()) : text.str, -1);
    }

    private void press (string key) {
        switch (key) {
        case "delete": rub_out (); return;
        case "space": type (" "); return;
        case "done": finish (text.str); return;
        case "shift": shift = !shift; break;
        case "symbols": case "abc": symbols = key == "symbols"; break;
        default:
            type (key);
            if (!shift || symbols) return;
            shift = false;          // one capital, as on a phone
            break;
        }
        lay ();
        choose (row, col);
    }
    public void type (string s) { text.append (s); show_text (); }
    public void rub_out () {
        int n = text.str.char_count ();
        if (n > 0) text.truncate (text.str.index_of_nth_char (n - 1));
        show_text ();
    }
    private void finish (string? t) { gone (); then (t); }

    private void choose (int r, int c) {
        row = r.clamp (0, keys.length - 1);
        col = c.clamp (0, keys[row].length - 1);
        keys[row][col].grab_focus ();
    }

    public bool act (Action a) {
        // (a mouse may have moved the focus)
        for (int r = 0; r < keys.length; r++) for (int c = 0; c < keys[r].length; c++) if (keys[r][c].has_css_class ("here")) { row = r; col = c; }
        switch (a) {
        case Action.LEFT: choose (row, col == 0 ? keys[row].length - 1 : col - 1); break;
        case Action.RIGHT: choose (row, (col + 1) % keys[row].length); break;
        case Action.UP: case Action.DOWN:
            int to = row + (a == Action.UP ? -1 : 1);
            if (to < 0 || to >= keys.length) break;
            Graphene.Rect b;
            if (!keys[row][col].compute_bounds (rows, out b)) break;
            double[] starts = {}, widths = {};
            foreach (var k in keys[to]) { Graphene.Rect kb; k.compute_bounds (rows, out kb); starts += kb.get_x (); widths += kb.get_width (); }
            choose (to, nearest (starts, widths, b.get_x () + b.get_width () / 2));
            break;
        case Action.OK: keys[row][col].clicked (); break;
        case Action.PLAY: rub_out (); break;                    // the gamepad's X, as consoles have it
        case Action.OPTIONS: finish (text.str); break;
        case Action.BACK: finish (null); break;
        default: break;
        }
        return true;
    }

    /// A real keyboard's keys, typed straight in.
    public bool key (uint value, Gdk.ModifierType state) {
        if ((state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) != 0) return false;
        if (value == Gdk.Key.BackSpace) { rub_out (); return true; }
        if (value == Gdk.Key.Return || value == Gdk.Key.KP_Enter) {
            // Enter presses the key the arrows went to; straight after typing, it's done
            if (typed_last) finish (text.str); else act (Action.OK);
            return true;
        }
        unichar c = Gdk.keyval_to_unicode (value);
        if (c < 0x20 || c == 0x7f) { typed_last = false; return false; }
        type (c.to_string ());
        typed_last = true;
        return true;
    }
    private bool typed_last;
}

}
