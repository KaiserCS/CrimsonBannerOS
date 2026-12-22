// SPDX-License-Identifier: GPL-3.0-or-later
// Calculator: Standard, Scientific, Engineering and Financial modes, by mouse or keyboard, with a history of what was
// worked out. The figure on the deck's display, the mode's keypad below: digits plain, operators in the accent, equals
// the one main key. In a wide window (maximised, full screen) the history sits beside the keypad; in a narrow one it
// takes the keypad's place while it's open (Ctrl+H). Alt+1 to Alt+4 change mode.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Calculator", args, (app, sample) => new CalcWindow (app, sample));
}

/// From this width the history sits beside the keypad.
const int SIDE_BY_SIDE = 640;

/// Holds the window's row and says when its width crosses SIDE_BY_SIDE, or changes while wide (after the allocation,
/// so the change lays out afresh).
class WidthWatch : Gtk.Widget {
    public bool wide { get; private set; }
    public int last_width { get; private set; }
    public Gtk.Box row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
    public signal void changed ();
    private int told_width = -1;
    private uint idle;

    public WidthWatch () { row.set_parent (this); }

    public override Gtk.SizeRequestMode get_request_mode () { return row.get_request_mode (); }

    public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        row.measure (orientation, for_size, out minimum, out natural, out minimum_baseline, out natural_baseline);
    }

    public override void size_allocate (int width, int height, int baseline) {
        row.allocate (width, height, baseline, null);
        last_width = width;
        bool crossed = (width >= SIDE_BY_SIDE) != wide;
        if ((crossed || (wide && width != told_width)) && idle == 0) idle = Idle.add (() => {
            idle = 0;
            told_width = last_width;
            wide = last_width >= SIDE_BY_SIDE;
            changed ();
            return GLib.Source.REMOVE;
        });
    }

    public override void dispose () {
        if (idle != 0) { GLib.Source.remove (idle); idle = 0; }
        row.unparent ();
        base.dispose ();
    }
}

class CalcWindow : Gtk.ApplicationWindow {
    private Calc calc = new Calc ();
    private CalcStore store;
    private Tvm tvm = new Tvm ();
    private CalcMode mode = CalcMode.STANDARD;

    private Gtk.Box page;
    private Gtk.Label pending = new Gtk.Label (" ");
    private Gtk.Label figure = new Gtk.Label ("0");
    private Gtk.Grid readouts = new Gtk.Grid ();
    private Gtk.Label[] readout_values = {};
    private Gtk.DropDown mode_menu;
    private Gtk.ToggleButton history_button = new Gtk.ToggleButton ();
    private Gtk.Box tools = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Gtk.Button angle_button = new Gtk.Button ();
    private Gtk.ToggleButton second = new Gtk.ToggleButton.with_label ("2nd");
    private Gtk.ToggleButton hyp = new Gtk.ToggleButton.with_label ("hyp");
    private Gtk.Stack pads = new Gtk.Stack ();
    private Gtk.Stack keys_or_history = new Gtk.Stack ();
    private Gtk.Box history_holder = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box side = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private WidthWatch row = new WidthWatch ();
    private Gtk.Box history_panel;
    private Gtk.ListBox history_list = new Gtk.ListBox ();
    private Gtk.Stack history_stack = new Gtk.Stack ();
    private Gtk.Button clear_history;
    // the keys whose job changes with 2nd and hyp: the button, and what it does plainly
    private Gtk.Button[] shifting = {};
    private string[] shifting_does = {};
    // Financial
    private Gtk.Entry[] tvm_entries = new Gtk.Entry[5];
    private Gtk.DropDown per_year;
    private Gtk.DropDown due;
    private Gtk.Label tvm_summary = new Gtk.Label ("");
    private Gtk.Label tvm_status;

    private const int[] PER_YEAR = { 1, 2, 4, 12, 26, 52 };

    public CalcWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Calculator");
        set_default_size (380, 620);
        store = new CalcStore (CalcStore.default_path ());
        // the sample (for screenshots) leaves the person's own history alone
        if (sample) store.saving = false; else store.load ();

