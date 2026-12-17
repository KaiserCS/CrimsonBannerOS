// SPDX-License-Identifier: GPL-3.0-or-later
// What Calculator works out and keeps, apart from its window (so the tests need no screen): the keypad's arithmetic in
// four modes, the history of calculations and the mode it was left in, and the time value of money for Financial.
namespace Utility {

// ───────── Modes ─────────

/// The calculator's modes, as its mode menu lists them.
public enum CalcMode {
    STANDARD, SCIENTIFIC, ENGINEERING, FINANCIAL;

    public string id () {
        switch (this) {
        case SCIENTIFIC: return "scientific";
        case ENGINEERING: return "engineering";
        case FINANCIAL: return "financial";
        default: return "standard";
        }
    }

    public string title () {
        switch (this) {
        case SCIENTIFIC: return "Scientific";
        case ENGINEERING: return "Engineering";
        case FINANCIAL: return "Financial";
        default: return "Standard";
        }
    }

    public static CalcMode from_id (string? id) {
        switch (id) {
        case "scientific": return SCIENTIFIC;
        case "engineering": return ENGINEERING;
        case "financial": return FINANCIAL;
        default: return STANDARD;
        }
    }
}

/// How trigonometry reads its angles.
public enum Angle {
    DEGREES, RADIANS, GRADIANS;

    public string label () {
        switch (this) {
        case RADIANS: return "RAD";
        case GRADIANS: return "GRAD";
        default: return "DEG";
        }
    }

    public string id () { return label ().down (); }

    public static Angle from_id (string? id) {
        switch (id) {
        case "rad": return RADIANS;
        case "grad": return GRADIANS;
        default: return DEGREES;
        }
    }

    public Angle next () { return this == DEGREES ? RADIANS : this == RADIANS ? GRADIANS : DEGREES; }
}

// ───────── The keypad's arithmetic ─────────

/// The calculator's arithmetic. In Standard each operator works out what came before it (2 + 3 × 4 = 20), as a desk
/// calculator does; with precedence (Scientific and Engineering) multiplication comes before addition, powers before
/// both, and brackets group (2 + 3 × 4 = 14). Functions (sin, x², n!, …) act on the number shown.
public class Calc : Object {
    public string display { get; private set; default = "0"; }
    /// The calculation so far ("2 + sqr(3) ×"), or "": after Equals it ends with " =".
    public string pending { get; private set; default = ""; }
    /// Operator precedence and brackets (Scientific and Engineering); without it operators chain left to right.
    public bool precedence { get; set; }
    public Angle angle { get; set; default = Angle.DEGREES; }
    /// Results in engineering notation (exponents in threes: 4.7E+03).
    public bool engineering {
        get { return eng; }
        set { eng = value; if (!typing && display != "Error") display = show (entry); refresh_pending (); }
    }
    /// The number the keypad would use now.
    public double value { get { return current (); } }
    /// How many brackets are open.
    public int open_brackets { get { return opens.length; } }

    /// Equals worked something out: the calculation as written, and its result.
    public signal void calculated (string expression, string result);

    private bool eng;
    private double[] values = {};
    private string[] ops = {};                 // operators waiting for their right side, and "(" for each bracket
    private string[] tokens = {};              // the calculation so far, as written
    private int[] opens = {};                  // where in tokens each open bracket starts
    private double entry;                      // the number shown, when it isn't being typed
    private string? entry_text;                // how that number reads in the calculation, when not as its figure ("sin(30)")
    private bool typing;                       // digits are being typed into the display
    private bool after_op;                     // the last key was an operator (another one replaces it)
    private bool done;                         // the last key was Equals (a digit starts a new calculation)

    /// The longest number the display takes while typing.
    public const int MAX_TYPED = 32;

    public static double parse (string s) {
        var t = s;
        if (t.has_suffix ("E+") || t.has_suffix ("E-")) t = t.substring (0, t.length - 2);
        else if (t.has_suffix ("E")) t = t.substring (0, t.length - 1);
        double v;
        return double.try_parse (t, out v) ? v : 0;
    }

