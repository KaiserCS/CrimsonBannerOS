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
// Document number formatting is shared by the grid, clipboard and delimited export.
public class SheetDisplay : Object {
    public static string formatted(SheetValue v,SheetFormat? f){
        if(v.kind!=SheetValueKind.NUMBER||f==null)return v.display();
        int d=f.decimals<0?2:f.decimals.clamp(0,10);
        double n=v.number;
        switch(f.number_format){
        case SheetNumberFormat.DATE:
            if(n>=-693593&&n<2958466){
                var epoch=new DateTime.utc(1899,12,30,0,0,0);
                var date=epoch.add_days((int)Math.floor(n));
                if(date!=null)return date.format("%Y-%m-%d");
            }
            return v.display();
        case SheetNumberFormat.PERCENT:
            if((n*100).is_infinity()!=0)return v.display();
            return "%.*f%%".printf(f.decimals<0?0:d,n*100);
        case SheetNumberFormat.NUMBER: return "%.*f".printf(d,n);
        case SheetNumberFormat.THOUSANDS: return grouped(n,d);
        case SheetNumberFormat.CURRENCY: return (n<0?"-$":"$")+grouped(Math.fabs(n),d);
        case SheetNumberFormat.TEXT: return v.display();
        default: return f.decimals<0?v.display():"%.*f".printf(d,n);
        }
    }
    private static string grouped(double n,int d){
        string s="%.*f".printf(d,Math.fabs(n));
        string[] parts=s.split(".");
        var b=new StringBuilder();string whole=parts[0];
        if(n<0)b.append_c('-');
        for(int i=0;i<whole.length;i++){
            if(i>0&&(whole.length-i)%3==0)b.append_c(',');
            b.append_c(whole[i]);
        }
        if(parts.length>1){b.append_c('.');b.append(parts[1]);}
        return b.str;
    }
    private static bool numeric(string s,out double n){
        n=0;
        if(s==""||!double.try_parse(s,out n)||n.is_nan()||n.is_infinity()!=0)return false;
        return true;
    }
    public static bool parse_hex(string value,out uint result){
        result=0;string s=value.strip();if(s.has_prefix("#"))s=s.substring(1);
        if(s.length!=6)return false;
        for(int i=0;i<s.length;i++)if(!s[i].isxdigit())return false;
        result=(uint)uint64.parse(s,16)|0xff000000U;return true;
    }
    // Normalize only recognizable typed input; imports and model copies can retain raw values.
    public static SheetCell typed(string typed,SheetFormat? existing=null){
        var f=existing!=null?existing.copy():new SheetFormat();
        string raw=typed;
        if(raw==""||raw.has_prefix("'"))return new SheetCell(raw,f);
        if(f.number_format==SheetNumberFormat.TEXT)return new SheetCell("'"+raw,f);
        if(raw.has_prefix("="))return new SheetCell(raw,f);
        string t=raw.strip();double n=0;
        bool general=f.number_format==SheetNumberFormat.GENERAL;
        if((general||f.number_format==SheetNumberFormat.PERCENT)&&t.has_suffix("%")&&numeric(t.substring(0,t.length-1),out n)){
            raw=(n/100).to_string();f.number_format=SheetNumberFormat.PERCENT;
            if(f.decimals<0){int dot=t.index_of(".");f.decimals=dot<0?0:int.min(10,t.length-dot-2);}
        }else if((general||f.number_format==SheetNumberFormat.CURRENCY)&&(t.has_prefix("$")||t.has_prefix("-$"))){
            string amount=t.has_prefix("-$")?"-"+t.substring(2):t.substring(1);
            if(valid_grouping(amount)&&numeric(amount.replace(",",""),out n)){raw=n.to_string();f.number_format=SheetNumberFormat.CURRENCY;}
        }else if((general||f.number_format==SheetNumberFormat.NUMBER||f.number_format==SheetNumberFormat.THOUSANDS||f.number_format==SheetNumberFormat.CURRENCY)&&t.contains(",")&&valid_grouping(t)&&numeric(t.replace(",",""),out n)){
            raw=n.to_string();
        }else if(general||f.number_format==SheetNumberFormat.DATE){
            if(parse_date(t,out n)){raw=n.to_string();f.number_format=SheetNumberFormat.DATE;}
        }
        return new SheetCell(raw,f);
    }
    private static bool valid_grouping(string s){
        if(!s.contains(","))return true;
        return Regex.match_simple("^[+-]?[0-9]{1,3}(,[0-9]{3})+(\\.[0-9]+)?$",s);
    }
    private static bool parse_date(string s,out double serial){
        serial=0;
        if(!Regex.match_simple("^([0-9]{4}-[0-9]{1,2}-[0-9]{1,2}|[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}|[0-9]{1,2}-[0-9]{1,2}-[0-9]{4})$",s))return false;
        string[] p=s.replace("/","-").split("-");
        int y=0,m=0,d=0;
        if(p[0].length==4){y=int.parse(p[0]);m=int.parse(p[1]);d=int.parse(p[2]);}
        else{m=int.parse(p[0]);d=int.parse(p[1]);y=int.parse(p[2]);}
        if(y<1||y>9999||m<1||m>12||d<1||d>31||!Date.valid_dmy((DateDay)d,(DateMonth)m,(DateYear)y))return false;
        var date=new DateTime.utc(y,m,d,0,0,0);var epoch=new DateTime.utc(1899,12,30,0,0,0);
        serial=(double)date.difference(epoch)/86400000000.0;return true;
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
private class SheetSortRow : Object {
    public int row;
    public SheetValue key_value;
    public SheetSortRow(int row,SheetValue value){this.row=row;key_value=value;}
}
private class SheetEdit : Object {
    public bool layout_changed;
    public GenericArray<SheetEmbeddedChart>? before_charts;
    public GenericArray<SheetEmbeddedChart>? after_charts;
    public int before_frozen_rows;
    public int before_frozen_cols;
    public int after_frozen_rows;
    public int after_frozen_cols;
    public HashTable<int,int>? before_hidden;
    public HashTable<int,int>? after_hidden;
    public GenericArray<SheetSizeChange> sizes = new GenericArray<SheetSizeChange>();
    public GenericArray<SheetChange> changes = new GenericArray<SheetChange> ();
    public HashTable<int, SheetChange> index = new HashTable<int, SheetChange> (direct_hash, direct_equal);
}
public delegate void SheetCellVisitor (int row, int column, SheetCell cell);
public delegate void SheetSizeVisitor(int index,int pixels);
public class SheetDocument : Object {
    public string sheet_name = "Sheet1";
    private GenericArray<SheetEmbeddedChart> charts=new GenericArray<SheetEmbeddedChart>();
    public const int MAX_CHARTS=32;
    public int chart_count {get{return (int)charts.length;}}
    public SheetEmbeddedChart? chart_at(int index){return index>=0&&index<chart_count?charts[index]:null;}
    private GenericArray<SheetEmbeddedChart> copy_charts(){
        var copy=new GenericArray<SheetEmbeddedChart>();foreach(var chart in charts)copy.add(chart);return copy;
    }
    private void remember_charts(){
        if(pending!=null&&pending.before_charts==null)pending.before_charts=copy_charts();
    }
    private void restore_charts(SheetEdit g,bool forward){
        var snapshot=forward?g.after_charts:g.before_charts;
        if(snapshot==null)return;
        charts=new GenericArray<SheetEmbeddedChart>();foreach(var chart in snapshot)charts.add(chart);
    }
    public bool load_chart(SheetEmbeddedChart chart){
        if(chart_count>=MAX_CHARTS||!chart.valid())return false;
        charts.add(chart);return true;
    }
    public bool add_chart(SheetEmbeddedChart chart){
        if(chart_count>=MAX_CHARTS||!chart.valid())return false;
        begin_edit();remember_charts();charts.add(chart);end_edit();return true;
    }
    public bool update_chart(int index,SheetEmbeddedChart chart){
        if(chart_at(index)==null||!chart.valid())return false;
        begin_edit();remember_charts();var updated=new GenericArray<SheetEmbeddedChart>();
        for(int i=0;i<chart_count;i++)updated.add(i==index?chart:charts[i]);
        charts=updated;end_edit();return true;
    }
    public bool remove_chart(int index){
        if(chart_at(index)==null)return false;
        begin_edit();remember_charts();charts.remove_index(index);end_edit();return true;
    }
    public int frozen_rows { get; private set; }
    public int frozen_cols { get; private set; }
    private HashTable<int,int> hidden_rows=new HashTable<int,int>(direct_hash,direct_equal);
    public int hidden_count { get { return (int)hidden_rows.size(); } }
    public bool row_hidden(int r){return hidden_rows.contains(r);}
    public int visible_row_height(int r){return row_hidden(r)?0:row_height(r);}
    public int next_visible_row(int r,int step=1){
        r=r.clamp(0,MAX_ROWS-1);
        int direction=step<0?-1:1;
        for(int i=r;i>=0&&i<MAX_ROWS;i+=direction)if(!row_hidden(i))return i;
        for(int i=r-direction;i>=0&&i<MAX_ROWS;i-=direction)if(!row_hidden(i))return i;
        return r;
    }
    public void each_hidden_row(SheetSizeVisitor cb){hidden_rows.foreach((i,v)=>cb(i,row_height(i)));}
    public void load_hidden(int r){if(r>=0&&r<MAX_ROWS)hidden_rows.insert(r,1);}
    public void load_frozen(int r,int c){frozen_rows=r.clamp(0,MAX_ROWS-1);frozen_cols=c.clamp(0,MAX_COLS-1);}
    private HashTable<int,int> copy_hidden(){
        var result=new HashTable<int,int>(direct_hash,direct_equal);hidden_rows.foreach((i,v)=>result.insert(i,1));return result;
    }
    private void remember_layout(){
        if(pending==null||pending.layout_changed)return;
        pending.layout_changed=true;pending.before_frozen_rows=frozen_rows;pending.before_frozen_cols=frozen_cols;
        pending.before_hidden=copy_hidden();
    }
    private void restore_layout(SheetEdit g,bool forward){
        if(!g.layout_changed)return;
        frozen_rows=forward?g.after_frozen_rows:g.before_frozen_rows;
        frozen_cols=forward?g.after_frozen_cols:g.before_frozen_cols;
        var snapshot=forward?g.after_hidden:g.before_hidden;
        hidden_rows=new HashTable<int,int>(direct_hash,direct_equal);
        if(snapshot!=null)snapshot.foreach((i,v)=>hidden_rows.insert(i,1));
    }
    public void freeze(int rows,int cols){
        rows=rows.clamp(0,MAX_ROWS-1);cols=cols.clamp(0,MAX_COLS-1);
        if(rows==frozen_rows&&cols==frozen_cols)return;
        begin_edit();remember_layout();load_frozen(rows,cols);end_edit();
    }
    public void clear_filter(){
        if(hidden_count==0)return;
        begin_edit();remember_layout();hidden_rows.remove_all();end_edit();
    }
    private static bool blank_value(SheetValue v){return v.kind==SheetValueKind.BLANK||(v.kind==SheetValueKind.TEXT&&v.text=="");}
    private static int compare_sort(SheetValue a,SheetValue b,bool ascending){
        bool ab=blank_value(a),bb=blank_value(b);
        if(ab||bb)return ab==bb?0:ab?1:-1;
        bool an=a.kind==SheetValueKind.NUMBER,bn=b.kind==SheetValueKind.NUMBER;
        int cmp=0;
        if(an&&bn)cmp=a.number<b.number?-1:a.number>b.number?1:0;
        else if(an!=bn)cmp=an?-1:1;
        else cmp=strcmp(a.display().casefold(),b.display().casefold());
        return ascending?cmp:-cmp;
    }
    public bool looks_like_header(int r1,int c1,int c2,int r2){
        var e=new SheetsFormula(this);bool text=false;
        for(int c=c1;c<=c2;c++){
            var v=e.evaluate(r1,c);if(v.kind==SheetValueKind.NUMBER)return false;
            if(v.kind==SheetValueKind.TEXT&&v.text!="")text=true;
        }
        if(!text)return false;
        for(int r=r1+1;r<=int.min(r2,r1+25);r++)for(int c=c1;c<=c2;c++)
            if(e.evaluate(r,c).kind==SheetValueKind.NUMBER)return true;
        return false;
    }
    // Match legacy Sheets: stable sort, blanks last, formula references unchanged.
    public bool sort_rows(int r1,int r2,int c1,int c2,int key_col,bool ascending){
        if(!valid(r1,c1)||!valid(r2,c2)||r2<=r1||c1>c2||key_col<c1||key_col>c2||
            (int64)(r2-r1+1)*(c2-c1+1)>1000000)return false;
        var engine=new SheetsFormula(this);var order=new GenericArray<SheetSortRow>();
        var snapshot=new HashTable<int,SheetCell>(direct_hash,direct_equal);
        for(int r=r1;r<=r2;r++)order.add(new SheetSortRow(r,engine.evaluate(r,key_col)));
        each_cell((r,c,v)=>{if(r>=r1&&r<=r2&&c>=c1&&c<=c2)snapshot.insert(key(r,c),v);});
        order.sort_with_data((a,b)=>{int cmp=compare_sort(a.key_value,b.key_value,ascending);return cmp==0?a.row-b.row:cmp;});
        begin_edit();
        // Sorting a filtered range would otherwise leave visibility attached to old positions.
        if(hidden_count>0)clear_filter();
        for(int r=r1;r<=r2;r++){
            int source=order[r-r1].row;
            if(source==r)continue;
            for(int c=c1;c<=c2;c++)set_cell(r,c,snapshot.lookup(key(source,c)));
        }
        end_edit();return true;
    }
    public int apply_filter(int col,string op,string value,int first,int last){
        if(col<0||col>=MAX_COLS||first<0||last>=MAX_ROWS)return hidden_count;
        var e=new SheetsFormula(this);var matches=new HashTable<int,int>(direct_hash,direct_equal);
        double n=0;bool numeric=value.strip()!=""&&double.try_parse(value.strip(),out n)&&!n.is_nan()&&n.is_infinity()==0;
        string folded=value.casefold();Regex? wildcard=null;
        if((op=="equals"||op=="not equal")&&!numeric&&(value.contains("*")||value.contains("?"))){
            try{wildcard=new Regex("^"+Regex.escape_string(value).replace("\\*",".*").replace("\\?",".")+"$",RegexCompileFlags.CASELESS|RegexCompileFlags.DOTALL);}
            catch(RegexError err){}
        }
        for(int r=first;r<=last;r++){
            var v=e.evaluate(r,col);string str=v.display().casefold();bool keep=true;
            int cmp=strcmp(str,folded);
            if(numeric&&v.kind==SheetValueKind.NUMBER)cmp=v.number<n?-1:v.number>n?1:0;
            bool comparable=!numeric||v.kind==SheetValueKind.NUMBER;
            bool equal=comparable&&(wildcard!=null?wildcard.match(v.display()):cmp==0);
            switch(op){
            case "contains":keep=str.contains(folded);break;
            case "equals":keep=equal;break;
            case "not equal":keep=!equal;break;
            case ">":keep=comparable&&cmp>0;break;
            case "<":keep=comparable&&cmp<0;break;
            case "blank":keep=blank_value(v);break;
            case "not blank":keep=!blank_value(v);break;
            default:break;
            }
            if(!keep)matches.insert(r,1);
        }
        begin_edit();remember_layout();hidden_rows=matches;end_edit();return hidden_count;
    }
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
    public double visible_row_offset(int from,int to){
        if(to<from)return -visible_row_offset(to,from);
        double y=row_offset(from,to);
        hidden_rows.foreach((i,v)=>{if(i>=from&&i<to)y-=row_height(i);});return y;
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
        bool found = column_sizes.size()>0 || row_sizes.size()>0 || hidden_count>0 || frozen_rows>0 || frozen_cols>0 || chart_count>0;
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
        if (group == null || (group.changes.length == 0 && group.sizes.length == 0 && !group.layout_changed && group.before_charts==null)) return;
        if(group.before_charts!=null)group.after_charts=copy_charts();
        if(group.layout_changed){group.after_frozen_rows=frozen_rows;group.after_frozen_cols=frozen_cols;group.after_hidden=copy_hidden();}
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
    public void enter(int r,int c,string typed){
        var old=cell(r,c);if(old!=null&&old.raw==typed)return;
        set_cell(r,c,SheetDisplay.typed(typed,old!=null?old.format:null));
    }
    public bool set_borders(int r1,int c1,int r2,int c2,string mode){
        if(!valid(r1,c1)||!valid(r2,c2)||r1>r2||c1>c2||(int64)(r2-r1+1)*(c2-c1+1)>1000000)return false;
        begin_edit();
        for(int r=r1;r<=r2;r++)for(int c=c1;c<=c2;c++){
            var v=cell(r,c);var f=v!=null&&v.format!=null?v.format.copy():new SheetFormat();
            uint8 edges=0;
            switch(mode){
            case "all": edges=15;break;
            case "outline": edges=(uint8)((c==c1?1:0)|(r==r1?2:0)|(c==c2?4:0)|(r==r2?8:0));break;
            case "left": edges=(uint8)(f.borders|1);break;
            case "top": edges=(uint8)(f.borders|2);break;
            case "right": edges=(uint8)(f.borders|4);break;
            case "bottom": edges=(uint8)(f.borders|8);break;
            default: edges=0;break;
            }
            if(edges==f.borders)continue;
            f.borders=edges;set_format(r,c,f);
        }
        end_edit();return true;
    }
    public void set_format (int r, int c, SheetFormat format) {
        set_cell (r, c, new SheetCell (raw (r, c), format.copy ()));
    }
    public bool undo () {
        if (depth != 0 || !can_undo) return false;
        var g = undo_stack[undo_stack.length - 1]; undo_stack.remove_index (undo_stack.length - 1);
        for (int i = (int) g.changes.length - 1; i >= 0; i--) { var e = g.changes[i]; put (e.key, e.before); }
        for(int i=(int)g.sizes.length-1;i>=0;i--){var s=g.sizes[i];put_size(s.column,s.index,s.before);}
        restore_layout(g,false);restore_charts(g,false);redo_stack.add (g); changed (); return true;
    }
    public bool redo () {
        if (depth != 0 || !can_redo) return false;
        var g = redo_stack[redo_stack.length - 1]; redo_stack.remove_index (redo_stack.length - 1);
        for (uint i = 0; i < g.changes.length; i++) { var e = g.changes[i]; put (e.key, e.after); }
        foreach(var s in g.sizes)put_size(s.column,s.index,s.after);
        restore_layout(g,true);restore_charts(g,true);undo_stack.add (g); changed (); return true;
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