        page = body ();
        Gtk.Box actions;
        page.append (header ("calculator", "Calculator", out actions));
        mode_menu = choice ({ "Standard", "Scientific", "Engineering", "Financial" }, 150);
        mode_menu.tooltip_text = "Mode (Alt+1 to Alt+4)";
        mode_menu.update_property (Gtk.AccessibleProperty.LABEL, "Mode", -1);
        actions.append (mode_menu);
        history_button.icon_name = "document-open-recent-symbolic";
        history_button.add_css_class ("flat");
        history_button.tooltip_text = "History (Ctrl+H)";
        history_button.update_property (Gtk.AccessibleProperty.LABEL, "History", -1);
        actions.append (history_button);

        var main = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        main.hexpand = true;
        main.append (make_lcd ());
        main.append (make_tools ());
        pads.vexpand = true;
        pads.add_named (keypad (STANDARD_KEYS, false), "standard");
        pads.add_named (keypad (SCIENTIFIC_KEYS, true), "scientific");
        pads.add_named (keypad (ENGINEERING_KEYS, true), "engineering");
        pads.add_named (financial_page (), "financial");
        keys_or_history.vexpand = true;
        keys_or_history.add_named (pads, "keys");
        history_holder.vexpand = true;
        keys_or_history.add_named (history_holder, "history");
        main.append (keys_or_history);
        row.vexpand = true;
        row.row.append (main);
        history_panel = make_history ();
        side.append (history_panel);
        side.visible = false;
        side.hexpand = false;
        row.row.append (side);
        page.append (row);
        child = glass_page (this, page);

        calc.notify["display"].connect (() => { figure.label = calc.display; refresh_readouts (); });
        calc.notify["pending"].connect (() => pending.label = calc.pending.length > 0 ? calc.pending : " ");
        calc.calculated.connect ((expression, result) => store.add (expression, result));
        store.changed.connect (fill_history);
        row.changed.connect (place_history);
        history_button.toggled.connect (place_history);
        mode_menu.notify["selected"].connect (() => set_mode ((CalcMode) mode_menu.selected));

        calc.angle = store.angle;
        angle_button.label = calc.angle.label ();
        fill_history ();
        set_mode (store.mode);
        place_history ();

        var k = new Gtk.EventControllerKey ();
        k.key_pressed.connect (on_key);
        ((Gtk.Widget) this).add_controller (k);