    /// As .NET's "G15": 15 significant figures, no trailing zeros, a point (not the locale's comma).
    public static string format (double v) {
        if (v.is_nan () || v.is_infinity () != 0) return "Error";
        char[] buf = new char[64];
        var s = v.format (buf, "%.15g").replace ("e+", "E+").replace ("e-", "E-");
        return s == "-0" ? "0" : s;
    }

    private static string figures (double v, int digits) {
        char[] buf = new char[64];
        var s = v.format (buf, "%." + digits.to_string () + "g");
        return s == "-0" ? "0" : s;
    }

    /// Splits a number into a mantissa from 1 to 999.999… and an exponent that is a multiple of three.
    private static double thousands (double v, out int exponent) {
        exponent = 0;
        if (v == 0) return 0;
        exponent = (int) Math.floor (Math.log10 (v.abs ()) / 3.0) * 3;
        double m = v / Math.pow (10, exponent);
        // rounding to twelve figures can make 999.9999999999 into 1000
        if (double.parse (figures (m.abs (), 12)) >= 1000) { m /= 1000; exponent += 3; }
        return m;
    }

    /// Engineering notation: twelve figures, the exponent a multiple of three ("4.7E+03", "-12.5E-06").
    public static string format_eng (double v) {
        if (!v.is_finite ()) return "Error";
        int e;
        double m = thousands (v, out e);
        var s = figures (m, 12);
        return e == 0 ? s : "%sE%s%02d".printf (s, e > 0 ? "+" : "-", e.abs ());
    }

    private const string[] SI = { "p", "n", "µ", "m", "", "k", "M", "G", "T" };

    /// With an SI prefix, for ohms, farads and volts ("4.7 k", "220 n"), or engineering notation beyond tera and pico.
    public static string format_si (double v) {
        if (!v.is_finite ()) return "Error";
        int e;
        double m = thousands (v, out e);
        if (e < -12 || e > 12) return format_eng (v);
        var p = SI[e / 3 + 4];
        return p == "" ? figures (m, 12) : figures (m, 12) + " " + p;
    }

    /// The whole part of a number in another base (2, 8, 10 or 16), negatives as 64-bit two's complement, as a
    /// programmer's calculator shows them; null for what doesn't fit in 64 bits. Binary in fours.
    public static string? in_base (double v, uint base_n) {
        if (!v.is_finite () || v.abs () >= 9223372036854775808.0) return null;
        int64 whole = (int64) v;
        if (base_n == 10) return whole.to_string ();
        uint64 n = (uint64) whole;
        if (n == 0) return "0";
        var digits = "0123456789ABCDEF";
        var sb = new StringBuilder ();
        int count = 0;
        while (n > 0) {
            if (base_n == 2 && count > 0 && count % 4 == 0) sb.prepend_c (' ');
            sb.prepend_c (digits[(int) (n % base_n)]);
            n /= base_n;
            count++;
        }
        if (base_n == 2) while (count % 4 != 0) { sb.prepend_c ('0'); count++; }
        return sb.str;
    }

    /// An operator as the display writes it.
    public static string sign (string op) {
        switch (op) {
        case "-": return "−";
        case "*": return "×";
        case "/": return "÷";
        case "root": return "yroot";
        case "and": return "AND";
        case "or": return "OR";
        case "xor": return "XOR";
        case "lsh": return "Lsh";
        case "rsh": return "Rsh";
        default: return op;
        }
    }

    private int rank (string op) {
        if (!precedence) return 1;
        switch (op) {
        case "or": return 1;
        case "xor": return 2;
        case "and": return 3;
        case "lsh": case "rsh": return 4;
        case "+": case "-": return 5;
        case "*": case "/": case "mod": return 6;
        default: return 7;                     // ^ and root
        }
    }

    private bool right_first (string op) { return precedence && (op == "^" || op == "root"); }

    private string show (double v) { return eng ? format_eng (v) : format (v); }

    private double current () { return typing ? parse (display) : entry; }

    private string entry_token () {
        if (entry_text != null) return entry_text;
        if (typing) return display.dup ();
        return show (entry);
    }

