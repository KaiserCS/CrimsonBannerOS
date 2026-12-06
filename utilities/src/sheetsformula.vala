// SPDX-License-Identifier: GPL-3.0-or-later
// Formula engine, first increment: typed values, recursive descent, references and ranges.
namespace Utility {
public errordomain SheetFormulaError { INVALID }
public enum SheetValueKind { BLANK, NUMBER, TEXT, BOOLEAN, RANGE, ERROR }
public class SheetValue : Object {
    public SheetValueKind kind;
    public double number;
    public string text = "";
    public int r1;
    public int c1;
    public int r2;
    public int c2;
    public SheetValue.blank () { kind = SheetValueKind.BLANK; }
    public SheetValue.numeric (double n) { kind = SheetValueKind.NUMBER; number = n; }
    public SheetValue.string_value (string s) { kind = SheetValueKind.TEXT; text = s; }
    public SheetValue.logical (bool b) { kind = SheetValueKind.BOOLEAN; number = b ? 1 : 0; }
    public SheetValue.failure (string s) { kind = SheetValueKind.ERROR; text = s; }
    public SheetValue.range (int a, int b, int c, int d) {
        kind = SheetValueKind.RANGE; r1 = int.min (a,c); r2 = int.max (a,c); c1 = int.min (b,d); c2 = int.max (b,d);
    }
    public string display () {
        switch (kind) {
        case SheetValueKind.NUMBER: return number == 0 ? "0" : number.to_string ();
        case SheetValueKind.BOOLEAN: return number != 0 ? "TRUE" : "FALSE";
        case SheetValueKind.TEXT: case SheetValueKind.ERROR: return text;
        default: return "";
        }
    }
}
public class SheetsFormula : Object {
    private weak SheetDocument doc;
    private uint64 cached_revision;
    private HashTable<int, SheetValue> cache = new HashTable<int, SheetValue> (direct_hash, direct_equal);
    private GenericSet<int> visiting = new GenericSet<int> (direct_hash, direct_equal);
    public SheetsFormula (SheetDocument d) { doc = d; }
    public void invalidate () { cache.remove_all (); }
    public int used_rows () { return doc.used_rows; }
    public int used_cols () { return doc.used_cols; }
    public SheetValue evaluate (int r, int c) {
        if (cached_revision != doc.revision) { invalidate (); cached_revision = doc.revision; }
        if (!SheetDocument.valid (r,c)) return new SheetValue.failure ("#REF!");
        int k = (r << 10) | c; var cached = cache.lookup (k); if (cached != null) return cached;
        if (visiting.contains (k)) return new SheetValue.failure ("#CIRC!");
        if (visiting.length > 128) return new SheetValue.failure ("#DEPTH!");
        string raw = doc.raw (r,c); SheetValue v;
        if (raw == "") v = new SheetValue.blank ();
        else if (raw.has_prefix ("'")) v = new SheetValue.string_value (raw.substring (1));
        else if (raw.has_prefix ("=") && raw.length > 1) {
            visiting.add (k);
            try { v = new SheetParser (this, raw.substring (1), r, c).parse (); }
            catch (SheetFormulaError e) { v = new SheetValue.failure (e.message); }
            visiting.remove (k);
        } else {
            double n;
            if (double.try_parse (raw, out n) && !n.is_nan () && n.is_infinity () == 0) v = new SheetValue.numeric (n);
            else v = new SheetValue.string_value (raw);
        }
        if (v.kind != SheetValueKind.BLANK) cache.insert (k,v); return v;
    }
}
private class SheetParser : Object {
    private weak SheetsFormula engine;
    private string input;
    private int p;
    private int nesting;
    private int current_row;
    private int current_col;
    private int depth;
    public SheetParser (SheetsFormula e, string s, int r, int c, int depth = 0) { engine = e; input = s; current_row = r; current_col = c; this.depth = depth; }
    // Split only at top-level separators; quoted strings and nested calls stay intact.
    private GenericArray<string> arguments () throws SheetFormulaError {
        var args = new GenericArray<string> (); if (eat (")")) return args;
        int start = p, level = 0; bool quoted = false;
        while (p < input.length) {
            char ch = input[p++];
            if (ch == '"') { if (quoted && p < input.length && input[p] == '"') p++; else quoted = !quoted; continue; }
            if (quoted) continue;
            if (ch == '(') { level++; if (level > 128) throw new SheetFormulaError.INVALID ("#DEPTH!"); }
            else if (ch == ')' && level > 0) level--;
            else if (level == 0 && (ch == ',' || ch == ';' || ch == ')')) {
                args.add (input.substring (start,p-start-1)); start = p;
                if (ch == ')') return args;
            }
        }
        throw new SheetFormulaError.INVALID ("#ERROR!");
    }
    private SheetValue argument (string s) {
        if (depth >= 128) return new SheetValue.failure ("#DEPTH!");
        if (s.strip () == "") return new SheetValue.blank ();
        try {
            var child = new SheetParser (engine,s,current_row,current_col,depth+1);
            var v = child.comparison (); child.ws ();
            if (child.p != s.length) return new SheetValue.failure ("#ERROR!");
            return v;
        } catch (SheetFormulaError e) { return new SheetValue.failure (e.message); }
    }
    private SheetValue safe_scalar (SheetValue v) {
        try { return scalar (v); } catch (SheetFormulaError e) { return new SheetValue.failure (e.message); }
    }
    private bool truth (SheetValue v) throws SheetFormulaError {
        v = scalar (v);
        if (v.kind == SheetValueKind.BLANK) return false;
        if (v.kind == SheetValueKind.NUMBER || v.kind == SheetValueKind.BOOLEAN) return v.number != 0;
        if (v.text.up () == "TRUE") return true;
        if (v.text.up () == "FALSE") return false;
        throw new SheetFormulaError.INVALID ("#VALUE!");
    }
    private SheetValue invoke (owned string name, GenericArray<string> a) throws SheetFormulaError {
        name = name.replace ("_XLFN.","").replace ("_XLWS.","");
        if (name == "IF") {
            if (a.length < 2 || a.length > 3) throw new SheetFormulaError.INVALID ("#N/A");
            return truth (argument (a[0])) ? scalar (argument (a[1])) : a.length == 3 ? scalar (argument (a[2])) : new SheetValue.logical (false);
        }
        if (name == "IFERROR" || name == "IFNA") {
            if (a.length != 2) throw new SheetFormulaError.INVALID ("#N/A");
            var v = safe_scalar (argument (a[0]));
            if (v.kind == SheetValueKind.ERROR && (name == "IFERROR" || v.text == "#N/A")) return scalar (argument (a[1]));
            return check (v);
        }
        if (name == "CHOOSE") {
            if (a.length < 2) throw new SheetFormulaError.INVALID ("#N/A");
            int i = (int)num (argument (a[0]));
            if (i < 1 || i >= a.length) throw new SheetFormulaError.INVALID ("#VALUE!");
            return scalar (argument (a[i]));
        }
        if (name == "ISERROR" || name == "ISNUMBER" || name == "ISTEXT" || name == "ISBLANK") {
            if (a.length != 1) throw new SheetFormulaError.INVALID ("#N/A");
            var v = safe_scalar (argument (a[0]));
            return new SheetValue.logical (name == "ISERROR" ? v.kind == SheetValueKind.ERROR : name == "ISNUMBER" ? v.kind == SheetValueKind.NUMBER : name == "ISTEXT" ? v.kind == SheetValueKind.TEXT : v.kind == SheetValueKind.BLANK);
        }
        var values = new GenericArray<SheetValue> (); foreach (string s in a) values.add (argument (s));
        return call (name,values);
    }
    private void ws () { while (p < input.length && input[p].isspace ()) p++; }
    private bool eat (string s) { ws (); if (!input.substring (p).has_prefix (s)) return false; p += s.length; return true; }
    private SheetValue check (SheetValue v) throws SheetFormulaError {
        if (v.kind == SheetValueKind.ERROR) throw new SheetFormulaError.INVALID (v.text);
        return v;
    }
    private SheetValue scalar (SheetValue v) throws SheetFormulaError {
        check (v); if (v.kind != SheetValueKind.RANGE) return v;
        if (v.r1 != v.r2 || v.c1 != v.c2) throw new SheetFormulaError.INVALID ("#VALUE!");
        return check (engine.evaluate (v.r1,v.c1));
    }
    private double num (SheetValue v) throws SheetFormulaError {
        v = scalar (v); if (v.kind == SheetValueKind.BLANK) return 0;
        if (v.kind == SheetValueKind.NUMBER || v.kind == SheetValueKind.BOOLEAN) return v.number;
        double n; if (double.try_parse (v.text,out n)) return n;
        throw new SheetFormulaError.INVALID ("#VALUE!");
    }
    private SheetValue number (double n) throws SheetFormulaError {
        if (n.is_nan () || n.is_infinity () != 0) throw new SheetFormulaError.INVALID ("#NUM!");
        return new SheetValue.numeric (n);
    }
    public SheetValue parse () throws SheetFormulaError {
        var v = scalar (comparison ()); ws (); if (p != input.length) throw new SheetFormulaError.INVALID ("#ERROR!"); return v;
    }
    private SheetValue comparison () throws SheetFormulaError {
        var v = concat ();
        while (true) {
            string op = ""; foreach (string s in new string[] {"<>","<=",">=","=","<",">"}) if (eat (s)) { op = s; break; }
            if (op == "") return v;
            var a = scalar (v); var b = scalar (concat ());
            int cmp;
            if ((a.kind == SheetValueKind.NUMBER || a.kind == SheetValueKind.BLANK) && (b.kind == SheetValueKind.NUMBER || b.kind == SheetValueKind.BLANK))
                cmp = a.number < b.number ? -1 : a.number > b.number ? 1 : 0;
            else cmp = strcmp (a.display ().down (),b.display ().down ());
            v = new SheetValue.logical (op == "=" ? cmp == 0 : op == "<>" ? cmp != 0 : op == "<" ? cmp < 0 : op == ">" ? cmp > 0 : op == "<=" ? cmp <= 0 : cmp >= 0);
        }
    }
    private SheetValue concat () throws SheetFormulaError {
        var v = add (); while (eat ("&")) v = new SheetValue.string_value (scalar (v).display () + scalar (add ()).display ()); return v;
    }
    private SheetValue add () throws SheetFormulaError {
        var v = term (); while (true) {
            if (eat ("+")) v = number (num (v) + num (term ()));
            else if (eat ("-")) v = number (num (v) - num (term ()));
            else return v;
        }
    }
    private SheetValue term () throws SheetFormulaError {
        var v = power (); while (true) {
            if (eat ("*")) v = number (num (v) * num (power ()));
            else if (eat ("/")) { double d = num (power ()); if (d == 0) throw new SheetFormulaError.INVALID ("#DIV/0!"); v = number (num (v) / d); }
            else return v;
        }
    }
    private SheetValue power () throws SheetFormulaError {
        var v = unary (); while (eat ("^")) v = number (Math.pow (num (v),num (unary ()))); return v;
    }
    private SheetValue unary () throws SheetFormulaError {
        int sign = 1; while (true) { if (eat ("-")) sign = -sign; else if (!eat ("+")) break; }
        var v = primary (); while (eat ("%")) v = number (num (v) / 100); return sign < 0 ? number (-num (v)) : v;
    }
    private string identifier () {
        ws (); int start = p; while (p < input.length && (input[p].isalnum () || input[p] == '$' || input[p] == '_' || input[p] == '.')) p++;
        return input.substring (start,p-start);
    }
    private SheetValue primary () throws SheetFormulaError {
        ws (); if (p >= input.length) throw new SheetFormulaError.INVALID ("#ERROR!");
        if (++nesting > 128) throw new SheetFormulaError.INVALID ("#DEPTH!");
        SheetValue v;
        if (eat ("(")) { v = comparison (); if (!eat (")")) throw new SheetFormulaError.INVALID ("#ERROR!"); }
        else if (input[p] == '"') {
            p++; var b = new StringBuilder (); bool closed = false;
            while (p < input.length) { char ch = input[p++]; if (ch == '"') { if (p < input.length && input[p] == '"') p++; else { closed = true; break; } } b.append_c (ch); }
            if (!closed) throw new SheetFormulaError.INVALID ("#ERROR!"); v = new SheetValue.string_value (b.str);
        } else if (input[p].isdigit () || input[p] == '.') {
            int start = p; while (p < input.length && (input[p].isdigit () || input[p] == '.')) p++;
            if (p < input.length && (input[p] == 'e' || input[p] == 'E')) { p++; if (p < input.length && (input[p] == '+' || input[p] == '-')) p++; while (p < input.length && input[p].isdigit ()) p++; }
            double n; if (!double.try_parse (input.substring (start,p-start),out n)) throw new SheetFormulaError.INVALID ("#ERROR!"); v = number (n);
        } else if (input[p] == '#') {
            foreach (string error in new string[] {"#DIV/0!","#VALUE!","#REF!","#NAME?","#NUM!","#N/A","#NULL!"}) if (eat (error)) { nesting--; return new SheetValue.failure (error); }
            throw new SheetFormulaError.INVALID ("#ERROR!");
        } else {
            string id = identifier ().up (); if (id == "") throw new SheetFormulaError.INVALID ("#ERROR!");
            if (eat ("(")) {
                v = invoke (id,arguments ());
            } else if (id == "TRUE" || id == "FALSE") v = new SheetValue.logical (id == "TRUE");
            else {
                int r,c; if (!SheetDocument.parse_address (id,out r,out c)) throw new SheetFormulaError.INVALID ("#NAME?");
                if (eat (":")) { int rr,cc; if (!SheetDocument.parse_address (identifier (),out rr,out cc)) throw new SheetFormulaError.INVALID ("#REF!"); v = new SheetValue.range (r,c,rr,cc); }
                else v = new SheetValue.range (r,c,r,c);
            }
        }
        nesting--; return v;
    }
    private void need (GenericArray<SheetValue> a, int min, int max) throws SheetFormulaError { if (a.length < min || a.length > max) throw new SheetFormulaError.INVALID ("#VALUE!"); }
    private SheetValue call (string name, GenericArray<SheetValue> a) throws SheetFormulaError {
        switch (name) {
        case "SUM": case "AVERAGE": case "AVG": case "MIN": case "MAX": case "COUNT": case "COUNTA": case "PRODUCT":
            double sum = 0; double product = 1; double low = double.MAX; double high = -double.MAX; int count = 0; int nonblank = 0;
            foreach (var arg in a) {
                if (arg.kind == SheetValueKind.RANGE) {
                    int last_r = int.min (arg.r2,engine.used_rows ()-1); int last_c = int.min (arg.c2,engine.used_cols ()-1);
                    if ((int64)(last_r-arg.r1+1)*(last_c-arg.c1+1) > 1000000) throw new SheetFormulaError.INVALID ("#NUM!");
                    for (int r = arg.r1; r <= last_r; r++) for (int c = arg.c1; c <= last_c; c++) {
                        var v = check (engine.evaluate (r,c)); if (v.kind != SheetValueKind.BLANK) nonblank++;
                        if (v.kind != SheetValueKind.NUMBER) continue; double n = v.number; sum += n; product *= n; low = double.min (low,n); high = double.max (high,n); count++;
                    }
                } else { var v = check (arg); if (v.kind != SheetValueKind.BLANK) nonblank++; if (v.kind != SheetValueKind.NUMBER && v.kind != SheetValueKind.BOOLEAN) continue; double n = v.number; sum += n; product *= n; low = double.min (low,n); high = double.max (high,n); count++; }
            }
            if (name == "COUNT") return number (count);
            if (name == "COUNTA") return number (nonblank);
            if (name == "PRODUCT") return number (product);
            if (name == "AVERAGE" || name == "AVG") { if (count == 0) throw new SheetFormulaError.INVALID ("#DIV/0!"); return number (sum/count); }
            return number (name == "MIN" ? (count == 0 ? 0 : low) : name == "MAX" ? (count == 0 ? 0 : high) : sum);
        case "ABS": need (a,1,1); return number (Math.fabs (num (a[0])));
        case "SQRT": need (a,1,1); return number (Math.sqrt (num (a[0])));
        case "POWER": need (a,2,2); return number (Math.pow (num (a[0]),num (a[1])));
        case "INT": need (a,1,1); return number (Math.floor (num (a[0])));
        case "ROUND": need (a,2,2); double f = Math.pow (10,num (a[1])); return number (Math.round (num (a[0])*f)/f);
        case "MOD": need (a,2,2); double d = num (a[1]); if (d == 0) throw new SheetFormulaError.INVALID ("#DIV/0!"); double n = num (a[0]); return number (n - d*Math.floor (n/d));
        case "PI": need (a,0,0); return number (Math.PI);
        case "LEN": need (a,1,1); return number (scalar (a[0]).display ().char_count ());
        case "UPPER": need (a,1,1); return new SheetValue.string_value (scalar (a[0]).display ().up ());
        case "LOWER": need (a,1,1); return new SheetValue.string_value (scalar (a[0]).display ().down ());
        case "TRIM": need (a,1,1); return new SheetValue.string_value (scalar (a[0]).display ().strip ());
        case "VALUE": need (a,1,1); return number (num (a[0]));
        case "NOT": need (a,1,1); return new SheetValue.logical (num (a[0]) == 0);
        default: throw new SheetFormulaError.INVALID ("#NAME?");
        }
    }
}
}
