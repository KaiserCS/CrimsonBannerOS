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
    public signal void selection_changed ();
    public signal void edit_requested (string? initial);
    public signal void command (string name);
    public SheetsGrid (SheetDocument doc) {
        document = doc; formula = new SheetsFormula (doc);
        focusable = true; hexpand = true; vexpand = true;
        set_draw_func ((a,cr,w,h) => draw_sheet (cr,w,h));
        horizontal.value_changed.connect (() => queue_draw ());
        vertical.value_changed.connect (() => queue_draw ());
        var click = new Gtk.GestureClick (); click.button = Gdk.BUTTON_PRIMARY;
        click.pressed.connect ((n,x,y) => {
            grab_focus (); select_point (x,y,false);
            if (n == 2 && x >= 54*zoom && y >= 26*zoom) edit_requested (null);
        }); add_controller (click);
        var drag = new Gtk.GestureDrag (); drag.button = Gdk.BUTTON_PRIMARY;
        drag.drag_begin.connect ((x,y) => { drag_x = x; drag_y = y; });
        drag.drag_update.connect ((dx,dy) => { if (Math.fabs(dx)+Math.fabs(dy)>4) select_point (drag_x+dx,drag_y+dy,true); }); add_controller (drag);
        var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.BOTH_AXES);
        scroll.scroll.connect ((dx,dy) => { horizontal.value += dx*3; vertical.value += dy*3; return true; }); add_controller (scroll);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k,code,mods) => {
            bool shift = (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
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
        horizontal.value = sx; vertical.value = sy; queue_draw ();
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
    private void select_point (double x,double y,bool extend) {
        int c = (int) horizontal.value + (int) Math.floor ((x/zoom-54)/96);
        int r = (int) vertical.value + (int) Math.floor ((y/zoom-26)/24);
        select (r,c,extend);
    }
    public void cell_position (out int x,out int y,out int w,out int h) {
        x = (int)((54+(column-(int)horizontal.value)*96)*zoom);
        y = (int)((26+(row-(int)vertical.value)*24)*zoom);
        w = (int)(96*zoom); h = (int)(24*zoom);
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
    private string display (SheetValue v,SheetFormat? f) {
        if (v.kind != SheetValueKind.NUMBER || f==null) return v.display ();
        int d = f.decimals<0?2:f.decimals.clamp(0,10);
        switch (f.number_format) {
        case SheetNumberFormat.NUMBER: case SheetNumberFormat.THOUSANDS: return "%.*f".printf(d,v.number);
        case SheetNumberFormat.CURRENCY: return "$%.*f".printf(d,v.number);
        case SheetNumberFormat.PERCENT: return "%.*f%%".printf(f.decimals<0?0:d,v.number*100);
        default: return v.display ();
        }
    }
    private void draw_sheet (Cairo.Context cr,int width,int height) {
        Crimson.Mode mode; string accent; Crimson.Theme.from_settings (out mode,out accent);
        bool dark = get_settings ().gtk_application_prefer_dark_theme;
        uint paper = dark?0x1e1f24:0xffffff, grid = dark?0x35373f:0xdadce2, ink = dark?0xe8e8ec:0x1b1b1f, header = dark?0x292a30:0xf0f1f4;
        Gdk.RGBA a = Gdk.RGBA (); a.parse (accent);
        double w=width/zoom,h=height/zoom;
        int nr=int.max(1,(int)Math.floor((h-26)/24)), nc=int.max(1,(int)Math.floor((w-54)/96));
        if (vertical.page_size!=nr) vertical.page_size=nr;
        if (horizontal.page_size!=nc) horizontal.page_size=nc;
        int r0=(int)vertical.value,c0=(int)horizontal.value;
        cr.scale(zoom,zoom); argb(cr,paper); cr.paint ();
        for (int r=r0;r<int.min(SheetDocument.MAX_ROWS,r0+nr+1);r++) {
            double y=26+(r-r0)*24;
            for (int c=c0;c<int.min(SheetDocument.MAX_COLS,c0+nc+1);c++) {
                double x=54+(c-c0)*96; var cell=document.cell(r,c); var f=cell!=null?cell.format:null;
                if (f!=null && f.fill!=0) { argb(cr,f.fill); cr.rectangle(x,y,96,24); cr.fill (); }
                if (r>=first_row && r<=last_row && c>=first_col && c<=last_col) { cr.set_source_rgba(a.red,a.green,a.blue,0.12); cr.rectangle(x,y,96,24); cr.fill (); }
                argb(cr,grid); cr.set_line_width(1/zoom); cr.rectangle(x,y,96,24); cr.stroke ();
                if (f!=null && f.borders!=0) { argb(cr,ink); cr.rectangle(x,y,96,24); cr.stroke (); }
                if (cell!=null && cell.raw!="") {
                    var v=formula.evaluate(r,c); int align=f!=null?f.align:0;
                    if (align==0) align=v.kind==SheetValueKind.NUMBER?3:v.kind==SheetValueKind.ERROR||v.kind==SheetValueKind.BOOLEAN?2:1;
                    label(cr,display(v,f),x,y,96,24,v.kind==SheetValueKind.ERROR?0xd64545:f!=null&&f.color!=0?f.color:ink,align,f);
                }
            }
        }
        argb(cr,header); cr.rectangle(0,0,w,26); cr.rectangle(0,0,54,h); cr.fill ();
        for (int c=c0;c<int.min(SheetDocument.MAX_COLS,c0+nc+1);c++) {
            double x=54+(c-c0)*96; argb(cr,grid); cr.rectangle(x,0,96,26); cr.stroke (); label(cr,SheetDocument.column_name(c),x,0,96,26,ink,2);
        }
        for (int r=r0;r<int.min(SheetDocument.MAX_ROWS,r0+nr+1);r++) {
            double y=26+(r-r0)*24; argb(cr,grid); cr.rectangle(0,y,54,24); cr.stroke (); label(cr,(r+1).to_string(),0,y,54,24,ink,2);
        }
        cr.save (); cr.rectangle(54,26,double.max(0,w-54),double.max(0,h-26)); cr.clip ();
        double sx=54+(first_col-c0)*96,sy=26+(first_row-r0)*24,sw=(last_col-first_col+1)*96,sh=(last_row-first_row+1)*24;
        cr.set_source_rgb(a.red,a.green,a.blue); cr.set_line_width(2/zoom); cr.rectangle(sx,sy,sw,sh); cr.stroke (); cr.rectangle(sx+sw-3,sy+sh-3,6,6); cr.fill (); cr.restore ();
    }
}
}