    // the calculation's parts, spaced, but none after an opening bracket: "2 × (3 + 4"
    private static string written (string[] parts) {
        var sb = new StringBuilder ();
        foreach (var p in parts) {
            if (sb.len > 0 && !sb.str.has_suffix ("(")) sb.append_c (' ');
            sb.append (p);
        }
        return sb.str;
    }

    private void refresh_pending () {
        string[] parts = tokens;
        if (entry_text != null) parts += entry_text;
        if (!done) pending = written (parts);
    }

    private void fail () {
        values = {}; ops = {}; tokens = {}; opens = {};
        entry = 0; entry_text = null; typing = false; after_op = false; done = true;
        display = "Error";
    }

    private bool failed () { return display == "Error"; }

    // a calculation that Equals finished goes on from its result, unless a number comes next
    private void leave_result (bool keep) {
        if (!done) return;
        done = false;
        if (!keep) { entry = 0; entry_text = null; }
        pending = "";
    }

    public void digit (string d) {
        if (failed ()) clear_all ();
        leave_result (false);
        after_op = false;
        if (!typing) {
            display = d == "." ? "0." : d;
            typing = true;
            entry_text = null;
        } else {
            var cur = display;
            if (cur.length >= MAX_TYPED) return;
            if (d == ".") { if (!cur.contains (".") && !cur.contains ("E")) display = cur + d; }
            else if (cur == "0") display = d;
            else if (cur == "-0") display = "-" + d;
            else display = cur + d;
        }
        refresh_pending ();
    }

    /// Exp: what's typed next is a power of ten ("1.5E+3").
    public void exponent () {
        if (failed ()) return;
        leave_result (true);
        if (!typing) { display = format (entry); typing = true; entry_text = null; after_op = false; }
        if (display.contains ("E") || display.contains ("Error")) return;
        display = display + "E+";
    }

    public void apply_op (string o) {
        if (failed ()) return;
        leave_result (true);
        if (after_op && ops.length > 0 && ops[ops.length - 1] != "(") {
            ops[ops.length - 1] = o;
            tokens[tokens.length - 1] = sign (o);
            refresh_pending ();
            return;
        }
        values += current ();
        tokens += entry_token ();
        while (ops.length > 0) {
            var top = ops[ops.length - 1];
            if (top == "(") break;
            if (rank (top) > rank (o) || (rank (top) == rank (o) && !right_first (o))) {
                if (!reduce ()) return;
            } else break;
        }
        entry = values[values.length - 1];
        display = show (entry);
        ops += o;
        tokens += sign (o);
        entry_text = null;
        typing = false;
        after_op = true;
        refresh_pending ();
    }

    public void open_bracket () {
        if (failed ()) return;
        if (done) clear_all ();
        ops += "(";
        opens += tokens.length;
        tokens += "(";
        entry = 0;
        entry_text = null;
        typing = false;
        after_op = false;
        display = "0";
        refresh_pending ();
    }

    public void close_bracket () {
        if (failed () || opens.length == 0) return;
        values += current ();
        tokens += entry_token ();
        while (ops[ops.length - 1] != "(") if (!reduce ()) return;
        ops.resize (ops.length - 1);
        var v = values[values.length - 1];
        values.resize (values.length - 1);
        int from = opens[opens.length - 1];
        opens.resize (opens.length - 1);
        string[] inside = {};
        for (int i = from + 1; i < tokens.length; i++) inside += tokens[i];
        tokens.resize (from);
        entry = v;
        entry_text = "(" + written (inside) + ")";
        typing = false;
        after_op = false;
        display = show (v);
        refresh_pending ();
    }

    public void equals () {
        if (failed ()) { clear_all (); return; }
        if (done) return;
        bool plain = tokens.length == 0 && entry_text == null;
        while (opens.length > 0) {
            close_bracket ();
            if (failed ()) return;
        }
        values += current ();
        tokens += entry_token ();
        var expression = written (tokens);
        while (ops.length > 0) if (!reduce ()) { pending = expression + " ="; return; }
        var result = values[0];
        values = {}; tokens = {};
        entry = result;
        entry_text = null;
        typing = false;
        after_op = false;
        display = show (result);
        pending = expression + " =";
        done = true;
        if (!plain) calculated (expression, display);
    }

