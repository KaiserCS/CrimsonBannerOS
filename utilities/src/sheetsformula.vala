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
            int cmp = compare_values(a,b);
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
    private SheetValue range_arg (SheetValue v) throws SheetFormulaError {
        check(v); if(v.kind!=SheetValueKind.RANGE)throw new SheetFormulaError.INVALID("#VALUE!");return v;
    }
    private void guard_range(SheetValue v) throws SheetFormulaError {
        if((int64)(v.r2-v.r1+1)*(v.c2-v.c1+1)>1000000)throw new SheetFormulaError.INVALID("#NUM!");
    }
    private SheetValue at_offset(SheetValue v,int r,int c) throws SheetFormulaError {
        return check(engine.evaluate(v.r1+r,v.c1+c));
    }
    private GenericArray<SheetValue> values(SheetValue v,bool full=false) throws SheetFormulaError {
        var result=new GenericArray<SheetValue>();
        if(v.kind!=SheetValueKind.RANGE){result.add(check(v));return result;}
        int last_r=full?v.r2:int.min(v.r2,engine.used_rows()-1),last_c=full?v.c2:int.min(v.c2,engine.used_cols()-1);
        if(last_r<v.r1||last_c<v.c1)return result;
        if((int64)(last_r-v.r1+1)*(last_c-v.c1+1)>1000000)throw new SheetFormulaError.INVALID("#NUM!");
        for(int r=v.r1;r<=last_r;r++)for(int c=v.c1;c<=last_c;c++)result.add(check(engine.evaluate(r,c)));
        return result;
    }
    private int compare_values(SheetValue a,SheetValue b) throws SheetFormulaError {
        a=scalar(a);b=scalar(b);
        if(a.kind==SheetValueKind.BLANK)a=b.kind==SheetValueKind.TEXT?new SheetValue.string_value(""):b.kind==SheetValueKind.BOOLEAN?new SheetValue.logical(false):new SheetValue.numeric(0);
        if(b.kind==SheetValueKind.BLANK)b=a.kind==SheetValueKind.TEXT?new SheetValue.string_value(""):a.kind==SheetValueKind.BOOLEAN?new SheetValue.logical(false):new SheetValue.numeric(0);
        if(a.kind!=b.kind){int ar=a.kind==SheetValueKind.NUMBER?0:a.kind==SheetValueKind.TEXT?1:2;int br=b.kind==SheetValueKind.NUMBER?0:b.kind==SheetValueKind.TEXT?1:2;return ar-br;}
        if(a.kind==SheetValueKind.TEXT)return strcmp(a.text.casefold(),b.text.casefold());
        return a.number<b.number?-1:a.number>b.number?1:0;
    }
    private bool relation(int cmp,string op){return op=="="?cmp==0:op=="<>"?cmp!=0:op=="<"?cmp<0:op==">"?cmp>0:op=="<="?cmp<=0:cmp>=0;}
    private bool criteria(SheetValue v,SheetValue crit) throws SheetFormulaError {
        v=scalar(v);crit=scalar(crit);
        if(crit.kind==SheetValueKind.NUMBER||crit.kind==SheetValueKind.BOOLEAN)return v.kind==SheetValueKind.NUMBER&&v.number==crit.number;
        string s=crit.display(),op="=";
        foreach(string o in new string[]{"<>","<=",">=","<",">","="})if(s.has_prefix(o)){op=o;s=s.substring(o.length);break;}
        double n=0;if(double.try_parse(s,out n))return v.kind==SheetValueKind.NUMBER?relation(v.number<n?-1:v.number>n?1:0,op):op=="<>";
        string str=v.display();
        if(op=="="||op=="<>"){
            bool matched;
            if(s.contains("*")||s.contains("?")){
                try{var rx=new Regex("^"+Regex.escape_string(s).replace("\\*",".*").replace("\\?",".")+"$",RegexCompileFlags.CASELESS|RegexCompileFlags.DOTALL);matched=rx.match(str);}
                catch(RegexError e){throw new SheetFormulaError.INVALID("#VALUE!");}
            }else matched=str.casefold()==s.casefold();
            return op=="="?matched:!matched;
        }
        return relation(strcmp(str.casefold(),s.casefold()),op);
    }
    private SheetValue conditional(string name,GenericArray<SheetValue> a) throws SheetFormulaError {
        if(name=="COUNTIFS"||name=="SUMIFS"){
            bool sum=name=="SUMIFS";int first=sum?1:0;
            if(a.length<first+2||(a.length-first)%2!=0)throw new SheetFormulaError.INVALID("#N/A");
            var base_range=range_arg(a[first]);guard_range(base_range);var total_range=sum?range_arg(a[0]):base_range;
            for(int i=first;i<a.length;i+=2){var rg=range_arg(a[i]);if(rg.r2-rg.r1!=base_range.r2-base_range.r1||rg.c2-rg.c1!=base_range.c2-base_range.c1)throw new SheetFormulaError.INVALID("#VALUE!");}
            if(sum&&(total_range.r2-total_range.r1!=base_range.r2-base_range.r1||total_range.c2-total_range.c1!=base_range.c2-base_range.c1))throw new SheetFormulaError.INVALID("#VALUE!");
            double total=0;
            for(int r=0;r<=base_range.r2-base_range.r1;r++)for(int c=0;c<=base_range.c2-base_range.c1;c++){
                bool ok=true;for(int i=first;i<a.length;i+=2)if(!criteria(at_offset(a[i],r,c),a[i+1])){ok=false;break;}
                if(ok){if(sum){var v=at_offset(total_range,r,c);if(v.kind==SheetValueKind.NUMBER)total+=v.number;}else total++;}
            }return number(total);
        }
        need(a,2,name=="COUNTIF"?2:3);var rr=range_arg(a[0]);guard_range(rr);var sr=a.length==3?range_arg(a[2]):rr;
        double total=0;int count=0;
        for(int r=0;r<=rr.r2-rr.r1;r++)for(int c=0;c<=rr.c2-rr.c1;c++){
            if(!criteria(at_offset(rr,r,c),a[1]))continue;
            if(name=="COUNTIF"){count++;continue;}
            var v=at_offset(sr,r,c);if(v.kind==SheetValueKind.NUMBER){total+=v.number;count++;}
        }
        if(name=="AVERAGEIF"){if(count==0)throw new SheetFormulaError.INVALID("#DIV/0!");return number(total/count);}
        return number(name=="COUNTIF"?count:total);
    }
    private SheetValue lookup(string name,GenericArray<SheetValue> a) throws SheetFormulaError {
        if(name=="INDEX"){
            need(a,2,3);var rr=range_arg(a[0]);int r=(int)num(a[1]),c=a.length==3?(int)num(a[2]):1;
            if(rr.r1==rr.r2&&a.length==2){c=r;r=1;}
            if(r<1||c<1||r>rr.r2-rr.r1+1||c>rr.c2-rr.c1+1)throw new SheetFormulaError.INVALID("#REF!");
            return at_offset(rr,r-1,c-1);
        }
        if(name=="MATCH"){
            need(a,2,3);var rr=range_arg(a[1]);if(rr.r1!=rr.r2&&rr.c1!=rr.c2)throw new SheetFormulaError.INVALID("#VALUE!");
            int mode=a.length==3?(int)num(a[2]):1;bool col=rr.c1==rr.c2;int n=col?rr.r2-rr.r1+1:rr.c2-rr.c1+1,found=-1;
            for(int i=0;i<n;i++){var v=at_offset(rr,col?i:0,col?0:i);int cmp=compare_values(v,a[0]);if(mode==0){if(cmp==0){found=i;break;}}else if(mode>0){if(cmp>0)break;if(v.kind!=SheetValueKind.BLANK)found=i;}else{if(cmp<0)break;found=i;}}
            if(found<0)throw new SheetFormulaError.INVALID("#N/A");return number(found+1);
        }
        need(a,3,4);bool vertical=name=="VLOOKUP";var rr=range_arg(a[1]);int idx=(int)num(a[2]);bool approx=a.length<4||truth(a[3]);
        int lines=vertical?rr.r2-rr.r1+1:rr.c2-rr.c1+1, width=vertical?rr.c2-rr.c1+1:rr.r2-rr.r1+1, found=-1;
        if(idx<1||idx>width)throw new SheetFormulaError.INVALID("#REF!");
        for(int i=0;i<lines;i++){var v=at_offset(rr,vertical?i:0,vertical?0:i);int cmp=compare_values(v,a[0]);if(!approx){if(cmp==0){found=i;break;}}else{if(cmp>0)break;if(v.kind!=SheetValueKind.BLANK)found=i;}}
        if(found<0)throw new SheetFormulaError.INVALID("#N/A");return at_offset(rr,vertical?found:idx-1,vertical?idx-1:found);
    }
    private SheetValue statistics(string name,GenericArray<SheetValue> a) throws SheetFormulaError {
        if(name=="COUNTBLANK"){
            need(a,1,1);var rr=range_arg(a[0]);int64 count=(int64)(rr.r2-rr.r1+1)*(rr.c2-rr.c1+1);
            foreach(var v in values(rr))if(v.kind!=SheetValueKind.BLANK&&!(v.kind==SheetValueKind.TEXT&&v.text==""))count--;
            return number(count);
        }
        if(name=="SUMPRODUCT"){
            if(a.length==0)throw new SheetFormulaError.INVALID("#N/A");var rr=range_arg(a[0]);guard_range(rr);
            foreach(var v in a){range_arg(v);if(v.r2-v.r1!=rr.r2-rr.r1||v.c2-v.c1!=rr.c2-rr.c1)throw new SheetFormulaError.INVALID("#VALUE!");}
            double total=0;for(int r=0;r<=rr.r2-rr.r1;r++)for(int c=0;c<=rr.c2-rr.c1;c++){double product=1;foreach(var rg in a){var v=at_offset(rg,r,c);product*=v.kind==SheetValueKind.NUMBER?v.number:0;}total+=product;}return number(total);
        }
        bool ranked=name=="LARGE"||name=="SMALL";if(ranked)need(a,2,2);
        var nums=new GenericArray<SheetValue>();double sum=0;
        for(int i=0;i<(ranked?1:a.length);i++)foreach(var v in values(a[i]))if(v.kind==SheetValueKind.NUMBER){nums.add(v);sum+=v.number;}
        int n=(int)nums.length;if(n==0)throw new SheetFormulaError.INVALID(name=="STDEV"?"#DIV/0!":"#NUM!");
        if(name=="STDEV"){if(n<2)throw new SheetFormulaError.INVALID("#DIV/0!");double mean=sum/n,total=0;foreach(var v in nums)total+=(v.number-mean)*(v.number-mean);return number(Math.sqrt(total/(n-1)));}
        nums.sort((x,y)=>x.number<y.number?-1:x.number>y.number?1:0);
        if(ranked){int k=(int)num(a[1]);if(k<1||k>n)throw new SheetFormulaError.INVALID("#NUM!");return nums[name=="SMALL"?k-1:n-k];}
        return number(n%2==1?nums[n/2].number:(nums[n/2-1].number+nums[n/2].number)/2);
    }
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
        case "COUNTBLANK": case "MEDIAN": case "STDEV": case "LARGE": case "SMALL": case "SUMPRODUCT": return statistics(name,a);
        case "COUNTIF": case "SUMIF": case "AVERAGEIF": case "COUNTIFS": case "SUMIFS": return conditional(name,a);
        case "VLOOKUP": case "HLOOKUP": case "INDEX": case "MATCH": return lookup(name,a);
        case "ROW": case "COLUMN": need(a,0,1); if(a.length==0)return number(name=="ROW"?current_row+1:current_col+1); var rr=range_arg(a[0]);return number(name=="ROW"?rr.r1+1:rr.c1+1);
        case "ROWS": case "COLUMNS": need(a,1,1);var rg=range_arg(a[0]);return number(name=="ROWS"?rg.r2-rg.r1+1:rg.c2-rg.c1+1);
        case "TRUE": case "FALSE": need(a,0,0);return new SheetValue.logical(name=="TRUE");
        case "AND": case "OR": bool result=name=="AND";foreach(var arg in a)foreach(var v in values(arg)){if(v.kind==SheetValueKind.BLANK)continue;bool b=truth(v);result=name=="AND"?result&&b:result||b;}return new SheetValue.logical(result);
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
        case "NOT": need (a,1,1); return new SheetValue.logical (!truth (a[0]));
        default: throw new SheetFormulaError.INVALID ("#NAME?");
        }
    }
}
}
