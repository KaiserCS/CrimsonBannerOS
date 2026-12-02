// SPDX-License-Identifier: GPL-3.0-or-later
// Calculator: four functions, by mouse or keyboard (digits, + − × ÷, Enter, Backspace, Delete, Esc). The figure on the
// deck's display, a keypad below: digits plain, operators in the accent, equals the one main key.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Calculator", args, (app, sample) => {
        var calc = new Calc ();
        var win = new Gtk.ApplicationWindow (app);
        win.title = "Calculator";
        win.set_default_size (340, 500);
        var b = body ();
        Gtk.Box actions;
        b.append (header ("calculator", "Calculator", out actions));

        var lcd = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        lcd.add_css_class ("lcd");
        lcd.margin_bottom = 14;
        var pending = new Gtk.Label (" ");
        pending.add_css_class ("lcd-label");
        pending.xalign = 1;
        var display = new Gtk.Label ("0");
        display.add_css_class ("lcd-digits");
        display.xalign = 1;
        display.ellipsize = Pango.EllipsizeMode.END;
        display.selectable = true;
        display.can_focus = false;
        lcd.append (pending);
        lcd.append (display);
        b.append (lcd);
        calc.notify["display"].connect (() => display.label = calc.display);
        calc.notify["pending"].connect (() => pending.label = calc.pending.length > 0 ? calc.pending : " ");

        var keys = new Gtk.Grid ();
        keys.row_homogeneous = true;
        keys.column_homogeneous = true;
        keys.row_spacing = 6;
        keys.column_spacing = 6;
        keys.vexpand = true;
        // label, what it does, column, row, width, kind, tip
        string[] layout = {
            "C", "clear", "0", "0", "1", "fn", "Clear all (Esc)",
            "CE", "entry", "1", "0", "1", "fn", "Clear this number (Delete)",
            "⌫", "back", "2", "0", "1", "fn", "Remove the last digit (Backspace)",
            "÷", "/", "3", "0", "1", "op", "Divide (/)",
            "7", "7", "0", "1", "1", "", "", "8", "8", "1", "1", "1", "", "", "9", "9", "2", "1", "1", "", "",
            "×", "*", "3", "1", "1", "op", "Multiply (*)",
            "4", "4", "0", "2", "1", "", "", "5", "5", "1", "2", "1", "", "", "6", "6", "2", "2", "1", "", "",
            "−", "-", "3", "2", "1", "op", "Subtract (-)",
            "1", "1", "0", "3", "1", "", "", "2", "2", "1", "3", "1", "", "", "3", "3", "2", "3", "1", "", "",
            "+", "+", "3", "3", "1", "op", "Add (+)",
            "0", "0", "0", "4", "2", "", "", ".", ".", "2", "4", "1", "", "",
            "=", "=", "3", "4", "1", "eq", "Equals (Enter)"
        };
        for (int i = 0; i < layout.length; i += 7) {
            var does = layout[i + 1];
            var key = new Gtk.Button.with_label (layout[i]);
            key.add_css_class ("calc-key");
            key.can_focus = false;
            var kind = layout[i + 5];
            if (kind == "fn" || kind == "op") key.add_css_class (kind);
            if (kind == "eq") { key.add_css_class ("suggested-action"); key.add_css_class ("accent"); }
            if (layout[i + 6].length > 0) key.tooltip_text = layout[i + 6];
            key.clicked.connect (() => press (calc, does));
            keys.attach (key, int.parse (layout[i + 2]), int.parse (layout[i + 3]), int.parse (layout[i + 4]), 1);
        }
        b.append (keys);
        win.child = b;

        var k = new Gtk.EventControllerKey ();
        k.key_pressed.connect ((val, code, state) => {
            if ((state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) != 0) return false;
            switch (val) {
            case Gdk.Key.Return: case Gdk.Key.KP_Enter: case Gdk.Key.equal: case Gdk.Key.KP_Equal: press (calc, "="); return true;
            case Gdk.Key.BackSpace: press (calc, "back"); return true;
            case Gdk.Key.Delete: press (calc, "entry"); return true;
            case Gdk.Key.Escape: press (calc, "clear"); return true;
            default: break;
            }
            unichar c = Gdk.keyval_to_unicode (val);
            if (c >= '0' && c <= '9') { press (calc, c.to_string ()); return true; }
            if (c == '.' || c == ',') { press (calc, "."); return true; }
            if (c == '+' || c == '-' || c == '*' || c == '/') { press (calc, c.to_string ()); return true; }
            return false;
        });
        ((Gtk.Widget) win).add_controller (k);

        if (sample) { press (calc, "1"); press (calc, "2"); press (calc, "8"); press (calc, "*"); press (calc, "3"); }
        return win;
    });
}

void press (Calc calc, string what) {
    switch (what) {
    case "clear": calc.clear_all (); break;
    case "entry": calc.clear_entry (); break;
    case "back": calc.backspace (); break;
    case "=": calc.equals (); break;
    case "+": case "-": case "*": case "/": calc.apply_op (what); break;
    default: calc.digit (what); break;
    }
}