    // works out the last operator waiting
    private bool reduce () {
        var o = ops[ops.length - 1];
        ops.resize (ops.length - 1);
        double b = values[values.length - 1], a = values[values.length - 2];
        values.resize (values.length - 2);
        double r = binary (a, o, b);
        if (!r.is_finite ()) { fail (); return false; }
        values += r;
        return true;
    }

    private static bool whole64 (double v, out int64 n) {
        n = 0;
        if (!v.is_finite () || v.abs () >= 9223372036854775808.0) return false;
        n = (int64) v;
        return true;
    }

    public static double binary (double a, string o, double b) {
        int64 x, y;
        switch (o) {
        case "+": return a + b;
        case "-": return a - b;
        case "*": return a * b;
        case "/": return a / b;
        case "mod": return Math.fmod (a, b);
        case "^": return Math.pow (a, b);
        case "root":
            if (b == 0) return double.NAN;
            // the odd roots of negative numbers are real
            if (a < 0 && b == Math.floor (b) && Math.fmod (b.abs (), 2) == 1) return -Math.pow (-a, 1 / b);
            return Math.pow (a, 1 / b);
        default: break;
        }
        bool whole_a = whole64 (a, out x), whole_b = whole64 (b, out y);
        if (!whole_a || !whole_b) return double.NAN;
        switch (o) {
        case "and": return (double) (x & y);
        case "or": return (double) (x | y);
        case "xor": return (double) (x ^ y);
        case "lsh": return y < 0 || y > 63 ? double.NAN : (double) ((int64) ((uint64) x << (int) y));
        case "rsh": return y < 0 || y > 63 ? double.NAN : (double) (x >> (int) y);
        default: return double.NAN;
        }
    }

    private double to_radians (double v) {
        return angle == Angle.DEGREES ? v * Math.PI / 180 : angle == Angle.GRADIANS ? v * Math.PI / 200 : v;
    }

    private double from_radians (double v) {
        return angle == Angle.DEGREES ? v * 180 / Math.PI : angle == Angle.GRADIANS ? v * 200 / Math.PI : v;
    }

    // a right angle, or three, where tan has no value
    private bool right_angle (double v) {
        double quarter = angle == Angle.DEGREES ? 90 : angle == Angle.GRADIANS ? 100 : -1;
        return quarter > 0 && Math.fmod (v.abs (), 2 * quarter) == quarter;
    }

    private static double tidy (double v) { return v.abs () < 1e-15 ? 0 : v; }

    /// A function of one number: its value, and how the calculation writes it (with inner, the number as written).
    public double function (string f, double x, string inner, out string written) {
        written = "%s(%s)".printf (f, inner);
        if (f.has_prefix ("si:")) {
            // an SI prefix multiplies by its power of ten
            var p = f.substring (3);
            for (int i = 0; i < SI.length; i++) if (SI[i] == p && p != "") {
                written = inner + p;
                return x * Math.pow (10, (i - 4) * 3);
            }
            return double.NAN;
        }
        switch (f) {
        case "sqr": return x * x;
        case "cube": return x * x * x;
        case "sqrt": written = "√(%s)".printf (inner); return x < 0 ? double.NAN : Math.sqrt (x);
        case "cbrt": written = "∛(%s)".printf (inner); return Math.cbrt (x);
        case "recip": written = "1/(%s)".printf (inner); return 1 / x;
        case "abs": return x.abs ();
        case "negate": return -x;
        case "fact":
            if (x < 0 || x != Math.floor (x) || x > 170) return double.NAN;
            double r = 1;
            for (int i = 2; i <= (int) x; i++) r *= i;
            return r;
        case "ln": return x <= 0 ? double.NAN : Math.log (x);
        case "log": return x <= 0 ? double.NAN : Math.log10 (x);
        case "exp": written = "e^(%s)".printf (inner); return Math.exp (x);
        case "pow10": written = "10^(%s)".printf (inner); return Math.pow (10, x);
        case "pow2": written = "2^(%s)".printf (inner); return Math.pow (2, x);
        case "sin": return tidy (Math.sin (to_radians (x)));
        case "cos": return tidy (Math.cos (to_radians (x)));
        case "tan": return right_angle (x) ? double.NAN : tidy (Math.tan (to_radians (x)));
        case "asin": written = "sin⁻¹(%s)".printf (inner); return x.abs () > 1 ? double.NAN : from_radians (Math.asin (x));
        case "acos": written = "cos⁻¹(%s)".printf (inner); return x.abs () > 1 ? double.NAN : from_radians (Math.acos (x));
        case "atan": written = "tan⁻¹(%s)".printf (inner); return from_radians (Math.atan (x));
        case "sinh": return Math.sinh (x);
        case "cosh": return Math.cosh (x);
        case "tanh": return Math.tanh (x);
        case "asinh": written = "sinh⁻¹(%s)".printf (inner); return Math.asinh (x);
        case "acosh": written = "cosh⁻¹(%s)".printf (inner); return x < 1 ? double.NAN : Math.acosh (x);
        case "atanh": written = "tanh⁻¹(%s)".printf (inner); return x.abs () >= 1 ? double.NAN : Math.atanh (x);
        case "not":
            int64 n;
            written = "NOT(%s)".printf (inner);
            return whole64 (x, out n) ? (double) (~n) : double.NAN;
        default: return double.NAN;
        }
    }

