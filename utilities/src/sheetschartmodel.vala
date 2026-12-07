// SPDX-License-Identifier: GPL-3.0-or-later
// Snapshot chart data, independent of GTK and file formats.
namespace Utility {
public enum SheetChartKind { COLUMN, BAR, LINE, PIE }
// A worksheet chart is an anchored object referencing cells, not a raster image.
public class SheetEmbeddedChart : Object {
    public int r1 { get; private set; }
    public int c1 { get; private set; }
    public int r2 { get; private set; }
    public int c2 { get; private set; }
    public int row { get; private set; }
    public int col { get; private set; }
    public int width { get; private set; }
    public int height { get; private set; }
    public SheetChartKind kind { get; private set; }
    public string title { get; private set; }
    public SheetEmbeddedChart(int r1,int c1,int r2,int c2,int row,int col,SheetChartKind kind,string title,int width=480,int height=300){
        this.r1=r1;this.c1=c1;this.r2=r2;this.c2=c2;
        this.row=row.clamp(0,SheetDocument.MAX_ROWS-1);this.col=col.clamp(0,SheetDocument.MAX_COLS-1);
        this.kind=kind;this.title=title;this.width=width.clamp(240,1600);this.height=height.clamp(180,1200);
    }
    public bool valid(){return SheetDocument.valid(r1,c1)&&SheetDocument.valid(r2,c2)&&r1<=r2&&c1<=c2&&(int)kind>=0&&(int)kind<4;}
    public SheetEmbeddedChart with_layout(int row,int col,int width,int height){
        return new SheetEmbeddedChart(r1,c1,r2,c2,row,col,kind,title,width,height);
    }
    public SheetEmbeddedChart with_style(SheetChartKind kind,string title){
        return new SheetEmbeddedChart(r1,c1,r2,c2,row,col,kind,title,width,height);
    }
    private uint64 cached_revision;
    private weak SheetDocument? cached_doc;
    private SheetChartData? cached;
    private bool ready;
    public SheetChartData? data_for(SheetDocument doc){
        if(!ready||cached_doc!=doc||cached_revision!=doc.revision){
            cached=SheetChartData.from_range(doc,r1,c1,r2,c2);cached_doc=doc;cached_revision=doc.revision;ready=true;
        }
        return cached;
    }
}

public class SheetChartSeries : Object {
    public string name;
    public double[] values;
    public int source_col;
    public SheetChartSeries(string name,int count){this.name=name;values=new double[count];}
}
public class SheetChartData : Object {
    public string[] categories={};
    public GenericArray<SheetChartSeries> series=new GenericArray<SheetChartSeries>();
    public bool truncated;
    public int header_row=-1;
    public int category_col=-1;
    public int first_data_row;
    public int last_data_row;
    public const int MAX_CHART_ROWS=2001;
    // The legacy single-cell action discovers the adjacent populated block.
    public static void region(SheetDocument doc,int row,int col,out int r1,out int c1,out int r2,out int c2){
        r1=row;c1=col;r2=row;c2=col;
        if(doc.raw(row,col)==""){
            r1=0;c1=0;r2=int.max(0,doc.used_rows-1);c2=int.max(0,doc.used_cols-1);return;
        }
        int last_row=int.max(row,doc.used_rows-1),last_col=int.max(col,doc.used_cols-1);
        bool grow=true;
        while(grow){
            grow=false;
            int ca=int.max(0,c1-1),cb=int.min(last_col,c2+1);
            if(r1>0&&any(doc,r1-1,ca,r1-1,cb)){r1--;grow=true;}
            if(r2<last_row&&any(doc,r2+1,ca,r2+1,cb)){r2++;grow=true;}
            int ra=int.max(0,r1-1),rb=int.min(last_row,r2+1);
            if(c1>0&&any(doc,ra,c1-1,rb,c1-1)){c1--;grow=true;}
            if(c2<last_col&&any(doc,ra,c2+1,rb,c2+1)){c2++;grow=true;}
            // Avoid an unbounded region scan; extraction has the same row limit.
            if(r2-r1+1>MAX_CHART_ROWS)break;
        }
    }
    private static bool any(SheetDocument doc,int r1,int c1,int r2,int c2){
        for(int r=r1;r<=r2;r++)for(int c=c1;c<=c2;c++)if(doc.raw(r,c)!="")return true;
        return false;
    }
    private static bool number(SheetValue v){
        return v.kind==SheetValueKind.NUMBER&&!v.number.is_nan()&&v.number.is_infinity()==0;
    }
    public static SheetChartData? from_range(SheetDocument doc,int r1,int c1,int r2,int c2){
        if(!SheetDocument.valid(r1,c1)||!SheetDocument.valid(r2,c2)||r2<r1||c2<c1)return null;
        var d=new SheetChartData();
        int limit=int.min(MAX_CHART_ROWS,1000000/(c2-c1+1));
        d.truncated=r2-r1+1>limit;r2=int.min(r2,r1+limit-1);
        var e=new SheetsFormula(doc);
        bool first_num=false,rest_num=false;
        for(int c=c1;c<=c2;c++)if(number(e.evaluate(r1,c)))first_num=true;
        if(!first_num)for(int r=r1+1;r<=r2&&!rest_num;r++)for(int c=c1;c<=c2;c++)if(number(e.evaluate(r,c))){rest_num=true;break;}
        bool header=!first_num&&rest_num;
        int start=header?r1+1:r1;
        bool cat_col=false;
        if(c2>c1)for(int r=start;r<=r2;r++){
            var v=e.evaluate(r,c1);
            if(v.kind==SheetValueKind.TEXT&&v.text!=""){cat_col=true;break;}
        }
        d.header_row=header?r1:-1;d.category_col=cat_col?c1:-1;d.first_data_row=start;d.last_data_row=r2;
        int count=r2-start+1;d.categories=new string[count];
        for(int i=0;i<count;i++)d.categories[i]=cat_col?e.evaluate(start+i,c1).display():(i+1).to_string();
        for(int c=c1+(cat_col?1:0);c<=c2;c++){
            string name=header?e.evaluate(r1,c).display():"";
            if(name=="")name="Series "+(d.series.length+1).to_string();
            var s=new SheetChartSeries(name,count);s.source_col=c;bool has_num=false;
            for(int i=0;i<count;i++){
                var v=e.evaluate(start+i,c);
                if(number(v)){s.values[i]=v.number;has_num=true;}
            }
            if(has_num)d.series.add(s);
        }
        return d.series.length>0?d:null;
    }
    // A pie uses the first series, ignoring negative values (legacy behavior).
    // Scale before summing to avoid overflow for very large values.
    public double[] pie_fractions(){
        double[] fractions=new double[categories.length];
        if(series.length==0)return fractions;
        double max=0;
        foreach(double n in series[0].values)max=double.max(max,n);
        if(max<=0)return fractions;
        double total=0;
        for(int i=0;i<fractions.length;i++){fractions[i]=double.max(0,series[0].values[i])/max;total+=fractions[i];}
        for(int i=0;i<fractions.length;i++)fractions[i]/=total;
        return fractions;
    }
}
public class SheetChartScale : Object {
    public double lo;
    public double hi;
    public double step;
    public double divisor=1;
    public int tick_count;
    public SheetChartScale(SheetChartData data){
        double min=0,max=0;
        foreach(var s in data.series)foreach(double n in s.values){min=double.min(min,n);max=double.max(max,n);}
        double magnitude=double.max(Math.fabs(min),Math.fabs(max));
        if(magnitude>1e150||(magnitude>0&&magnitude<1e-100))divisor=magnitude;
        min/=divisor;max/=divisor;
        if(min==max)max=1;
        double raw=(max-min)/6;
        double mag=Math.pow(10,Math.floor(Math.log10(raw)));
        double ratio=raw/mag;
        step=(ratio<1.5?1:ratio<3?2:ratio<7?5:10)*mag;
        lo=Math.floor(min/step)*step;hi=Math.ceil(max/step)*step;
        tick_count=(int)Math.round((hi-lo)/step)+1;
    }
    public double fraction(double value){return (value/divisor-lo)/(hi-lo);}
    public string tick_label(int index){
        double v=(lo+index*step)*divisor;
        if(v.is_infinity()!=0)return v<0?"−∞":"∞";
        return new SheetValue.numeric(v).display();
    }
}
}
