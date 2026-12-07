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
    // Visible axis slots contain document indices and device-independent positions.
    private int[] view_rows={};
    private int[] view_cols={};
    private double[] row_y={};
    private double[] col_x={};
    private int scroll_row;
    private int scroll_col;
    private int pinned_rows;
    private int pinned_cols;
    private int effective_frozen_rows;
    private int effective_frozen_cols;
    private double freeze_y=26;
    private double freeze_x=54;
    public int selected_chart=-1;
    private int chart_drag=-1;
    private int chart_preview_row;
    private int chart_preview_col;
    private int chart_preview_width;
    private int chart_preview_height;
    private double chart_grab_x;
    private double chart_grab_y;
    public signal void selection_changed ();
    public signal void edit_requested (string? initial);
    public signal void command (string name);
    // 0 = cells, 1 = columns, 2 = rows, 3 = worksheet corner, 4 = chart.
    public signal void context_requested (double x, double y, int region);
    public SheetsGrid (SheetDocument doc) {
        document = doc; formula = new SheetsFormula (doc);selected_chart=-1;chart_drag=-1;
        focusable = true; hexpand = true; vexpand = true;
        set_draw_func ((a,cr,w,h) => draw_sheet (cr,w,h));
        horizontal.value_changed.connect (() => queue_draw ());
        vertical.value_changed.connect (() => queue_draw ());
        var click = new Gtk.GestureClick (); click.button = Gdk.BUTTON_PRIMARY;
        click.pressed.connect ((n,x,y) => {
            grab_focus ();
            int chart=chart_at_point(x,y);
            if(chart>=0){selected_chart=chart;queue_draw();if(n==2)command("chart-edit");return;}
            selected_chart=-1;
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
            drag_x=x;drag_y=y;moved=false;resizing=false;drag_mode=0;chart_drag=-1;
            int ci=chart_at_point(x,y);var chart=document.chart_at(ci);
            if(chart!=null){
                chart_drag=ci;selected_chart=ci;
                chart_preview_row=chart.row;chart_preview_col=chart.col;
                chart_preview_width=chart.width;chart_preview_height=chart.height;
                double cx=view_x(chart.col),cy=view_y(chart.row);
                chart_grab_x=x/zoom-cx;chart_grab_y=y/zoom-cy;
                drag_mode=chart_grab_x>=chart.width-12&&chart_grab_y>=chart.height-12?8:7;
                queue_draw();return;
            }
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
            if(drag_mode==7||drag_mode==8){
                var chart=document.chart_at(chart_drag);if(chart==null)return;
                if(drag_mode==7){
                    double x=drag_x+dx-chart_grab_x*zoom,y=drag_y+dy-chart_grab_y*zoom;
                    chart_preview_col=col_at(double.max(54*zoom,x));
                    chart_preview_row=row_at(double.max(26*zoom,y));
                }else{
                    chart_preview_width=(chart.width+(int)Math.round(dx/zoom)).clamp(240,1600);
                    chart_preview_height=(chart.height+(int)Math.round(dy/zoom)).clamp(180,1200);
                }
                queue_draw();return;
            }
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
            if((drag_mode==7||drag_mode==8)&&moved){
                var chart=document.chart_at(chart_drag);
                if(chart!=null)document.update_chart(chart_drag,chart.with_layout(chart_preview_row,chart_preview_col,chart_preview_width,chart_preview_height));
            }else if(resizing){resizing=false;document.set_size(drag_mode==1,resize_index,preview_size);}
            else if(drag_mode==3&&moved){
                if(document.fill(source_r1,source_c1,source_r2,source_c2,fill_r1,fill_c1,fill_r2,fill_c2)){
                    select_range(fill_r1,fill_c1,fill_r2,fill_c2);
                }
            }
            drag_mode=0;chart_drag=-1;moved=false;queue_draw();
        });
        drag.cancel.connect(()=>{resizing=false;drag_mode=0;chart_drag=-1;moved=false;queue_draw();});
        add_controller (drag);
        click.group(drag);
        var secondary = new Gtk.GestureClick (); secondary.button = Gdk.BUTTON_SECONDARY;
        secondary.pressed.connect ((n,x,y) => {
            grab_focus ();
            int ci=chart_at_point(x,y);
            if(ci>=0){selected_chart=ci;queue_draw();context_requested(x,y,4);return;}
            selected_chart=-1;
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
        scroll.scroll.connect ((dx,dy) => {
            layout_view();horizontal.value=double.max(effective_frozen_cols,horizontal.value+dx*3);
            if(dy!=0){
                int start=int.max(effective_frozen_rows,(int)vertical.value);
                int dir=dy<0?-1:1,steps=int.max(1,(int)Math.ceil(Math.fabs(dy)*3));
                for(int i=0;i<steps;i++)start=document.next_visible_row(int.max(effective_frozen_rows,start+dir),dir);
                vertical.value=int.max(effective_frozen_rows,start);
            }
            return true;
        }); add_controller (scroll);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k,code,mods) => {
            bool shift = (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
            if(selected_chart>=0){
                if(k==Gdk.Key.Delete||k==Gdk.Key.BackSpace){command("chart-delete");return true;}
                if(k==Gdk.Key.Escape){selected_chart=-1;queue_draw();return true;}
                if(k==Gdk.Key.F2||k==Gdk.Key.Return){command("chart-edit");return true;}
                if(k==Gdk.Key.Menu||(shift&&k==Gdk.Key.F10)){
                    var chart=document.chart_at(selected_chart);if(chart!=null){
                        layout_view();context_requested(double.max(55,double.min(get_width()-1,view_x(chart.col)*zoom+20)),double.max(27,double.min(get_height()-1,view_y(chart.row)*zoom+20)),4);return true;
                    }
                }
            }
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
            case Gdk.Key.Up: select (document.next_visible_row(row-1,-1),column,shift); break;
            case Gdk.Key.Down: case Gdk.Key.Return: select (document.next_visible_row(row+1,1),column,shift); break;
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
        drag_mode=0;resizing=false;moved=false;horizontal.value=sx;vertical.value=sy;refresh_layout ();
    }
    // Use visible indices for hit testing, painting, selection, and editor placement.
    // Very large freezes are visually clipped to leave at least one scrollable cell.
    private void layout_view(){
        double w=get_width()/zoom,h=get_height()/zoom;
        view_rows={};view_cols={};row_y={};col_x={};
        freeze_y=26;freeze_x=54;pinned_rows=0;pinned_cols=0;
        int fr=document.frozen_rows,fc=document.frozen_cols;
        effective_frozen_rows=fr;effective_frozen_cols=fc;
        for(int r=0;r<fr;r++){
            int rh=document.visible_row_height(r);if(rh==0)continue;
            if(freeze_y+rh>h-16){effective_frozen_rows=r;break;}
            view_rows+=r;row_y+=freeze_y;freeze_y+=rh;pinned_rows++;
        }
        for(int col=0;col<fc;col++){
            int cw=document.column_width(col);if(freeze_x+cw>w-24){effective_frozen_cols=col;break;}
            view_cols+=col;col_x+=freeze_x;freeze_x+=cw;pinned_cols++;
        }
        scroll_row=document.next_visible_row(int.max(effective_frozen_rows,(int)vertical.value),1);
        if(scroll_row<effective_frozen_rows)scroll_row=effective_frozen_rows;
        scroll_col=int.max(effective_frozen_cols,(int)horizontal.value);
        double y=freeze_y,x=freeze_x;
        for(int r=scroll_row;r<SheetDocument.MAX_ROWS&&y<h;r++){
            int rh=document.visible_row_height(r);if(rh==0)continue;
            view_rows+=r;row_y+=y;y+=rh;
        }
        for(int col=scroll_col;col<SheetDocument.MAX_COLS&&x<w;col++){
            view_cols+=col;col_x+=x;x+=document.column_width(col);
        }
    }
    public void refresh_layout(){
        if(document.chart_at(selected_chart)==null)selected_chart=-1;
        if(document.row_hidden(row))row=document.next_visible_row(row,1);
        if(document.row_hidden(anchor_row))anchor_row=document.next_visible_row(anchor_row,1);
        layout_view();queue_draw();
    }
    public void reset_scroll(){
        layout_view();horizontal.value=effective_frozen_cols;vertical.value=effective_frozen_rows;
        refresh_layout();
    }
    public void select(int r,int c,bool extend=false){
        selected_chart=-1;
        row=document.next_visible_row(r.clamp(0,SheetDocument.MAX_ROWS-1),r<row?-1:1);
        column=c.clamp(0,SheetDocument.MAX_COLS-1);
        if(!extend){anchor_row=row;anchor_col=column;}
        layout_view();
        if(row>=effective_frozen_rows){
            bool found=false;foreach(int i in view_rows)if(i==row){found=true;break;}
            if(!found)vertical.value=row;
        }
        if(column>=effective_frozen_cols){
            bool found=false;foreach(int i in view_cols)if(i==column){found=true;break;}
            if(!found)horizontal.value=column;
        }
        selection_changed();queue_draw();
    }
    public void focus_chart(int index){
        var chart=document.chart_at(index);if(chart==null)return;
        select(chart.row,chart.col);selected_chart=index;queue_draw();grab_focus();
    }
    private int chart_at_point(double x,double y){
        if(x<54*zoom||y<26*zoom)return -1;
        layout_view();x/=zoom;y/=zoom;
        for(int i=document.chart_count-1;i>=0;i--){
            var chart=document.chart_at(i);if(chart==null||document.row_hidden(chart.row))continue;
            double cx=view_x(chart.col),cy=view_y(chart.row);
            double min_x=chart.col<effective_frozen_cols?54:freeze_x;
            double min_y=chart.row<effective_frozen_rows?26:freeze_y;
            if(x>=double.max(cx,min_x)&&y>=double.max(cy,min_y)&&x<cx+chart.width&&y<cy+chart.height)return i;
        }
        return -1;
    }
    private void paint_charts(Cairo.Context cr,double w,double h,Gdk.RGBA accent){
        for(int i=0;i<document.chart_count;i++){
            var chart=document.chart_at(i);if(chart==null)continue;
            bool preview=i==chart_drag&&moved&&(drag_mode==7||drag_mode==8);
            int r=preview?chart_preview_row:chart.row,c=preview?chart_preview_col:chart.col;
            int cw=preview?chart_preview_width:chart.width,ch=preview?chart_preview_height:chart.height;
            if(document.row_hidden(r))continue;
            double x=view_x(c),y=view_y(r);
            double min_x=c<effective_frozen_cols?54:freeze_x,min_y=r<effective_frozen_rows?26:freeze_y;
            if(x>=w||y>=h||x+cw<=min_x||y+ch<=min_y)continue;
            cr.save();cr.rectangle(min_x,min_y,double.max(0,w-min_x),double.max(0,h-min_y));cr.clip();
            cr.translate(x,y);
            var data=chart.data_for(document);
            if(data!=null){
                var renderer=new SheetChartRenderer(data);renderer.kind=chart.kind;renderer.chart_title=chart.title;renderer.draw(cr,cw,ch);
            }else{
                argb(cr,0xffffff);cr.rectangle(0,0,cw,ch);cr.fill();
                label(cr,"No numerical data in the chart range",0,0,cw,ch,0x26262b,2);
            }
            if(i==selected_chart){
                cr.set_source_rgb(accent.red,accent.green,accent.blue);cr.set_line_width(2/zoom);
                cr.rectangle(0,0,cw,ch);cr.stroke();cr.rectangle(cw-9,ch-9,9,9);cr.fill();
            }else{
                argb(cr,0x9a9ea9);cr.set_line_width(1/zoom);cr.rectangle(0,0,cw,ch);cr.stroke();
            }
            cr.restore();
        }
    }
    private double view_x(int c){
        if(c<effective_frozen_cols)return 54+document.column_offset(0,c);
        return freeze_x+document.column_offset(scroll_col,c);
    }
    private double view_y(int r){
        if(r<effective_frozen_rows)return 26+document.visible_row_offset(0,r);
        return freeze_y+document.visible_row_offset(scroll_row,r);
    }
    private int col_at(double x){
        layout_view();double p=x/zoom;
        for(int i=0;i<view_cols.length;i++)if(p<col_x[i]+document.column_width(view_cols[i]))return view_cols[i];
        return view_cols.length>0?view_cols[view_cols.length-1]:scroll_col;
    }
    private int row_at(double y){
        layout_view();double p=y/zoom;
        for(int i=0;i<view_rows.length;i++)if(p<row_y[i]+document.visible_row_height(view_rows[i]))return view_rows[i];
        return view_rows.length>0?view_rows[view_rows.length-1]:scroll_row;
    }
    private int boundary_at(double x,double y,bool col){
        if(col?(y>=26*zoom||x<54*zoom):(x>=54*zoom||y<26*zoom))return -1;
        layout_view();double p=(col?x:y)/zoom;
        if(col){
            for(int i=0;i<view_cols.length;i++)
                if(Math.fabs(p-col_x[i]-document.column_width(view_cols[i]))<=5/zoom)return view_cols[i];
        }else{
            for(int i=0;i<view_rows.length;i++)
                if(Math.fabs(p-row_y[i]-document.visible_row_height(view_rows[i]))<=5/zoom)return view_rows[i];
        }
        return -1;
    }
    private bool on_handle(double x,double y){
        if(last_row==SheetDocument.MAX_ROWS-1||last_col==SheetDocument.MAX_COLS-1)return false;
        layout_view();
        bool rv=false,cv=false;foreach(int r in view_rows)if(r==last_row)rv=true;foreach(int c in view_cols)if(c==last_col)cv=true;
        if(!rv||!cv)return false;
        double hx=(view_x(last_col)+document.column_width(last_col))*zoom;
        double hy=(view_y(last_row)+document.visible_row_height(last_row))*zoom;
        return x>=54*zoom&&y>=26*zoom&&Math.fabs(x-hx)<=6&&Math.fabs(y-hy)<=6;
    }
    public void select_range(int r1,int c1,int r2,int c2){
        selected_chart=-1;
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
        layout_view();
        x=(int)(view_x(column)*zoom);y=(int)(view_y(row)*zoom);
        w=(int)(document.column_width(column)*zoom);h=(int)(document.visible_row_height(row)*zoom);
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
    private void selection_outline(Cairo.Context cr,int r1,int c1,int r2,int c2){
        for(int ri=0;ri<view_rows.length;ri++){
            int r=view_rows[ri];if(r<r1||r>r2)continue;
            double y=row_y[ri],rh=document.visible_row_height(r);
            for(int ci=0;ci<view_cols.length;ci++){
                int c=view_cols[ci];if(c<c1||c>c2)continue;
                double x=col_x[ci],cw=document.column_width(c);
                bool top=ri==0||view_rows[ri-1]<r1||ri==pinned_rows;
                bool bottom=ri==view_rows.length-1||view_rows[ri+1]>r2||ri+1==pinned_rows;
                bool left=ci==0||view_cols[ci-1]<c1||ci==pinned_cols;
                bool right=ci==view_cols.length-1||view_cols[ci+1]>c2||ci+1==pinned_cols;
                if(top){cr.move_to(x,y);cr.line_to(x+cw,y);}
                if(bottom){cr.move_to(x,y+rh);cr.line_to(x+cw,y+rh);}
                if(left){cr.move_to(x,y);cr.line_to(x,y+rh);}
                if(right){cr.move_to(x+cw,y);cr.line_to(x+cw,y+rh);}
            }
        }
        cr.stroke();
    }
    private void draw_sheet (Cairo.Context cr,int width,int height) {
        Crimson.Mode mode; string accent; Crimson.Theme.from_settings (out mode,out accent);
        bool dark = get_settings ().gtk_application_prefer_dark_theme;
        uint paper = dark?0x1e1f24:0xffffff, grid = dark?0x35373f:0xdadce2, ink = dark?0xe8e8ec:0x1b1b1f, header = dark?0x292a30:0xf0f1f4;
        Gdk.RGBA a = Gdk.RGBA (); a.parse (accent);
        double w=width/zoom,h=height/zoom;
        layout_view();
        int nr=int.max(1,view_rows.length-pinned_rows),nc=int.max(1,view_cols.length-pinned_cols);
        // Adjustment values remain document indices; hidden rows are skipped by the viewport.
        if(vertical.page_size!=nr){vertical.upper=SheetDocument.MAX_ROWS+nr-1;vertical.page_size=nr;}
        if(horizontal.page_size!=nc){horizontal.upper=SheetDocument.MAX_COLS+nc-1;horizontal.page_size=nc;}
        cr.scale(zoom,zoom);argb(cr,paper);cr.paint();
        for(int ri=0;ri<view_rows.length;ri++){
            int r=view_rows[ri];double y=row_y[ri],rh=document.visible_row_height(r);
            for(int ci=0;ci<view_cols.length;ci++){
                int c=view_cols[ci];double x=col_x[ci],cw=document.column_width(c);
                var cell=document.cell(r,c);var f=cell!=null?cell.format:null;
                if(f!=null&&f.fill!=0){argb(cr,f.fill);cr.rectangle(x,y,cw,rh);cr.fill();}
                if(r>=first_row&&r<=last_row&&c>=first_col&&c<=last_col){cr.set_source_rgba(a.red,a.green,a.blue,0.12);cr.rectangle(x,y,cw,rh);cr.fill();}
                argb(cr,grid);cr.set_line_width(1/zoom);cr.rectangle(x,y,cw,rh);cr.stroke();
                if(cell!=null&&cell.raw!=""){
                    var v=formula.evaluate(r,c);int align=f!=null?f.align:0;
                    if(align==0)align=v.kind==SheetValueKind.NUMBER?3:v.kind==SheetValueKind.ERROR||v.kind==SheetValueKind.BOOLEAN?2:1;
                    label(cr,display(v,f),x,y,cw,rh,v.kind==SheetValueKind.ERROR?0xd64545:cell_ink(f,ink),align,f);
                }
            }
        }
        // All cell fills precede explicit borders.
        for(int ri=0;ri<view_rows.length;ri++){
            int r=view_rows[ri];double y=row_y[ri],rh=document.visible_row_height(r);
            for(int ci=0;ci<view_cols.length;ci++){
                int c=view_cols[ci];double x=col_x[ci],cw=document.column_width(c);
                var cell=document.cell(r,c);
                if(cell!=null)draw_borders(cr,cell.format,x,y,cw,rh,cell_ink(cell.format,ink));
            }
        }
        argb(cr,header);cr.rectangle(0,0,w,26);cr.rectangle(0,0,54,h);cr.fill();
        for(int ci=0;ci<view_cols.length;ci++){
            int c=view_cols[ci];double x=col_x[ci],cw=document.column_width(c);
            if(c>=first_col&&c<=last_col){cr.set_source_rgba(a.red,a.green,a.blue,0.18);cr.rectangle(x,0,cw,26);cr.fill();}
            argb(cr,grid);cr.rectangle(x,0,cw,26);cr.stroke();label(cr,SheetDocument.column_name(c),x,0,cw,26,ink,2);
        }
        for(int ri=0;ri<view_rows.length;ri++){
            int r=view_rows[ri];double y=row_y[ri],rh=document.visible_row_height(r);
            if(r>=first_row&&r<=last_row){cr.set_source_rgba(a.red,a.green,a.blue,0.18);cr.rectangle(0,y,54,rh);cr.fill();}
            argb(cr,grid);cr.rectangle(0,y,54,rh);cr.stroke();label(cr,(r+1).to_string(),0,y,54,rh,ink,2);
        }
        // Paint the selection independently in each visible pane, avoiding a rectangle
        // across the omitted scrolled rows/columns.
        cr.save();cr.rectangle(54,26,double.max(0,w-54),double.max(0,h-26));cr.clip();
        cr.set_source_rgb(a.red,a.green,a.blue);cr.set_line_width(2/zoom);
        selection_outline(cr,first_row,first_col,last_row,last_col);
        if(last_row<SheetDocument.MAX_ROWS-1&&last_col<SheetDocument.MAX_COLS-1){
            for(int ri=0;ri<view_rows.length;ri++)if(view_rows[ri]==last_row)
                for(int ci=0;ci<view_cols.length;ci++)if(view_cols[ci]==last_col){
                    cr.rectangle(col_x[ci]+document.column_width(last_col)-3,row_y[ri]+document.visible_row_height(last_row)-3,6,6);cr.fill();
                }
        }
        if(drag_mode==3&&moved){
            cr.set_source_rgba(a.red,a.green,a.blue,0.8);cr.set_dash({4,3},0);
            selection_outline(cr,fill_r1,fill_c1,fill_r2,fill_c2);cr.set_dash({},0);
        }
        cr.restore();
        paint_charts(cr,w,h,a);
        // Freeze separators sit above both the header and grid layers.
        argb(cr,ink);cr.set_line_width(2/zoom);
        if(pinned_cols>0){cr.move_to(freeze_x,0);cr.line_to(freeze_x,h);cr.stroke();}
        if(pinned_rows>0){cr.move_to(0,freeze_y);cr.line_to(w,freeze_y);cr.stroke();}
        if(resizing){cr.set_source_rgb(a.red,a.green,a.blue);cr.set_line_width(1/zoom);if(drag_mode==1){double edge=view_x(resize_index)+preview_size;cr.move_to(edge,0);cr.line_to(edge,h);}else{double edge=view_y(resize_index)+preview_size;cr.move_to(0,edge);cr.line_to(w,edge);}cr.stroke();}
    }
}
}