    /// Applies a function to the number shown: "sqr", "sqrt", "sin", "fact", "si:k", … (see function ()).
    public void unary (string f) {
        if (failed ()) return;
        leave_result (true);
        double x = current ();
        string written;
        double y = function (f, x, entry_token (), out written);
        if (!y.is_finite ()) { fail (); return; }
        entry = y;
        entry_text = written;
        typing = false;
        after_op = false;
        display = show (y);
        refresh_pending ();
    }

    /// ±: while typing, the number's (or its exponent's) sign; otherwise negate().
    public void negate () {
        if (failed ()) return;
        if (!typing) { unary ("negate"); return; }
        var t = display;
        if (t.contains ("E+")) display = t.replace ("E+", "E-");
        else if (t.contains ("E-")) display = t.replace ("E-", "E+");
        else if (t.has_prefix ("-")) display = t.substring (1);
        else if (t != "0") display = "-" + t;
        refresh_pending ();
    }

    /// %: a percentage of the number before when adding or subtracting (200 + 10 % is 200 + 20), a hundredth otherwise.
    public void percent () {
        if (failed ()) return;
        leave_result (true);
        double x = current ();
        double y = x / 100;
        if (ops.length > 0 && values.length > 0 && (ops[ops.length - 1] == "+" || ops[ops.length - 1] == "-"))
            y = values[values.length - 1] * x / 100;
        entry = y;
        entry_text = null;
        typing = false;
        after_op = false;
        display = show (y);
        refresh_pending ();
    }

    /// π or e.
    public void constant (string name) {
        if (failed ()) clear_all ();
        if (done) clear_all ();
        entry = name == "pi" ? Math.PI : Math.E;
        entry_text = name == "pi" ? "π" : "e";
        typing = false;
        after_op = false;
        display = show (entry);
        refresh_pending ();
    }

    /// Puts a number on the display, as from the history.
    public void recall (double v) {
        if (failed () || done) clear_all ();
        entry = v;
        entry_text = null;
        typing = false;
        after_op = false;
        display = show (v);
        refresh_pending ();
    }

    /// CE: this number only (after Equals, everything).
    public void clear_entry () {
        if (done || failed ()) { clear_all (); return; }
        display = "0"; entry = 0; entry_text = null; typing = false;
        refresh_pending ();
    }

    /// C: everything.
    public void clear_all () {
        values = {}; ops = {}; tokens = {}; opens = {};
        entry = 0; entry_text = null; typing = false; after_op = false; done = false;
        display = "0";
        pending = "";
    }