        if (sample) {
            foreach (var seq in new string[] { "12 + 30 =", "144 sqrt =", "200 + 10 percent =" }) run_keys (seq);
            calc.clear_all ();
            run_keys ("128 * 3");
        }
    }

    // ───────── The display ─────────

    private Gtk.Widget make_lcd () {
        var lcd = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        lcd.add_css_class ("lcd");
        lcd.add_css_class ("lcd-glass");
        lcd.margin_bottom = 12;
        pending.add_css_class ("lcd-label");
        pending.xalign = 1;
        pending.ellipsize = Pango.EllipsizeMode.START;
        figure.add_css_class ("lcd-digits");
        figure.xalign = 1;
        figure.ellipsize = Pango.EllipsizeMode.END;
        figure.selectable = true;
        figure.can_focus = false;
        lcd.append (pending);
        lcd.append (figure);
        // Engineering: the number with its SI prefix, and its whole part in hex, octal and binary
        readouts.column_spacing = 12;
        readouts.row_spacing = 1;
        readouts.margin_top = 4;
        string[] names = { "SI", "HEX", "OCT", "BIN" };
        for (int i = 0; i < names.length; i++) {
            var n = new Gtk.Label (names[i]);
            n.add_css_class ("lcd-label");
            n.xalign = 0;
            n.valign = Gtk.Align.START;
            var v = new Gtk.Label ("");
            v.add_css_class ("lcd-label");
            v.add_css_class ("lcd-readout");
            v.xalign = 1;
            v.hexpand = true;
            v.wrap = true;
            v.wrap_mode = Pango.WrapMode.CHAR;
            // at least twenty characters a line, so a 64-bit binary number takes four lines at most
            v.width_chars = 20;
            v.selectable = true;
            v.can_focus = false;
            readouts.attach (n, 0, i);
            readouts.attach (v, 1, i);
            readout_values += v;
        }
        lcd.append (readouts);
        return lcd;
    }

    private void refresh_readouts () {
        if (mode != CalcMode.ENGINEERING) return;
        double v = calc.display == "Error" ? double.NAN : calc.value;
        readout_values[0].label = v.is_finite () ? Calc.format_si (v) : "—";
        uint[] bases = { 16, 8, 2 };
        for (int i = 0; i < 3; i++) readout_values[i + 1].label = Calc.in_base (v, bases[i]) ?? "—";
    }

    // Scientific's angle unit, 2nd and hyp
    private Gtk.Widget make_tools () {
        tools.margin_bottom = 8;
        angle_button.add_css_class ("pill");
        angle_button.add_css_class ("lit-pill");
        angle_button.tooltip_text = "Angle unit: degrees, radians or gradians";
        angle_button.clicked.connect (() => {
            calc.angle = calc.angle.next ();
            angle_button.label = calc.angle.label ();
            store.angle = calc.angle;
            store.try_save ();
        });
        tools.append (angle_button);
        second.tooltip_text = "Second functions: inverse trigonometry, cubes and roots";
        hyp.tooltip_text = "Hyperbolic functions";
        foreach (var t in new Gtk.ToggleButton[] { second, hyp }) {
            t.add_css_class ("pill");
            t.add_css_class ("lit-pill");
            t.toggled.connect (() => {
                if (t.active) t.add_css_class ("on"); else t.remove_css_class ("on");
                relabel ();
            });
            tools.append (t);
        }
        return tools;
    }

    // ───────── Keypads ─────────

    // label, what it does, column, row, width, kind, what it is (its tooltip and accessible name)
    private const string[] STANDARD_KEYS = {
        "%", "percent", "0", "0", "1", "fn", "Percent (%)",
        "CE", "entry", "1", "0", "1", "fn", "Clear this number (Delete)",
        "C", "clear", "2", "0", "1", "fn", "Clear all (Esc)",
        "⌫", "back", "3", "0", "1", "fn", "Remove the last digit (Backspace)",
        "1/x", "recip", "0", "1", "1", "fn", "Reciprocal (R)",
        "x²", "sqr", "1", "1", "1", "fn", "Square (Q)",
        "√x", "sqrt", "2", "1", "1", "fn", "Square root (@)",
        "÷", "/", "3", "1", "1", "op", "Divide (/)",
        "7", "7", "0", "2", "1", "", "", "8", "8", "1", "2", "1", "", "", "9", "9", "2", "2", "1", "", "",
        "×", "*", "3", "2", "1", "op", "Multiply (*)",
        "4", "4", "0", "3", "1", "", "", "5", "5", "1", "3", "1", "", "", "6", "6", "2", "3", "1", "", "",
        "−", "-", "3", "3", "1", "op", "Subtract (-)",
        "1", "1", "0", "4", "1", "", "", "2", "2", "1", "4", "1", "", "", "3", "3", "2", "4", "1", "", "",
        "+", "+", "3", "4", "1", "op", "Add (+)",
        "±", "negate", "0", "5", "1", "", "Change sign (F9)",
        "0", "0", "1", "5", "1", "", "", ".", ".", "2", "5", "1", "", "Decimal point",
        "=", "=", "3", "5", "1", "eq", "Equals (Enter)"
    };

    private const string[] SCIENTIFIC_KEYS = {
        "π", "pi", "0", "0", "1", "fn", "Pi (P)",
        "e", "e", "1", "0", "1", "fn", "Euler's number (E)",
        "CE", "entry", "2", "0", "1", "fn", "Clear this number (Delete)",
        "C", "clear", "3", "0", "1", "fn", "Clear all (Esc)",
        "⌫", "back", "4", "0", "1", "fn", "Remove the last digit (Backspace)",
        "sin", "sin", "0", "1", "1", "fn", "Sine (S)",
        "cos", "cos", "1", "1", "1", "fn", "Cosine (O)",
        "tan", "tan", "2", "1", "1", "fn", "Tangent (T)",
        "x²", "sqr", "3", "1", "1", "fn", "Square (Q)",
        "xʸ", "^", "4", "1", "1", "fn", "Power (^)",
        "|x|", "abs", "0", "2", "1", "fn", "Absolute value",
        "exp", "exp-entry", "1", "2", "1", "fn", "Times ten to the power (X)",
        "mod", "mod", "2", "2", "1", "fn", "Remainder",
        "n!", "fact", "3", "2", "1", "fn", "Factorial (!)",
        "1/x", "recip", "4", "2", "1", "fn", "Reciprocal (R)",
        "√x", "sqrt", "0", "3", "1", "fn", "Square root (@)",
        "(", "(", "1", "3", "1", "fn", "Open bracket (()",
        ")", ")", "2", "3", "1", "fn", "Close bracket ())",
        "%", "percent", "3", "3", "1", "fn", "Percent (%)",
        "÷", "/", "4", "3", "1", "op", "Divide (/)",
        "10ˣ", "pow10", "0", "4", "1", "fn", "Ten to the power",
        "7", "7", "1", "4", "1", "", "", "8", "8", "2", "4", "1", "", "", "9", "9", "3", "4", "1", "", "",
        "×", "*", "4", "4", "1", "op", "Multiply (*)",
        "log", "log", "0", "5", "1", "fn", "Common logarithm (L)",
        "4", "4", "1", "5", "1", "", "", "5", "5", "2", "5", "1", "", "", "6", "6", "3", "5", "1", "", "",
        "−", "-", "4", "5", "1", "op", "Subtract (-)",
        "ln", "ln", "0", "6", "1", "fn", "Natural logarithm (N)",
        "1", "1", "1", "6", "1", "", "", "2", "2", "2", "6", "1", "", "", "3", "3", "3", "6", "1", "", "",
        "+", "+", "4", "6", "1", "op", "Add (+)",
        "±", "negate", "0", "7", "1", "", "Change sign (F9)",
        "0", "0", "1", "7", "2", "", "", ".", ".", "3", "7", "1", "", "Decimal point",
        "=", "=", "4", "7", "1", "eq", "Equals (Enter)"
    };

    private const string[] ENGINEERING_KEYS = {
        "p", "si:p", "0", "0", "1", "fn", "Pico, ×10⁻¹²",
        "n", "si:n", "1", "0", "1", "fn", "Nano, ×10⁻⁹",
        "µ", "si:µ", "2", "0", "1", "fn", "Micro, ×10⁻⁶",
        "m", "si:m", "3", "0", "1", "fn", "Milli, ×10⁻³",
        "C", "clear", "4", "0", "1", "fn", "Clear all (Esc)",
        "k", "si:k", "0", "1", "1", "fn", "Kilo, ×10³",
        "M", "si:M", "1", "1", "1", "fn", "Mega, ×10⁶",
        "G", "si:G", "2", "1", "1", "fn", "Giga, ×10⁹",
        "T", "si:T", "3", "1", "1", "fn", "Tera, ×10¹²",
        "⌫", "back", "4", "1", "1", "fn", "Remove the last digit (Backspace)",
        "AND", "and", "0", "2", "1", "fn", "Bitwise AND (&)",
        "OR", "or", "1", "2", "1", "fn", "Bitwise OR (|)",
        "XOR", "xor", "2", "2", "1", "fn", "Bitwise exclusive OR",
        "NOT", "not", "3", "2", "1", "fn", "Bitwise NOT (~)",
        "CE", "entry", "4", "2", "1", "fn", "Clear this number (Delete)",
        "Lsh", "lsh", "0", "3", "1", "fn", "Shift left (<)",
        "Rsh", "rsh", "1", "3", "1", "fn", "Shift right (>)",
        "(", "(", "2", "3", "1", "fn", "Open bracket (()",
        ")", ")", "3", "3", "1", "fn", "Close bracket ())",
        "÷", "/", "4", "3", "1", "op", "Divide (/)",
        "xʸ", "^", "0", "4", "1", "fn", "Power (^)",
        "7", "7", "1", "4", "1", "", "", "8", "8", "2", "4", "1", "", "", "9", "9", "3", "4", "1", "", "",
        "×", "*", "4", "4", "1", "op", "Multiply (*)",
        "√x", "sqrt", "0", "5", "1", "fn", "Square root (@)",
        "4", "4", "1", "5", "1", "", "", "5", "5", "2", "5", "1", "", "", "6", "6", "3", "5", "1", "", "",
        "−", "-", "4", "5", "1", "op", "Subtract (-)",
        "1/x", "recip", "0", "6", "1", "fn", "Reciprocal (R)",
        "1", "1", "1", "6", "1", "", "", "2", "2", "2", "6", "1", "", "", "3", "3", "3", "6", "1", "", "",
        "+", "+", "4", "6", "1", "op", "Add (+)",
        "±", "negate", "0", "7", "1", "", "Change sign (F9)",
        "0", "0", "1", "7", "2", "", "", ".", ".", "3", "7", "1", "", "Decimal point",
        "=", "=", "4", "7", "1", "eq", "Equals (Enter)"
    };

    private Gtk.Grid keypad (string[] layout, bool dense) {
        var keys = new Gtk.Grid ();
        keys.add_css_class ("calc-keys");
        keys.add_css_class ("key-tray");
        if (dense) keys.add_css_class ("dense");
        keys.row_homogeneous = true;
        keys.column_homogeneous = true;
        keys.row_spacing = 6;
        keys.column_spacing = 6;
        keys.vexpand = true;
        for (int i = 0; i < layout.length; i += 7) {
            var does = layout[i + 1];
            var key = new Gtk.Button.with_label (layout[i]);
            key.add_css_class ("calc-key");
            key.add_css_class ("raised-key");
            key.can_focus = false;
            var kind = layout[i + 5];
            if (kind == "fn" || kind == "op") key.add_css_class (kind);
            if (kind == "eq") { key.add_css_class ("suggested-action"); key.add_css_class ("accent"); }
            var what = layout[i + 6];
            if (what.length > 0) {
                key.tooltip_text = what;
                var name = what.contains (" (") ? what.substring (0, what.index_of (" (")) : what;
                key.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
            }
            if (dense && does in SHIFTING) { shifting += key; shifting_does += does; }
            key.clicked.connect (() => press (shifted (does)));
            keys.attach (key, int.parse (layout[i + 2]), int.parse (layout[i + 3]), int.parse (layout[i + 4]), 1);
        }
        return keys;
    }

    private const string[] SHIFTING = { "sin", "cos", "tan", "sqr", "^", "sqrt", "pow10", "ln" };

    // what a key does with 2nd and hyp (only Scientific shows them)
    private string shifted (string does) {
        if (mode != CalcMode.SCIENTIFIC) return does;
        bool s = second.active, h = hyp.active;
        switch (does) {
        case "sin": case "cos": case "tan": return (s ? "a" : "") + does + (h ? "h" : "");
        case "sqr": return s ? "cube" : does;
        case "^": return s ? "root" : does;
        case "sqrt": return s ? "cbrt" : does;
        case "pow10": return s ? "pow2" : does;
        case "ln": return s ? "exp" : does;
        default: return does;
        }
    }

    private void relabel () {
        bool s = second.active, h = hyp.active;
        for (int i = 0; i < shifting.length; i++) {
            var does = shifting_does[i];
            string label, name;
            switch (does) {
            case "sin": case "cos": case "tan":
                label = does + (h ? "h" : "") + (s ? "⁻¹" : "");
                var plain = does == "sin" ? "sine" : does == "cos" ? "cosine" : "tangent";
                name = (s ? "Inverse " : "") + (h ? "hyperbolic " : "") + plain;
                name = name.get_char (0).toupper ().to_string () + name.substring (name.index_of_nth_char (1));
                break;
            case "sqr": label = s ? "x³" : "x²"; name = s ? "Cube" : "Square"; break;
            case "^": label = s ? "ʸ√x" : "xʸ"; name = s ? "Y-th root" : "Power"; break;
            case "sqrt": label = s ? "∛x" : "√x"; name = s ? "Cube root" : "Square root"; break;
            case "pow10": label = s ? "2ˣ" : "10ˣ"; name = s ? "Two to the power" : "Ten to the power"; break;
            default: label = s ? "eˣ" : "ln"; name = s ? "E to the power" : "Natural logarithm"; break;
            }
            shifting[i].label = label;
            shifting[i].tooltip_text = name;
            shifting[i].update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        }
    }

    private void press (string what) {
        switch (what) {
        case "clear": calc.clear_all (); break;
        case "entry": calc.clear_entry (); break;
        case "back": calc.backspace (); break;
        case "=": calc.equals (); break;
        case "(": calc.open_bracket (); break;
        case ")": calc.close_bracket (); break;
        case "negate": calc.negate (); break;
        case "percent": calc.percent (); break;
        case "exp-entry": calc.exponent (); break;
        case "pi": case "e": calc.constant (what); break;
        case "+": case "-": case "*": case "/": case "^": case "root": case "mod":
        case "and": case "or": case "xor": case "lsh": case "rsh":
            calc.apply_op (what);
            break;
        default:
            if (what.length == 1 && (what[0].isdigit () || what == ".")) calc.digit (what);
            else calc.unary (what);
            break;
        }
    }

    // the sample's sums: numbers digit by digit, anything else as its key
    private void run_keys (string seq) {
        foreach (var k in seq.split (" ")) {
            if (k[0].isdigit ()) foreach (var ch in k.to_utf8 ()) press (ch.to_string ());
            else press (k);
        }
    }

    private bool on_key (uint val, uint code, Gdk.ModifierType state) {
        bool ctrl = (state & Gdk.ModifierType.CONTROL_MASK) != 0, alt = (state & Gdk.ModifierType.ALT_MASK) != 0;
        if (alt && !ctrl && val >= Gdk.Key.@1 && val <= Gdk.Key.@4) { mode_menu.selected = val - Gdk.Key.@1; return true; }
        if (ctrl && !alt && (val == Gdk.Key.h || val == Gdk.Key.H)) {
            if (!row.wide) history_button.active = !history_button.active;
            return true;
        }
        if (ctrl || alt) return false;
        // Financial's fields take their own typing
        if (mode == CalcMode.FINANCIAL) return false;
        bool more = mode != CalcMode.STANDARD;
        switch (val) {
        case Gdk.Key.Return: case Gdk.Key.KP_Enter: case Gdk.Key.equal: case Gdk.Key.KP_Equal: press ("="); return true;
        case Gdk.Key.BackSpace: press ("back"); return true;
        case Gdk.Key.Delete: press ("entry"); return true;
        case Gdk.Key.Escape: press ("clear"); return true;
        case Gdk.Key.F9: press ("negate"); return true;
        default: break;
        }
        unichar c = Gdk.keyval_to_unicode (val);
        if (c >= '0' && c <= '9') { press (c.to_string ()); return true; }
        switch (c) {
        case '.': case ',': press ("."); return true;
        case '+': case '-': case '*': case '/': press (c.to_string ()); return true;
        case '%': press ("percent"); return true;
        case 'r': case 'R': press ("recip"); return true;
        case 'q': case 'Q': press (shifted ("sqr")); return true;
        case '@': press (shifted ("sqrt")); return true;
        default: break;
        }
        if (!more) return false;
        switch (c) {
        case '(': press ("("); return true;
        case ')': press (")"); return true;
        case '^': press (shifted ("^")); return true;
        default: break;
        }
        if (mode == CalcMode.SCIENTIFIC) {
            switch (c) {
            case '!': press ("fact"); return true;
            case 'p': case 'P': press ("pi"); return true;
            case 'e': case 'E': press ("e"); return true;
            case 'x': case 'X': press ("exp-entry"); return true;
            case 's': case 'S': press (shifted ("sin")); return true;
            case 'o': case 'O': press (shifted ("cos")); return true;
            case 't': case 'T': press (shifted ("tan")); return true;
            case 'l': case 'L': press ("log"); return true;
            case 'n': case 'N': press (shifted ("ln")); return true;
            default: return false;
            }
        }
        switch (c) {
        case '&': press ("and"); return true;
        case '|': press ("or"); return true;
        case '~': press ("not"); return true;
        case '<': press ("lsh"); return true;
        case '>': press ("rsh"); return true;
        default: return false;
        }
    }

    // ───────── Modes ─────────

    private void set_mode (CalcMode m) {
        if ((CalcMode) mode_menu.selected != m) { mode_menu.selected = m; return; }
        bool changed = m != mode || pads.visible_child_name != m.id ();
        mode = m;
        pads.visible_child_name = m.id ();
        readouts.visible = m == CalcMode.ENGINEERING;
        if (m != CalcMode.SCIENTIFIC) { second.active = false; hyp.active = false; }
        // a mode keeps the number shown but not the calculation in progress, whose rules it may not share
        double v = calc.display == "Error" ? 0 : calc.value;
        calc.precedence = m == CalcMode.SCIENTIFIC || m == CalcMode.ENGINEERING;
        calc.engineering = m == CalcMode.ENGINEERING;
        if (changed) { calc.clear_all (); if (v != 0) calc.recall (v); }
        refresh_readouts ();
        place_history ();
        if (store.mode != m) { store.mode = m; store.try_save (); }
    }

    // ───────── History ─────────

    private Gtk.Box make_history () {
        var panel = Crimson.panel ();
        panel.vexpand = true;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var title = Crimson.kicker ("History");
        title.hexpand = true;
        title.xalign = 0;
        top.append (title);
        clear_history = new Gtk.Button.from_icon_name ("user-trash-symbolic");
        clear_history.add_css_class ("flat");
        clear_history.tooltip_text = "Clear history";
        clear_history.update_property (Gtk.AccessibleProperty.LABEL, "Clear history", -1);
        clear_history.clicked.connect (() => store.clear ());
        top.append (clear_history);
        panel.append (top);
        history_list.selection_mode = Gtk.SelectionMode.NONE;
        // the history is a paper till roll (DESIGN.md, "Deck keys")
        history_list.add_css_class ("till-roll");
        history_list.update_property (Gtk.AccessibleProperty.LABEL, "History", -1);
        history_list.row_activated.connect ((r) => {
            var e = store.entries[r.get_index ()];
            calc.recall (Calc.parse (e.result));
            if (!row.wide) history_button.active = false;
        });
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = history_list;
        history_stack.add_named (Crimson.empty_state ("document-open-recent-symbolic", "There's no history yet",
            "Calculations you finish with = appear here. Choose one to use its result again."), "empty");
        history_stack.add_named (scroll, "list");
        history_stack.vexpand = true;
        panel.append (history_stack);
        var note = Crimson.muted ("Kept on this computer only.");
        note.add_css_class ("caption");
        note.xalign = 0;
        panel.append (note);
        return panel;
    }

    private void fill_history () {
        Gtk.Widget? c;
        while ((c = history_list.get_first_child ()) != null) history_list.remove (c);
        foreach (var e in store.entries) {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            box.margin_start = 10; box.margin_end = 10; box.margin_top = 6; box.margin_bottom = 6;
            var x = new Gtk.Label (e.expression + " =");
            x.add_css_class ("caption");
            x.add_css_class ("dim-label");
            x.xalign = 1;
            x.wrap = true;
            x.wrap_mode = Pango.WrapMode.WORD_CHAR;
            var r = new Gtk.Label (e.result);
            r.add_css_class ("calc-history-result");
            r.xalign = 1;
            r.wrap = true;
            r.wrap_mode = Pango.WrapMode.CHAR;
            box.append (x);
            box.append (r);
            var item = new Gtk.ListBoxRow ();
            item.child = box;
            item.tooltip_text = "Use this result";
            item.update_property (Gtk.AccessibleProperty.LABEL, "%s equals %s".printf (e.expression, e.result), -1);
            history_list.append (item);
        }
        history_stack.visible_child_name = store.entries.length > 0 ? "list" : "empty";
        clear_history.sensitive = store.entries.length > 0;
    }

    // beside the keypad when the window is wide, in its place while open when it's narrow
    private void place_history () {
        bool wide = row.wide;
        var want = wide ? side : history_holder;
        var parent = history_panel.get_parent ();
        if (parent != want) {
            if (parent != null) ((Gtk.Box) parent).remove (history_panel);
            want.append (history_panel);
        }
        side.visible = wide;
        // the history takes about a third of a wide window, within reason
        side.width_request = wide ? int.max (260, int.min (420, row.last_width * 3 / 10)) : -1;
        history_button.visible = !wide;
        bool in_place = !wide && history_button.active;
        keys_or_history.visible_child_name = in_place ? "history" : "keys";
        tools.visible = mode == CalcMode.SCIENTIFIC && !in_place;
        if (wide) page.add_css_class ("calc-wide"); else page.remove_css_class ("calc-wide");
    }

    // ───────── Financial ─────────

    private Gtk.Widget financial_page () {
        var form = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        form.margin_top = 4;
        form.append (Crimson.kicker ("Loan or savings"));
        string[] names = { "Payments (N)", "Yearly interest % (I/Y)", "Present value (PV)", "Payment (PMT)", "Future value (FV)" };
        string[] tips = {
            "How many payments there are in all",
            "The interest rate for a year, as a percentage",
            "What the loan or saving is worth now",
            "What's paid each period",
            "What's left or saved at the end"
        };
        var grid = new Gtk.Grid ();
        grid.row_spacing = 8;
        grid.column_spacing = 10;
        for (int i = 0; i < 5; i++) {
            var f = (TvmField) i;
            var l = new Gtk.Label (names[i]);
            l.xalign = 0;
            l.hexpand = true;
            l.tooltip_text = tips[i];
            var e = new Gtk.Entry ();
            e.width_chars = 10;
            e.input_purpose = Gtk.InputPurpose.NUMBER;
            e.xalign = 1;
            e.tooltip_text = tips[i];
            e.update_property (Gtk.AccessibleProperty.LABEL, names[i], -1);
            e.activate.connect (() => solve_missing ());
            tvm_entries[i] = e;
            var solve = Crimson.pill ("Solve");
            solve.tooltip_text = "Work out %s from the other four".printf (Tvm.short_name (f));
            solve.update_property (Gtk.AccessibleProperty.LABEL, "Solve %s".printf (names[i]), -1);
            solve.clicked.connect (() => solve_tvm (f));
            grid.attach (l, 0, i);
            grid.attach (e, 1, i);
            grid.attach (solve, 2, i);
        }
        tvm_entries[TvmField.N].text = "360";
        tvm_entries[TvmField.RATE].text = "5";
        tvm_entries[TvmField.PV].text = "200000";
        tvm_entries[TvmField.FV].text = "0";
        form.append (grid);
        per_year = choice ({ "Yearly", "Half-yearly", "Quarterly", "Monthly", "Fortnightly", "Weekly" }, 150);
        per_year.selected = 3;
        per_year.update_property (Gtk.AccessibleProperty.LABEL, "Payments per year", -1);
        form.append (form_row ("Payments", per_year));
        due = choice ({ "At the end of each period", "At the start of each period" }, 220);
        due.update_property (Gtk.AccessibleProperty.LABEL, "Payments due", -1);
        form.append (form_row ("Due", due));
        tvm_summary.add_css_class ("caption");
        tvm_summary.xalign = 0;
        tvm_summary.wrap = true;
        tvm_summary.visible = false;
        form.append (tvm_summary);
        tvm_status = status_line ();
        tvm_status.add_css_class ("danger-text");
        form.append (tvm_status);
        var how = Crimson.muted ("Fill in four figures and solve for the fifth, or press Enter to solve the empty one. Money you pay out is negative and money you receive is positive: a loan's present value is positive and its payments negative.");
        how.add_css_class ("caption");
        how.xalign = 0;
        how.wrap = true;
        how.margin_top = 4;
        form.append (how);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = form;
        return scroll;
    }

    // Enter in a field solves the one left empty, when exactly one is
    private void solve_missing () {
        int empty = -1, count = 0;
        for (int i = 0; i < 5; i++) if (tvm_entries[i].text.strip () == "") { empty = i; count++; }
        if (count == 1) solve_tvm ((TvmField) empty);
        else tvm_status.label = count == 0 ? "Choose Solve beside the figure to work out." : "Fill in four of the five figures.";
    }

    private void solve_tvm (TvmField f) {
        double[] got = new double[5];
        for (int i = 0; i < 5; i++) {
            if (i == f) continue;
            var t = tvm_entries[i].text.strip ().replace (",", "").replace (" ", "");
            if (t == "") { got[i] = 0; continue; }
            if (!double.try_parse (t, out got[i])) {
                tvm_status.label = "%s isn't a number. Check it and solve again.".printf (Tvm.short_name ((TvmField) i));
                tvm_entries[i].grab_focus ();
                return;
            }
        }
        tvm.n = got[TvmField.N];
        tvm.rate = got[TvmField.RATE];
        tvm.pv = got[TvmField.PV];
        tvm.pmt = got[TvmField.PMT];
        tvm.fv = got[TvmField.FV];
        tvm.per_year = PER_YEAR[per_year.selected];
        tvm.at_start = due.selected == 1;
        double r = tvm.solve (f);
        if (r.is_nan ()) {
            tvm_status.label = f == TvmField.RATE || f == TvmField.N
                ? "No %s makes these figures agree. Check the signs: money paid out is negative.".printf (Tvm.short_name (f))
                : "These figures have no answer. Check the number of payments.";
            tvm_summary.visible = false;
            return;
        }
        tvm_status.label = "";
        var shown = Tvm.figure (f, r);
        tvm_entries[f].text = shown;
        tvm_summary.label = "Total of payments %s · Total interest %s".printf (
            Tvm.figure (TvmField.PMT, tvm.total_payments ().abs ()), Tvm.figure (TvmField.PMT, tvm.total_interest ().abs ()));
        tvm_summary.visible = true;
        calc.recall (Calc.parse (shown));
        string[] parts = {};
        for (int i = 0; i < 5; i++) if (i != f) parts += "%s %s".printf (Tvm.short_name ((TvmField) i), Tvm.figure ((TvmField) i, got[i]));
        var expression = "%s from %s".printf (Tvm.short_name (f), string.joinv (", ", parts));
        pending.label = Tvm.short_name (f) + " =";
        store.add (expression, shown);
    }
}
