// SPDX-License-Identifier: GPL-3.0-or-later
// One drawing area, not a widget for each cell. Only the viewport is painted.
namespace Utility {
public class SheetsGrid : Gtk.DrawingArea {
    public SheetDocument document;
    public SheetsFormula formula;
    public Gtk.Adjustment horizontal = new Gtk.Adjustment (0, 0, 702, 1, 10, 10);
    public Gtk.Adjustment vertical = new Gtk.Adjustment (0, 0, 100000, 1, 20, 20);
    public int row { get; private set; }
    public int column { get; private set; }
    public int anchor_row { get; private set; }
    public int anchor_col { get; private set; }
    public int first_row { get { return int.min (row,anchor_row); } }
    public int last_row { get { return int.max (row,anchor_row); } }
    public int first_col { get { return int.min (column,anchor_col); } }
    public int last_col { get { return int.max (column,anchor_col); } }
    public double zoom = 1;
    private double drag_x;
    private double drag_y;
    private int drag_mode;
    private int resize_index;
    private int resize_size;
    private int fill_r1;
    private int fill_c1;
    private int fill_r2;
    private int fill_c2;
    private bool resizing;
    private bool moved;
    private int preview_size;
    private int source_r1;
    private int source_c1;
    private int source_r2;
    private int source_c2;
    public signal void selection_changed ();
    public signal void edit_requested (string? initial);
    public signal void command (string name);
    // 0 = cells, 1 = columns, 2 = rows, 3 = worksheet corner.
    public signal void context_requested (double x, double y, int region);
    public SheetsGrid (SheetDocument doc) {
        document = doc; formula = new SheetsFormula (doc);
        focusable = true; hexpand = true; vexpand = true;
        set_draw_func ((a,cr,w,h) => draw_sheet (cr,w,h));
        horizontal.value_changed.connect (() => queue_draw ());
        vertical.value_changed.connect (() => queue_draw ());
        var click = new Gtk.GestureClick (); click.button = Gdk.BUTTON_PRIMARY;
        click.pressed.connect ((n,x,y) => {
            grab_focus ();
            int boundary=boundary_at(x,y,true);
            if(boundary>=0){if(n==2)auto_fit(boundary);return;}
            boundary=boundary_at(x,y,false);
            if(boundary>=0){if(n==2)document.set_size(false,boundary,(int)SheetDocument.DEFAULT_ROW_HEIGHT);return;}
            if(on_handle(x,y))return;
            bool shift=(click.get_current_event_state()&Gdk.ModifierType.SHIFT_MASK)!=0;
            if(x<54*zoom&&y<26*zoom){select_all();return;}
            if(y<26*zoom){select_column(col_at(x),shift);return;}
            if(x<54*zoom){select_row(row_at(y),shift);return;}
            select_point (x,y,shift);
            if (n == 2) edit_requested (null);
        }); add_controller (click);
        var drag = new Gtk.GestureDrag (); drag.button = Gdk.BUTTON_PRIMARY;
        drag.drag_begin.connect ((x,y) => {
            drag_x=x;drag_y=y;moved=false;resizing=false;drag_mode=0;
            int c=boundary_at(x,y,true),r=boundary_at(x,y,false);
            if(c>=0||r>=0){drag_mode=c>=0?1:2;resize_index=c>=0?c:r;resize_size=c>=0?document.column_width(c):document.row_height(r);preview_size=resize_size;}
            else if(on_handle(x,y)){
                drag_mode=3;source_r1=first_row;source_c1=first_col;source_r2=last_row;source_c2=last_col;
                fill_r1=source_r1;fill_c1=source_c1;fill_r2=source_r2;fill_c2=source_c2;
            }else if(y<26*zoom&&x>=54*zoom)drag_mode=4;
            else if(x<54*zoom&&y>=26*zoom)drag_mode=5;
            else if(x<54*zoom&&y<26*zoom)drag_mode=6;
        });
        drag.drag_update.connect ((dx,dy) => {
            if(!moved&&Math.fabs(dx)+Math.fabs(dy)<=4)return;
            moved=true;
            if(drag_mode==1||drag_mode==2){
                resizing=true;preview_size=(resize_size+(int)Math.round((drag_mode==1?dx:dy)/zoom)).clamp(drag_mode==1?24:16,drag_mode==1?1600:800);queue_draw();return;
            }
            if(drag_mode==6)return;
            double x=drag_x+dx,y=drag_y+dy;
            if(drag_mode!=5){if(x>get_width()-8)horizontal.value+=1;else if(x<54*zoom)horizontal.value-=1;}
            if(drag_mode!=4){if(y>get_height()-8)vertical.value+=1;else if(y<26*zoom)vertical.value-=1;}
            if(drag_mode==3){
                int r=row_at(y),c=col_at(x);
                fill_r1=source_r1;fill_c1=source_c1;fill_r2=source_r2;fill_c2=source_c2;
                double dist_r=r<source_r1?source_r1-r:r>source_r2?r-source_r2:0;
                double dist_c=c<source_c1?source_c1-c:c>source_c2?c-source_c2:0;
                if(dist_r*24>=dist_c*96){fill_r1=int.min(source_r1,r);fill_r2=int.max(source_r2,r);}
                else{fill_c1=int.min(source_c1,c);fill_c2=int.max(source_c2,c);}
                queue_draw();
            }else if(drag_mode==4)select_column(col_at(x),true);
            else if(drag_mode==5)select_row(row_at(y),true);
            else select_point(x,y,true);
        });
        drag.drag_end.connect (() => {
            if(resizing){resizing=false;document.set_size(drag_mode==1,resize_index,preview_size);}
            else if(drag_mode==3&&moved){
                if(document.fill(source_r1,source_c1,source_r2,source_c2,fill_r1,fill_c1,fill_r2,fill_c2)){
                    select_range(fill_r1,fill_c1,fill_r2,fill_c2);
                }
            }
            drag_mode=0;moved=false;queue_draw();
        });
        drag.cancel.connect(()=>{resizing=false;drag_mode=0;moved=false;queue_draw();});
        add_controller (drag);
        click.group(drag);
        var secondary = new Gtk.GestureClick (); secondary.button = Gdk.BUTTON_SECONDARY;
        secondary.pressed.connect ((n,x,y) => {
            grab_focus ();
            int region = 0;
            if (x < 54*zoom && y < 26*zoom) { select_all (); region = 3; }
            else if (y < 26*zoom) {
                int c = col_at (x);
                if (first_row != 0 || last_row != SheetDocument.MAX_ROWS-1 || c < first_col || c > last_col) select_column (c,false);
                region = 1;
            } else if (x < 54*zoom) {
                int r = row_at (y);
                if (first_col != 0 || last_col != SheetDocument.MAX_COLS-1 || r < first_row || r > last_row) select_row (r,false);
                region = 2;
            } else {
                int r = row_at (y), c = col_at (x);
                if (r < first_row || r > last_row || c < first_col || c > last_col) select (r,c);
            }
            context_requested (x,y,region);
        }); add_controller (secondary);
        var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.BOTH_AXES);
        scroll.scroll.connect ((dx,dy) => { horizontal.value += dx*3; vertical.value += dy*3; return true; }); add_controller (scroll);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k,code,mods) => {
            bool shift = (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
            if (k == Gdk.Key.Menu || (shift && k == Gdk.Key.F10)) {
                int x,y,w,h; cell_position (out x,out y,out w,out h);
                bool all_rows = first_row == 0 && last_row == SheetDocument.MAX_ROWS-1;
                bool all_cols = first_col == 0 && last_col == SheetDocument.MAX_COLS-1;
                int region = all_rows && all_cols ? 3 : all_rows ? 1 : all_cols ? 2 : 0;
                context_requested (double.max(1,double.min(get_width()-1,x+w/2)),
                    double.max(1,double.min(get_height()-1,y+h/2)),region);
                return true;
            }
            if ((mods & Gdk.ModifierType.CONTROL_MASK) != 0) {
                switch (Gdk.keyval_to_lower (k)) {
                case Gdk.Key.z: command ("undo"); return true;
                case Gdk.Key.y: command ("redo"); return true;
                case Gdk.Key.c: command ("copy"); return true;
                case Gdk.Key.x: command ("cut"); return true;
                case Gdk.Key.v: command ("paste"); return true;
                case Gdk.Key.b: command ("bold"); return true;
                case Gdk.Key.i: command ("italic"); return true;
                case Gdk.Key.u: command ("underline"); return true;
                case Gdk.Key.a: select_all(); return true;
                case Gdk.Key.d: command ("fill-down"); return true;
                case Gdk.Key.r: command ("fill-right"); return true;
                default: return false;
                }
            }
            switch (k) {
            case Gdk.Key.Up: select (row-1,column,shift); break;
            case Gdk.Key.Down: case Gdk.Key.Return: select (row+1,column,shift); break;
            case Gdk.Key.Left: select (row,column-1,shift); break;
            case Gdk.Key.Right: select (row,column+1,shift); break;
            case Gdk.Key.Tab: select (row,column+(shift?-1:1),false); break;
            case Gdk.Key.F2: edit_requested (null); break;
            case Gdk.Key.Delete: case Gdk.Key.BackSpace: command ("clear"); break;
            default:
                uint ch = Gdk.keyval_to_unicode (k);
                if (ch >= 32 && ch != 127 && (mods & Gdk.ModifierType.ALT_MASK)==0) { edit_requested (((unichar)ch).to_string ()); return true; }
                return false;
            }
            return true;
        }); add_controller (keys);
    }
    public void attach_document (SheetDocument doc, int r, int c, int ar, int ac, double sx, double sy, double z) {
        document = doc; formula = new SheetsFormula (doc);
        row = r; column = c; anchor_row = ar; anchor_col = ac; zoom = z;
        drag_mode=0;resizing=false;moved=false;horizontal.value = sx; vertical.value = sy; queue_draw ();
    }
    public void select (int r,int c,bool extend=false) {
        row = r.clamp (0,SheetDocument.MAX_ROWS-1); column = c.clamp (0,SheetDocument.MAX_COLS-1);
        if (!extend) { anchor_row = row; anchor_col = column; }
        if (row < vertical.value) vertical.value = row;
        if (row >= vertical.value+vertical.page_size) vertical.value = row-vertical.page_size+1;
        if (column < horizontal.value) horizontal.value = column;
        if (column >= horizontal.value+horizontal.page_size) horizontal.value = column-horizontal.page_size+1;
        selection_changed (); queue_draw ();
    }
    private double view_x(int c){return 54+document.column_offset((int)horizontal.value,c);}
    private double view_y(int r){return 26+document.row_offset((int)vertical.value,r);}
    private int col_at(double x){
        int c=(int)horizontal.value;double at=54,p=x/zoom;
        while(c<SheetDocument.MAX_COLS-1&&p>=at+document.column_width(c)){at+=document.column_width(c);c++;}
        return c;
    }
    private int row_at(double y){
        int r=(int)vertical.value;double at=26,p=y/zoom;
        while(r<SheetDocument.MAX_ROWS-1&&p>=at+document.row_height(r)){at+=document.row_height(r);r++;}
        return r;
    }
    private int boundary_at(double x,double y,bool col){
        if(col?(y>=26*zoom||x<54*zoom):(x>=54*zoom||y<26*zoom))return -1;
        int i=col?col_at(x):row_at(y);
        double p=(col?x:y)/zoom,edge=col?view_x(i):view_y(i);
        if(Math.fabs(p-edge)<=5/zoom&&i>(col?(int)horizontal.value:(int)vertical.value))return i-1;
        edge+=col?document.column_width(i):document.row_height(i);
        return Math.fabs(p-edge)<=5/zoom?i:-1;
    }
    private bool on_handle(double x,double y){
        if(last_row==SheetDocument.MAX_ROWS-1||last_col==SheetDocument.MAX_COLS-1)return false;
        double hx=view_x(last_col+1)*zoom,hy=view_y(last_row+1)*zoom;
        return x>=54*zoom&&y>=26*zoom&&Math.fabs(x-hx)<=6&&Math.fabs(y-hy)<=6;
    }
    public void select_range(int r1,int c1,int r2,int c2){
        row=r1;column=c1;anchor_row=r2;anchor_col=c2;selection_changed();queue_draw();
    }
    public void select_all(){select_range(0,0,SheetDocument.MAX_ROWS-1,SheetDocument.MAX_COLS-1);}
    private void select_column(int c,bool extend){
        int start=extend&&first_row==0&&last_row==SheetDocument.MAX_ROWS-1?anchor_col:c;
        select_range(0,c,SheetDocument.MAX_ROWS-1,start);
    }
    private void select_row(int r,bool extend){
        int start=extend&&first_col==0&&last_col==SheetDocument.MAX_COLS-1?anchor_row:r;
        select_range(r,0,start,SheetDocument.MAX_COLS-1);
    }
    private void select_point (double x,double y,bool extend) {select(row_at(y),col_at(x),extend);}
    public void cell_position (out int x,out int y,out int w,out int h) {
        x=(int)(view_x(column)*zoom);y=(int)(view_y(row)*zoom);
        w=(int)(document.column_width(column)*zoom);h=(int)(document.row_height(row)*zoom);
    }
    public void auto_fit(int c){
        int width=24;
        document.each_cell((r,col,cell)=>{
            if(col!=c||cell.raw=="")return;
            var layout=create_pango_layout(display(formula.evaluate(r,c),cell.format));
            var fd=new Pango.FontDescription();fd.set_family("Sans");fd.set_absolute_size(13*Pango.SCALE);
            if(cell.format!=null&&cell.format.bold)fd.set_weight(Pango.Weight.BOLD);
            if(cell.format!=null&&cell.format.italic)fd.set_style(Pango.Style.ITALIC);
            layout.set_font_description(fd);int w,h;layout.get_pixel_size(out w,out h);width=int.max(width,w+12);
        });
        document.set_size(true,c,width);
    }
    private void argb (Cairo.Context cr,uint c) {
        cr.set_source_rgb (((c>>16)&255)/255.0,((c>>8)&255)/255.0,(c&255)/255.0);
    }
    private void label (Cairo.Context cr,string text,double x,double y,double w,double h,uint ink,int align=1,SheetFormat? fmt=null) {
        var layout = Pango.cairo_create_layout (cr);
        var fd = new Pango.FontDescription (); fd.set_family ("Sans"); fd.set_absolute_size (13*Pango.SCALE);
        if (fmt != null && fmt.bold) fd.set_weight (Pango.Weight.BOLD);
        if (fmt != null && fmt.italic) fd.set_style (Pango.Style.ITALIC);
        layout.set_font_description (fd); layout.set_text (text,-1);
        if (fmt != null && fmt.underline) { var attrs = new Pango.AttrList (); attrs.insert (Pango.attr_underline_new (Pango.Underline.SINGLE)); layout.set_attributes (attrs); }
        int tw,th; layout.get_pixel_size (out tw,out th);
        if (align==3 && tw>w-8) { layout.set_text ("###",-1); layout.get_pixel_size (out tw,out th); }
        cr.save (); cr.rectangle (x+1,y+1,w-2,h-2); cr.clip (); argb (cr,ink);
        cr.move_to (align==2?x+(w-tw)/2:align==3?x+w-tw-4:x+4,y+(h-th)/2);
        Pango.cairo_show_layout (cr,layout); cr.restore ();
    }
    private string display(SheetValue v,SheetFormat? f){return SheetDisplay.formatted(v,f);}
    private uint cell_ink(SheetFormat? f,uint fallback){
        if(f==null)return fallback;
        if(f.color!=0)return f.color;
        if(f.fill==0)return fallback;
        // Automatic text and borders remain readable on a custom fill in either theme.
        double luminance=0.2126*((f.fill>>16)&255)+0.7152*((f.fill>>8)&255)+0.0722*(f.fill&255);
        return luminance>=140?0x1b1b1f:0xf5f5f5;
    }
    private void draw_borders(Cairo.Context cr,SheetFormat? f,double x,double y,double w,double h,uint ink){
        if(f==null||f.borders==0)return;
        argb(cr,ink);cr.set_line_width(1.5/zoom);
        if((f.borders&1)!=0){cr.move_to(x,y);cr.line_to(x,y+h);}
        if((f.borders&2)!=0){cr.move_to(x,y);cr.line_to(x+w,y);}
        if((f.borders&4)!=0){cr.move_to(x+w,y);cr.line_to(x+w,y+h);}
        if((f.borders&8)!=0){cr.move_to(x,y+h);cr.line_to(x+w,y+h);}
        cr.stroke();
    }
    private void draw_sheet (Cairo.Context cr,int width,int height) {
        Crimson.Mode mode; string accent; Crimson.Theme.from_settings (out mode,out accent);
        bool dark = get_settings ().gtk_application_prefer_dark_theme;
        uint paper = dark?0x1e1f24:0xffffff, grid = dark?0x35373f:0xdadce2, ink = dark?0xe8e8ec:0x1b1b1f, header = dark?0x292a30:0xf0f1f4;
        Gdk.RGBA a = Gdk.RGBA (); a.parse (accent);
        double w=width/zoom,h=height/zoom;
        int r0=(int)vertical.value,c0=(int)horizontal.value;
        int rend=r0,cend=c0;double next_y=26,next_x=54;
        while(rend<SheetDocument.MAX_ROWS&&next_y<h){next_y+=document.row_height(rend);rend++;}
        while(cend<SheetDocument.MAX_COLS&&next_x<w){next_x+=document.column_width(cend);cend++;}
        int nr=int.max(1,rend-r0),nc=int.max(1,cend-c0);
        if(vertical.page_size!=nr){vertical.upper=SheetDocument.MAX_ROWS+nr-1;vertical.page_size=nr;}
        if(horizontal.page_size!=nc){horizontal.upper=SheetDocument.MAX_COLS+nc-1;horizontal.page_size=nc;}
        cr.scale(zoom,zoom); argb(cr,paper); cr.paint ();
        double y=26;
        for(int r=r0;r<rend;r++){
            double rh=document.row_height(r),x=54;
            for(int c=c0;c<cend;c++){
                double cw=document.column_width(c);var cell=document.cell(r,c);var f=cell!=null?cell.format:null;
                if (f!=null && f.fill!=0) { argb(cr,f.fill); cr.rectangle(x,y,cw,rh); cr.fill (); }
                if (r>=first_row && r<=last_row && c>=first_col && c<=last_col) { cr.set_source_rgba(a.red,a.green,a.blue,0.12); cr.rectangle(x,y,cw,rh); cr.fill (); }
                argb(cr,grid); cr.set_line_width(1/zoom); cr.rectangle(x,y,cw,rh); cr.stroke ();

                if (cell!=null && cell.raw!="") {
                    var v=formula.evaluate(r,c); int align=f!=null?f.align:0;
                    if (align==0) align=v.kind==SheetValueKind.NUMBER?3:v.kind==SheetValueKind.ERROR||v.kind==SheetValueKind.BOOLEAN?2:1;
                    label(cr,display(v,f),x,y,cw,rh,v.kind==SheetValueKind.ERROR?0xd64545:cell_ink(f,ink),align,f);
                }
                x+=cw;
            }
            y+=rh;
        }
        // Draw explicit edges after all fills and gridlines, so adjacent cells do not cover them.
        y=26;
        for(int r=r0;r<rend;r++){
            double rh=document.row_height(r),x=54;
            for(int c=c0;c<cend;c++){
                double cw=document.column_width(c);var cell=document.cell(r,c);
                if(cell!=null)draw_borders(cr,cell.format,x,y,cw,rh,cell_ink(cell.format,ink));
                x+=cw;
            }
            y+=rh;
        }
        argb(cr,header); cr.rectangle(0,0,w,26); cr.rectangle(0,0,54,h); cr.fill ();
        double hx=54;
        for(int c=c0;c<cend;c++){
            double cw=document.column_width(c);
            if(c>=first_col&&c<=last_col){cr.set_source_rgba(a.red,a.green,a.blue,0.18);cr.rectangle(hx,0,cw,26);cr.fill();}
            argb(cr,grid);cr.rectangle(hx,0,cw,26);cr.stroke();label(cr,SheetDocument.column_name(c),hx,0,cw,26,ink,2);hx+=cw;
        }
        double hy=26;
        for(int r=r0;r<rend;r++){
            double rh=document.row_height(r);
            if(r>=first_row&&r<=last_row){cr.set_source_rgba(a.red,a.green,a.blue,0.18);cr.rectangle(0,hy,54,rh);cr.fill();}
            argb(cr,grid);cr.rectangle(0,hy,54,rh);cr.stroke();label(cr,(r+1).to_string(),0,hy,54,rh,ink,2);hy+=rh;
        }
        cr.save (); cr.rectangle(54,26,double.max(0,w-54),double.max(0,h-26)); cr.clip ();
        double sx=view_x(first_col),sy=view_y(first_row),sw=view_x(last_col+1)-sx,sh=view_y(last_row+1)-sy;
        cr.set_source_rgb(a.red,a.green,a.blue);cr.set_line_width(2/zoom);cr.rectangle(sx,sy,sw,sh);cr.stroke();
        if(last_row<SheetDocument.MAX_ROWS-1&&last_col<SheetDocument.MAX_COLS-1){cr.rectangle(sx+sw-3,sy+sh-3,6,6);cr.fill();}
        if(drag_mode==3&&moved){double fx=view_x(fill_c1),fy=view_y(fill_r1);cr.set_source_rgba(a.red,a.green,a.blue,0.8);cr.set_dash({4,3},0);cr.rectangle(fx,fy,view_x(fill_c2+1)-fx,view_y(fill_r2+1)-fy);cr.stroke();cr.set_dash({},0);}
        cr.restore();
        if(resizing){cr.set_source_rgb(a.red,a.green,a.blue);cr.set_line_width(1/zoom);if(drag_mode==1){double edge=view_x(resize_index)+preview_size;cr.move_to(edge,0);cr.line_to(edge,h);}else{double edge=view_y(resize_index)+preview_size;cr.move_to(0,edge);cr.line_to(w,edge);}cr.stroke();}
    }
}
}