    public void backspace () {
        if (!typing) return;
        var t = display;
        if (t.has_suffix ("E+") || t.has_suffix ("E-")) t = t.substring (0, t.length - 2);
        else t = t.length <= 1 ? "0" : t.substring (0, t.length - 1);
        if (t == "-" || t == "" || t == "-0") t = "0";
        display = t;
    }
}

// ───────── History and the mode it was left in ─────────

/// A calculation in the history: as written, and its result.
public class CalcEntry : Object {
    public string expression { get; construct; }
    public string result { get; construct; }

    public CalcEntry (string expression, string result) { Object (expression: expression, result: result); }
}

/// The history (newest first), the mode and the angle unit, kept in ~/.config/redstaros/calculator.json on this
/// computer only. A missing or damaged file starts empty; a write that fails leaves the history as it was in memory.
public class CalcStore : Object {
    public const int LIMIT = 100;
    public string path { get; construct; }
    public CalcMode mode { get; set; default = CalcMode.STANDARD; }
    public Angle angle { get; set; default = Angle.DEGREES; }
    /// Off for the sample window, which mustn't touch the person's own history.
    public bool saving { get; set; default = true; }
    public GenericArray<CalcEntry> entries = new GenericArray<CalcEntry> ();
    public signal void changed ();

    public CalcStore (string path) { Object (path: path); }

    public static string default_path () { return Path.build_filename (config_dir (), "calculator.json"); }

    public void load () {
        entries = new GenericArray<CalcEntry> ();
        var parser = new Json.Parser ();
        try { parser.load_from_file (path); } catch (Error e) { return; }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
        var o = root.get_object ();
        mode = CalcMode.from_id (o.has_member ("mode") ? o.get_string_member_with_default ("mode", "") : null);
        angle = Angle.from_id (o.has_member ("angle") ? o.get_string_member_with_default ("angle", "") : null);
        if (!o.has_member ("history") || o.get_member ("history").get_node_type () != Json.NodeType.ARRAY) return;
        foreach (var n in o.get_array_member ("history").get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT || entries.length >= LIMIT) continue;
            var e = n.get_object ();
            var x = e.get_string_member_with_default ("expression", "");
            var r = e.get_string_member_with_default ("result", "");
            if (x != "" && r != "") entries.add (new CalcEntry (x, r));
        }
    }

    public void save () throws Error {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("mode"); b.add_string_value (mode.id ());
        b.set_member_name ("angle"); b.add_string_value (angle.id ());
        b.set_member_name ("history");
        b.begin_array ();
        foreach (var e in entries) {
            b.begin_object ();
            b.set_member_name ("expression"); b.add_string_value (e.expression);
            b.set_member_name ("result"); b.add_string_value (e.result);
            b.end_object ();
        }
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.root = b.get_root ();
        FileUtils.set_contents (path, g.to_data (null));
    }

    // saves, saying so on failure: the history stays in memory either way
    public bool try_save () {
        if (!saving) return true;
        try { save (); return true; } catch (Error e) { warning ("Calculator history not saved: %s", e.message); return false; }
    }

    public void add (string expression, string result) {
        entries.insert (0, new CalcEntry (expression, result));
        while (entries.length > LIMIT) entries.remove_index (entries.length - 1);
        changed ();
        try_save ();
    }

    public void clear () {
        entries = new GenericArray<CalcEntry> ();
        changed ();
        try_save ();
    }
}

// ───────── Financial: the time value of money ─────────

/// One of a loan's or a saving's five figures.
public enum TvmField { N, RATE, PV, PMT, FV }

/// The time value of money, as a financial calculator works it: number of payments, yearly interest rate (%),
/// present value, payment and future value. Money paid out is negative and money received positive, so a loan's
/// present value is positive and its payments negative. Any four give the fifth.
public class Tvm : Object {
    public double n { get; set; default = 0; }
    public double rate { get; set; default = 0; }
    public double pv { get; set; default = 0; }
    public double pmt { get; set; default = 0; }
    public double fv { get; set; default = 0; }
    public int per_year { get; set; default = 12; }
    /// Payments at the start of each period (an annuity due), rather than the end.
    public bool at_start { get; set; }

    private double periodic (double yearly) { return yearly / 100 / per_year; }

