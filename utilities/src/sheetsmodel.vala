// SPDX-License-Identifier: GPL-3.0-or-later
// Sparse worksheet storage. Coordinates and defaults match Services/SheetModel.cs.
namespace Utility {
public enum SheetNumberFormat { GENERAL, NUMBER, THOUSANDS, CURRENCY, PERCENT, DATE, TEXT }
public class SheetFormat : Object {
    public bool bold;
    public bool italic;
    public bool underline;
    public uint color;
    public uint fill;
    public uint8 align;
    public uint8 borders;
    public SheetNumberFormat number_format;
    public int decimals = -1;
    public SheetFormat copy () {
        var f = new SheetFormat ();
        f.bold = bold; f.italic = italic; f.underline = underline;
        f.color = color; f.fill = fill; f.align = align; f.borders = borders;
        f.number_format = number_format; f.decimals = decimals; return f;
    }
    public bool is_default () {
        return !bold && !italic && !underline && color == 0 && fill == 0 && align == 0 &&
            borders == 0 && number_format == SheetNumberFormat.GENERAL && decimals == -1;
    }
}
public class SheetCell : Object {
    public string raw;
    public SheetFormat? format;
    public SheetCell (string raw = "", SheetFormat? format = null) { this.raw = raw; this.format = format; }
}
private class SheetChange : Object {
    public int key;
    public SheetCell? before;
    public SheetCell? after;
    public SheetChange (int key, SheetCell? before, SheetCell? after) {
        this.key = key; this.before = before; this.after = after;
    }
}
private class SheetSizeChange : Object {
    public bool column;
    public int index;
    public int before;
    public int after;
    public SheetSizeChange(bool col,int i,int b,int a){column=col;index=i;before=b;after=a;}
}
private class SheetEdit : Object {
    public GenericArray<SheetSizeChange> sizes = new GenericArray<SheetSizeChange>();
    public GenericArray<SheetChange> changes = new GenericArray<SheetChange> ();
    public HashTable<int, SheetChange> index = new HashTable<int, SheetChange> (direct_hash, direct_equal);
}
public delegate void SheetCellVisitor (int row, int column, SheetCell cell);
public delegate void SheetSizeVisitor(int index,int pixels);
public class SheetDocument : Object {
    public string sheet_name = "Sheet1";
    private HashTable<int,int> column_sizes = new HashTable<int,int>(direct_hash,direct_equal);
    private HashTable<int,int> row_sizes = new HashTable<int,int>(direct_hash,direct_equal);
    public int column_width(int c){int w=column_sizes.lookup(c);return w==0?(int)DEFAULT_COL_WIDTH:w;}
    public int row_height(int r){int h=row_sizes.lookup(r);return h==0?(int)DEFAULT_ROW_HEIGHT:h;}
    public void each_column_size(SheetSizeVisitor cb){column_sizes.foreach((i,v)=>cb(i,v));}
    public void each_row_size(SheetSizeVisitor cb){row_sizes.foreach((i,v)=>cb(i,v));}
    public double column_offset(int from,int to){
        if(to<from)return -column_offset(to,from);
        double x=(to-from)*DEFAULT_COL_WIDTH;
        column_sizes.foreach((i,v)=>{if(i>=from&&i<to)x+=v-DEFAULT_COL_WIDTH;});return x;
    }
    public double row_offset(int from,int to){
        if(to<from)return -row_offset(to,from);
        double y=(to-from)*DEFAULT_ROW_HEIGHT;
        row_sizes.foreach((i,v)=>{if(i>=from&&i<to)y+=v-DEFAULT_ROW_HEIGHT;});return y;
    }
    private void put_size(bool col,int i,int pixels){
        var sizes=col?column_sizes:row_sizes;int normal=col?(int)DEFAULT_COL_WIDTH:(int)DEFAULT_ROW_HEIGHT;
        if(pixels==normal)sizes.remove(i);else sizes.insert(i,pixels);
    }
    public void load_size(bool col,int i,int pixels){
        if(i<0||i>=(col?MAX_COLS:MAX_ROWS))return;
        put_size(col,i,pixels.clamp(col?24:16,col?1600:800));
    }
    public void set_size(bool col,int i,int pixels){
        if(i<0||i>=(col?MAX_COLS:MAX_ROWS))return;
        int before=col?column_width(i):row_height(i);pixels=pixels.clamp(col?24:16,col?1600:800);
        if(before==pixels)return;
        bool own=depth==0;if(own)begin_edit();
        pending.sizes.add(new SheetSizeChange(col,i,before,pixels));put_size(col,i,pixels);
        if(own)end_edit();
    }
    public void reset_sizes(){
        int[] cols={};int[] rows={};
        column_sizes.foreach((i,v)=>{cols+=i;});row_sizes.foreach((i,v)=>{rows+=i;});
        begin_edit();foreach(int i in cols)set_size(true,i,(int)DEFAULT_COL_WIDTH);foreach(int i in rows)set_size(false,i,(int)DEFAULT_ROW_HEIGHT);end_edit();
    }
    public void clear_range(int r1,int c1,int r2,int c2){
        var targets=new GenericArray<SheetChange>();
        each_cell((r,c,v)=>{if(r>=r1&&r<=r2&&c>=c1&&c<=c2&&v.raw!="")targets.add(new SheetChange(key(r,c),v,null));});
        begin_edit();foreach(var t in targets)set_raw(t.key>>10,t.key&1023,"");end_edit();
    }
    // Imported features outside the preview's model must not be silently overwritten.
    public bool requires_save_as;
    public string import_notice = "";
    public void each_cell (SheetCellVisitor visit) {
        cells.foreach ((k, v) => visit (k >> 10, k & 1023, v));
    }
    public void load_cell (int r, int c, SheetCell value) {
        if (!valid (r,c)) return;
        if (value.raw == "" && (value.format == null || value.format.is_default ())) return;
        put (key (r,c),value);
    }
    public bool has_formulas () {
        bool found = false;
        cells.foreach ((k,v) => { if (v.raw.has_prefix ("=") && v.raw.length > 1) found = true; });
        return found;
    }
    public bool has_formatting () {
        bool found = column_sizes.size()>0 || row_sizes.size()>0;
        cells.foreach ((k,v) => { if (v.format != null && !v.format.is_default ()) found = true; });
        return found;
    }
    public const int MAX_ROWS = 100000;
    public const int MAX_COLS = 702;
    public const double DEFAULT_COL_WIDTH = 96;
    public const double DEFAULT_ROW_HEIGHT = 24;
    private HashTable<int, SheetCell> cells = new HashTable<int, SheetCell> (direct_hash, direct_equal);
    private GenericArray<SheetEdit> undo_stack = new GenericArray<SheetEdit> ();
    private GenericArray<SheetEdit> redo_stack = new GenericArray<SheetEdit> ();
    private SheetEdit? pending;
    private int depth;
    private bool extent_dirty = true;
    public uint64 revision { get; private set; }
    private int rows;
    private int cols;
    public signal void changed ();
    public bool can_undo { get { return undo_stack.length > 0; } }
    public bool can_redo { get { return redo_stack.length > 0; } }
    public int used_rows { get { measure (); return rows; } }
    public int used_cols { get { measure (); return cols; } }
    public static bool valid (int r, int c) { return r >= 0 && r < MAX_ROWS && c >= 0 && c < MAX_COLS; }
    private static int key (int r, int c) { return (r << 10) | c; }
    private void measure () {
        if (!extent_dirty) return;
        rows = 0; cols = 0;
        cells.foreach ((k, cell) => { rows = int.max (rows, (k >> 10) + 1); cols = int.max (cols, (k & 1023) + 1); });
        extent_dirty = false;
    }
    public SheetCell? cell (int r, int c) { return valid (r, c) ? cells.lookup (key (r, c)) : null; }
    public string raw (int r, int c) { var v = cell (r, c); return v != null ? v.raw : ""; }
    public void begin_edit () { if (depth++ == 0) pending = new SheetEdit (); }
    public void end_edit () {
        if (depth == 0 || --depth > 0) return;
        var group = pending; pending = null;
        if (group == null || (group.changes.length == 0 && group.sizes.length == 0)) return;
        undo_stack.add (group);
        if (undo_stack.length > 200) undo_stack.remove_index (0);
        redo_stack.remove_range (0, redo_stack.length); changed ();
    }
    private void put (int k, SheetCell? value) {
        if (value == null) cells.remove (k); else cells.insert (k, value);
        extent_dirty = true; revision++;
    }
    public void set_cell (int r, int c, SheetCell? value) {
        if (!valid (r, c)) return;
        int k = key (r, c); var old = cells.lookup (k);
        if (value != null && value.raw == "" && (value.format == null || value.format.is_default ())) value = null;
        if (old == value) return;
        bool own = depth == 0; if (own) begin_edit ();
        var group = pending;
        if (group != null) {
            var entry = group.index.lookup (k);
            if (entry != null) entry.after = value;
            else { entry = new SheetChange (k, old, value); group.changes.add (entry); group.index.insert (k, entry); }
        }
        put (k, value); if (own) end_edit ();
    }
    public void set_raw (int r, int c, string value) {
        var old = cell (r, c); if (raw (r, c) == value) return;
        set_cell (r, c, new SheetCell (value, old != null ? old.format : null));
    }
    public void set_format (int r, int c, SheetFormat format) {
        set_cell (r, c, new SheetCell (raw (r, c), format.copy ()));
    }
    public bool undo () {
        if (depth != 0 || !can_undo) return false;
        var g = undo_stack[undo_stack.length - 1]; undo_stack.remove_index (undo_stack.length - 1);
        for (int i = (int) g.changes.length - 1; i >= 0; i--) { var e = g.changes[i]; put (e.key, e.before); }
        for(int i=(int)g.sizes.length-1;i>=0;i--){var s=g.sizes[i];put_size(s.column,s.index,s.before);}
        redo_stack.add (g); changed (); return true;
    }
    public bool redo () {
        if (depth != 0 || !can_redo) return false;
        var g = redo_stack[redo_stack.length - 1]; redo_stack.remove_index (redo_stack.length - 1);
        for (uint i = 0; i < g.changes.length; i++) { var e = g.changes[i]; put (e.key, e.after); }
        foreach(var s in g.sizes)put_size(s.column,s.index,s.after);
        undo_stack.add (g); changed (); return true;
    }
    public void clear_history () { undo_stack.remove_range (0, undo_stack.length); redo_stack.remove_range (0, redo_stack.length); }
    // Fill a rectangular source outward in one axis, retaining source formatting.
    public bool fill(int r1,int c1,int r2,int c2,int tr1,int tc1,int tr2,int tc2,bool series=true){
        if(!valid(r1,c1)||!valid(r2,c2)||!valid(tr1,tc1)||!valid(tr2,tc2)||r1>r2||c1>c2||tr1>r1||tc1>c1||tr2<r2||tc2<c2)return false;
        bool vertical=c1==tc1&&c2==tc2&&(r1!=tr1||r2!=tr2);
        bool horizontal=r1==tr1&&r2==tr2&&(c1!=tc1||c2!=tc2);
        if(!vertical&&!horizontal)return false;
        if((int64)(tr2-tr1+1)*(tc2-tc1+1)>1000000)return false;
        begin_edit();
        int lines=vertical?c2-c1+1:r2-r1+1,n=vertical?r2-r1+1:c2-c1+1;
        for(int line=0;line<lines;line++){
            var source=new SheetCell?[n];bool numeric=true;double first=0,last=0;
            for(int i=0;i<n;i++){
                var v=cell(vertical?r1+i:r1+line,vertical?c1+line:c1+i);source[i]=v;
                double value=0;
                if(v==null||v.raw==""||!double.try_parse(v.raw,out value)||value.is_nan()||value.is_infinity()!=0)numeric=false;
                if(i==0)first=value;if(i==n-1)last=value;
            }
            int start=vertical?r1:c1,from=vertical?tr1:tc1,to=vertical?tr2:tc2;
            for(int dest=from;dest<=to;dest++){
                int offset=dest-start;if(offset>=0&&offset<n)continue;
                int k=((offset%n)+n)%n;var v=source[k];int r=vertical?dest:r1+line,c=vertical?c1+line:dest;
                if(v==null){set_cell(r,c,null);continue;}
                string raw=v.raw;
                if(series&&numeric&&n>=2)raw=new SheetValue.numeric(first+(last-first)*offset/(n-1)).display();
                else if(series&&n==1&&!numeric&&!raw.has_prefix("=")){
                    int p=raw.length;while(p>0&&raw[p-1].isdigit())p--;
                    int width=raw.length-p;int64 value=0;
                    // Numbered labels use decimal digits even when zero-padded (e.g. Item009).
                    if(width>0&&width<=15){
                        for(int i=p;i<raw.length;i++)value=value*10+(raw[i]-'0');
                        string suffix=int64.max(0,value+offset).to_string();
                        if(suffix.length<width)suffix=string.nfill(width-suffix.length,'0')+suffix;
                        raw=raw.substring(0,p)+suffix;
                    }
                }
                if(raw.has_prefix("="))raw=SheetsFormula.shift_formula(raw,vertical?offset-k:0,vertical?0:offset-k);
                set_cell(r,c,new SheetCell(raw,v.format));
            }
        }
        end_edit();return true;
    }
    public static string column_name (int c) {
        string s = ""; for (int n = c + 1; n > 0; n = (n - 1) / 26) s = "%c".printf ((char) ('A' + (n - 1) % 26)) + s;
        return s;
    }
    public static string address (int r, int c) { return column_name (c) + (r + 1).to_string (); }
    public static bool parse_address (string text, out int r, out int c) {
        r = -1; c = -1; int i = 0; string s = text.up ();
        if (s[i] == '$') i++;
        int col = 0; int count = 0;
        while (s[i] >= 'A' && s[i] <= 'Z') { col = col * 26 + s[i++] - 'A' + 1; if (++count > 3) return false; }
        if (count == 0) return false;
        if (s[i] == '$') i++;
        int row = 0; count = 0;
        while (s[i] >= '0' && s[i] <= '9') { row = row * 10 + s[i++] - '0'; if (++count > 7) return false; }
        if (count == 0 || s[i] != 0 || !valid (row - 1, col - 1)) return false;
        r = row - 1; c = col - 1; return true;
    }
}
// Sparse snapshot used for internal clipboard. Empty cells are represented by absence.
public class SheetBlock : Object {
    public int source_row;
    public int source_col;
    public int rows;
    public int cols;
    private HashTable<int,SheetCell> cells=new HashTable<int,SheetCell>(direct_hash,direct_equal);
    public SheetBlock(SheetDocument doc,int r1,int c1,int r2,int c2){
        source_row=r1;source_col=c1;rows=r2-r1+1;cols=c2-c1+1;
        doc.each_cell((r,c,v)=>{if(r>=r1&&r<=r2&&c>=c1&&c<=c2)cells.insert(((r-r1)<<10)|(c-c1),new SheetCell(v.raw,v.format!=null?v.format.copy():null));});
    }
    public bool paste(SheetDocument doc,int r,int c,bool translate=true){
        if(!SheetDocument.valid(r,c)||!SheetDocument.valid(r+rows-1,c+cols-1))return false;
        int[] targets={};
        doc.each_cell((rr,cc,v)=>{if(rr>=r&&rr<r+rows&&cc>=c&&cc<c+cols)targets+=(rr<<10)|cc;});
        doc.begin_edit();
        foreach(int k in targets)doc.set_cell(k>>10,k&1023,null);
        cells.foreach((k,v)=>{
            string raw=translate?SheetsFormula.shift_formula(v.raw,r-source_row,c-source_col):v.raw;
            doc.set_cell(r+(k>>10),c+(k&1023),new SheetCell(raw,v.format));
        });
        doc.end_edit();return true;
    }
}
}
