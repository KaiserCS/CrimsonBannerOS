// SPDX-License-Identifier: GPL-3.0-or-later
// Native chart preview and 2x PNG export, using the same renderer.
namespace Utility {
private class SheetChartLegend : Object {
    public string text;
    public uint colour;
    public double width;
    public int row;
    public double x;
    public SheetChartLegend(string text,uint colour,double width,int row,double x){
        this.text=text;this.colour=colour;this.width=width;this.row=row;this.x=x;
    }
}
public class SheetChartRenderer : Object {
    private uint[] palette={0x4e79a7,0xf28e2b,0xe15759,0x76b7b2,0x59a14f,0xedc948,0xb07aa1,0xff9da7,0x9c755f,0xbab0ac};
    private const uint PAPER=0xffffff;
    private const uint INK=0x26262b;
    private const uint SOFT=0x777b86;
    private const uint GRID=0xe3e5ea;
    private const uint AXIS=0x9a9ea9;
    public SheetChartData data;
    public SheetChartKind kind=SheetChartKind.COLUMN;
    public string chart_title="";
    public SheetChartRenderer(SheetChartData data){this.data=data;}
    private void rgb(Cairo.Context cr,uint colour){
        cr.set_source_rgb(((colour>>16)&255)/255.0,((colour>>8)&255)/255.0,(colour&255)/255.0);
    }
    private void rect(Cairo.Context cr,uint colour,double x,double y,double w,double h){
        if(w<=0||h<=0)return;
        rgb(cr,colour);cr.rectangle(x,y,w,h);cr.fill();
    }
    private void line(Cairo.Context cr,uint colour,double x,double y,double x2,double y2,double width=1){
        rgb(cr,colour);cr.set_line_width(width);cr.move_to(x,y);cr.line_to(x2,y2);cr.stroke();
    }
    private Pango.Layout layout(Cairo.Context cr,string s,double size,bool bold=false,double max_width=0){
        var p=Pango.cairo_create_layout(cr);
        var fd=new Pango.FontDescription();fd.set_family("Sans");fd.set_absolute_size(size*Pango.SCALE);
        if(bold)fd.set_weight(Pango.Weight.BOLD);p.set_font_description(fd);
        p.set_text(s,-1);p.set_single_paragraph_mode(true);
        if(max_width>0){int tw,th;p.get_pixel_size(out tw,out th);if(tw>max_width){p.set_width((int)(max_width*Pango.SCALE));p.set_ellipsize(Pango.EllipsizeMode.END);}}
        return p;
    }
    private int measure(Cairo.Context cr,string s,double size){
        var p=layout(cr,s,size);int w,h;p.get_pixel_size(out w,out h);return w;
    }
    private void label(Cairo.Context cr,string s,double x,double y,double size,uint colour,int align=0,bool bold=false,double max_width=0){
        var p=layout(cr,s,size,bold,max_width);int w,h;p.get_pixel_size(out w,out h);
        rgb(cr,colour);cr.move_to(x-(align==1?w/2.0:align==2?w:0),y-h/2.0);Pango.cairo_show_layout(cr,p);
    }
    // The chart itself is a white document surface in either desktop theme, like legacy Sheets.
    public void draw(Cairo.Context cr,double w,double h){
        rect(cr,PAPER,0,0,w,h);
        if(w<120||h<120||data.series.length==0||data.categories.length==0)return;
        cr.save();cr.rectangle(0,0,w,h);cr.clip();
        double top=16;
        if(chart_title!=""){label(cr,chart_title,w/2,24,17,INK,1,true,w-32);top=44;}
        bool pie=kind==SheetChartKind.PIE;
        double legend_h=0;
        if(pie||data.series.length>1)legend_h=legend(cr,w,h,top,pie);
        double bottom=h-legend_h-10;
        if(pie)draw_pie(cr,20,top,w-40,bottom-top);
        else draw_axes(cr,w,top,bottom);
        cr.restore();
    }
    private double legend(Cairo.Context cr,double w,double h,double top,bool pie){
        var entries=new GenericArray<SheetChartLegend>();
        double[] totals={};
        double x=0;int row=0;
        int max_rows=int.max(1,int.min(5,(int)((h-top-110)/20)));
        int count=pie?data.categories.length:(int)data.series.length;
        for(int i=0;i<int.min(count,30);i++){
            string name=pie?data.categories[i]:data.series[i].name;
            double iw=double.min(w-40,measure(cr,name,12)+28);
            if(x+iw>w-32&&x>0){
                totals+=x;row++;x=0;
                if(row>=max_rows)break;
            }
            entries.add(new SheetChartLegend(name,palette[i%palette.length],iw,row,x));x+=iw;
        }
        if(row<max_rows&&x>0)totals+=x;
        double height=totals.length*20+8;
        foreach(var item in entries){
            if(item.row>=totals.length)continue;
            double lx=(w-totals[item.row])/2+item.x,y=h-height+12+item.row*20;
            rect(cr,item.colour,lx,y-6,12,12);
            label(cr,item.text,lx+17,y,12,INK,0,false,double.max(8,item.width-25));
        }
        return height;
    }
    private void draw_axes(Cairo.Context cr,double w,double top,double bottom){
        var scale=new SheetChartScale(data);
        bool horizontal=kind==SheetChartKind.BAR;
        double left=30,right=w-24,plot_top=top+6,plot_bottom=bottom-26;
        if(horizontal){
            int width=0;foreach(string s in data.categories)width=int.max(width,measure(cr,s,11));
            left=20+int.min(140,width+10);
        }else{
            int width=0;for(int i=0;i<scale.tick_count;i++)width=int.max(width,measure(cr,scale.tick_label(i),11));
            left=20+width+10;
        }
        double pw=right-left,ph=plot_bottom-plot_top;
        if(pw<40||ph<40)return;
        int n=data.categories.length,ns=(int)data.series.length;
        double slot=(horizontal?ph:pw)/n;
        double zero=horizontal?left+pw*scale.fraction(0):plot_bottom-ph*scale.fraction(0);
        for(int i=0;i<scale.tick_count;i++){
            double f=i*scale.step/(scale.hi-scale.lo);
            string s=scale.tick_label(i);
            if(horizontal){
                double x=left+pw*f;line(cr,GRID,x,plot_top,x,plot_bottom);
                label(cr,s,x,plot_bottom+12,11,SOFT,1,false,double.max(20,pw/(scale.tick_count-1)));
            }else{
                double y=plot_bottom-ph*f;line(cr,GRID,left,y,right,y);
                label(cr,s,left-6,y,11,SOFT,2);
            }
        }
        if(horizontal)line(cr,AXIS,zero,plot_top,zero,plot_bottom);
        else line(cr,AXIS,left,zero,right,zero);
        int every=int.max(1,(int)Math.ceil((horizontal?20.0:60.0)/slot));
        for(int i=0;i<n;i++){
            double center=(horizontal?plot_top:left)+slot*(i+0.5);
            if(i%every==0){
                if(horizontal)label(cr,data.categories[i],left-6,center,11,SOFT,2,false,left-20);
                else label(cr,data.categories[i],center,plot_bottom+13,11,SOFT,1,false,double.max(16,slot*every-6));
            }
        }
        cr.save();cr.rectangle(left,plot_top,pw,ph);cr.clip();
        if(kind==SheetChartKind.LINE){
            for(int s=0;s<ns;s++){
                rgb(cr,palette[s%palette.length]);cr.set_line_width(2.5);
                for(int i=0;i<n;i++){
                    double x=left+slot*(i+0.5),y=plot_bottom-ph*scale.fraction(data.series[s].values[i]);
                    if(i==0)cr.move_to(x,y);else cr.line_to(x,y);
                }
                cr.stroke();
                for(int i=0;i<n;i++){
                    double x=left+slot*(i+0.5),y=plot_bottom-ph*scale.fraction(data.series[s].values[i]);
                    cr.arc(x,y,3.5,0,2*Math.PI);cr.fill();
                }
            }
        }else{
            double group=slot*0.74,bar=group/ns,gap=double.min(2,bar*0.2);
            for(int i=0;i<n;i++)for(int s=0;s<ns;s++){
                double pos=(horizontal?plot_top:left)+slot*(i+0.5)-group/2+bar*s+gap/2;
                double v=data.series[s].values[i];
                if(horizontal){
                    double x=left+pw*scale.fraction(v);
                    rect(cr,palette[s%palette.length],double.min(zero,x),pos,Math.fabs(x-zero),bar-gap);
                }else{
                    double y=plot_bottom-ph*scale.fraction(v);
                    rect(cr,palette[s%palette.length],pos,double.min(zero,y),bar-gap,Math.fabs(y-zero));
                }
            }
        }
        cr.restore();
    }
    private void draw_pie(Cairo.Context cr,double x,double y,double w,double h){
        double[] shares=data.pie_fractions();double radius=double.min(w,h)/2-8;
        if(radius<20)return;
        double cx=x+w/2,cy=y+h/2,start=-Math.PI/2;
        bool any=false;
        for(int i=0;i<shares.length;i++){
            double share=shares[i];if(share<=0)continue;any=true;
            double end=start+share*2*Math.PI;
            if(share>=0.999999){cr.arc(cx,cy,radius,0,2*Math.PI);}
            else{cr.move_to(cx,cy);cr.arc(cx,cy,radius,start,end);cr.close_path();}
            rgb(cr,palette[i%palette.length]);cr.fill_preserve();rgb(cr,PAPER);cr.set_line_width(2);cr.stroke();
            if(share>=0.04){
                double mid=(start+end)/2;
                string percent="%.1f".printf(share*100);if(percent.has_suffix(".0"))percent=percent.substring(0,percent.length-2);
                label(cr,percent+"%",cx+radius*0.62*Math.cos(mid),cy+radius*0.62*Math.sin(mid),12,INK,1,true);
            }
            start=end;
        }
        if(!any)label(cr,"Pie charts need positive values.",cx,cy,13,SOFT,1,false,w-20);
    }
}
public class SheetChartWindow : Gtk.Window {
    private SheetChartRenderer renderer;
    private Gtk.DrawingArea area=new Gtk.DrawingArea();
    private Gtk.DropDown kind=choice({"Column","Bar","Line","Pie"},110);
    private Gtk.Entry title_entry=new Gtk.Entry();
    private Gtk.Label hint=new Gtk.Label("");
    private Gtk.Button save=new Gtk.Button.with_label("Save as PNG…");
    private Gtk.Button insert=new Gtk.Button.with_label("Insert chart");
    public signal void accepted(SheetChartKind kind,string title);
    public SheetChartWindow(Gtk.Window owner,SheetChartData data,SheetEmbeddedChart? existing=null){
        Object(application:owner.application,transient_for:owner,title:"Chart");
        set_default_size(760,520);set_size_request(620,320);destroy_with_parent=true;
        renderer=new SheetChartRenderer(data);
        if(existing!=null){renderer.kind=existing.kind;renderer.chart_title=existing.title;kind.selected=(uint)existing.kind;title_entry.text=existing.title;insert.label="Apply changes";}
        var root=new Gtk.Box(Gtk.Orientation.VERTICAL,8);
        root.margin_start=10;root.margin_end=10;root.margin_top=10;root.margin_bottom=10;
        var bar=new Gtk.Box(Gtk.Orientation.HORIZONTAL,8);bar.append(new Gtk.Label("Type"));bar.append(kind);
        title_entry.placeholder_text="Chart title";title_entry.hexpand=true;title_entry.width_chars=14;bar.append(title_entry);
        bar.append(save);insert.add_css_class("suggested-action");bar.append(insert);root.append(bar);
        insert.clicked.connect(()=>{accepted(renderer.kind,renderer.chart_title);close();});
        kind.notify["selected"].connect(()=>{if(kind.selected<4)renderer.kind=(SheetChartKind)kind.selected;update_hint();area.queue_draw();});
        title_entry.changed.connect(()=>{renderer.chart_title=title_entry.text;area.queue_draw();});
        hint.add_css_class("caption");hint.xalign=0;hint.wrap=true;root.append(hint);
        area.hexpand=true;area.vexpand=true;area.set_draw_func((a,cr,w,h)=>renderer.draw(cr,w,h));root.append(area);
        save.clicked.connect(()=>save_png.begin());child=root;update_hint();
    }
    private void update_hint(){
        string s=renderer.data.truncated?"Chart range limited to the first supported rows.":"";
        if(renderer.kind==SheetChartKind.PIE){
            if(s!="")s+=" ";
            s+="Pie uses the first series; negative values are ignored.";
        }
        hint.label=s;hint.visible=s!="";
    }
    private async void save_png(){
        save.sensitive=false;
        try{
            var d=new Gtk.FileDialog();d.title="Save chart";d.initial_name="Chart.png";
            var filters=new GLib.ListStore(typeof(Gtk.FileFilter));var png=new Gtk.FileFilter();png.name="PNG image";png.add_pattern("*.png");filters.append(png);d.filters=filters;
            var file=yield d.save(this,null);string? path=file.get_path();
            if(path==null)return;
            if(!path.down().has_suffix(".png"))path+=".png";
            int w=int.max(1,area.get_width()),h=int.max(1,area.get_height());
            var surface=new Cairo.ImageSurface(Cairo.Format.ARGB32,w*2,h*2);var cr=new Cairo.Context(surface);
            cr.scale(2,2);renderer.draw(cr,w,h);
            if(surface.write_to_png(path)!=Cairo.Status.SUCCESS)throw new IOError.FAILED("PNG export failed.");
        }catch(Error e){if(!(e is Gtk.DialogError.DISMISSED))Crimson.tell.begin(this,"Couldn't save chart",e.message);}
        finally{save.sensitive=true;}
    }
}
}