    // what's left unbalanced at rate i per period: nought when the five figures agree
    private double balance (double i) {
        if (i.abs () < 1e-12) return pv + pmt * n + fv;
        double q = Math.pow (1 + i, n);
        return pv * q + pmt * (1 + i * (at_start ? 1 : 0)) * (q - 1) / i + fv;
    }

    /// Works out one figure from the other four, sets it and returns it; NaN when there's no answer.
    public double solve (TvmField f) {
        if (per_year < 1) return double.NAN;
        double i = periodic (rate), t = at_start ? 1 : 0, r = double.NAN;
        double q = Math.pow (1 + i, n);
        bool flat = i.abs () < 1e-12;
        switch (f) {
        case TvmField.FV:
            r = flat ? -(pv + pmt * n) : -(pv * q + pmt * (1 + i * t) * (q - 1) / i);
            break;
        case TvmField.PV:
            r = flat ? -(fv + pmt * n) : -(fv + pmt * (1 + i * t) * (q - 1) / i) / q;
            break;
        case TvmField.PMT:
            if (n == 0) break;
            r = flat ? -(pv + fv) / n : -(pv * q + fv) * i / ((1 + i * t) * (q - 1));
            break;
        case TvmField.N:
            if (flat) { r = pmt == 0 ? double.NAN : -(pv + fv) / pmt; break; }
            double a = pmt * (1 + i * t) / i;
            double ratio = (a - fv) / (pv + a);
            r = ratio > 0 && i > -1 ? Math.log (ratio) / Math.log (1 + i) : double.NAN;
            break;
        case TvmField.RATE:
            r = solve_rate ();
            break;
        }
        if (!r.is_finite () || (f == TvmField.N && r < 0)) return double.NAN;
        switch (f) {
        case TvmField.N: n = r; break;
        case TvmField.RATE: rate = r; break;
        case TvmField.PV: pv = r; break;
        case TvmField.PMT: pmt = r; break;
        case TvmField.FV: fv = r; break;
        }
        return r;
    }

    // the rate: the first change of sign among likely rates, then halved down to it
    private double solve_rate () {
        if (n <= 0) return double.NAN;
        double[] tries = { 1e-9, 1e-4, 0.001, 0.0025, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5, 10 };
        double[] below = { -1e-9, -1e-4, -0.001, -0.01, -0.05, -0.1, -0.25, -0.5, -0.9, -0.99 };
        double lo = 0, hi = 0;
        bool found = bracket (tries, out lo, out hi) || bracket (below, out lo, out hi);
        if (!found) return balance (0) == 0 ? 0 : double.NAN;
        double flo = balance (lo);
        for (int k = 0; k < 200; k++) {
            double mid = (lo + hi) / 2, fm = balance (mid);
            if ((fm < 0) == (flo < 0)) { lo = mid; flo = fm; } else hi = mid;
        }
        return (lo + hi) / 2 * per_year * 100;
    }

    // the first pair of neighbouring rates between which the balance changes sign
    private bool bracket (double[] rates, out double lo, out double hi) {
        lo = 0; hi = 0;
        for (int k = 0; k + 1 < rates.length; k++) {
            double a = balance (rates[k]), b = balance (rates[k + 1]);
            if (a.is_finite () && b.is_finite () && (a <= 0) != (b <= 0)) { lo = rates[k]; hi = rates[k + 1]; return true; }
        }
        return false;
    }

    /// All the payments together.
    public double total_payments () { return pmt * n; }

    /// The interest in it: what's paid and received over what was borrowed or saved.
    public double total_interest () { return -(pv + pmt * n + fv); }

    /// A figure as Financial shows it: money to the cent, payments and rates to six decimals.
    public static string figure (TvmField f, double v) {
        if (!v.is_finite ()) return "";
        double places = f == TvmField.N || f == TvmField.RATE ? 1e6 : 100;
        return Calc.format (Math.round (v * places) / places);
    }

    public static string short_name (TvmField f) {
        switch (f) {
        case TvmField.N: return "N";
        case TvmField.RATE: return "I/Y";
        case TvmField.PV: return "PV";
        case TvmField.PMT: return "PMT";
        default: return "FV";
        }
    }
}
}
