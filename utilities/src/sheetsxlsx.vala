// SPDX-License-Identifier: GPL-3.0-or-later
// Single-worksheet Office Open XML exchange, matching the original Sheets document model.
namespace Utility {
private const string SHEET_NS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
private const string REL_NS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
private const string PKG_NS = "http://schemas.openxmlformats.org/package/2006/relationships";
private const string XML_HEAD = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>";
private class XlsxSharedFormula : Object {
    public int row;
    public int col;
    public string raw;
    public XlsxSharedFormula(int r,int c,string f){row=r;col=c;raw=f;}
}
private class XlsxCell : Object {
    public int row;
    public int col;
    public SheetCell cell;
    public XlsxCell (int r,int c,SheetCell v) { row=r;col=c;cell=v; }
}
public class SheetsXlsx : Object {
    private static string esc (string s) { return Markup.escape_text (s); }
    private static string attr (Xml.Node* n,string key) { return n==null?"":(wattr(n,key)??""); }
    private static string text_of (Xml.Node* n) { return n==null?"":n->get_content(); }
    private static string rich_text (Xml.Node* n) {
        if(n==null)return "";
        var b=new StringBuilder();
        for(Xml.Node* c=n->children;c!=null;c=c->next) {
            if(c->type!=Xml.ElementType.ELEMENT_NODE)continue;
            if(c->name=="t")b.append(text_of(c));
            else if(c->name=="r")b.append(text_of(wchild(c,"t")));
        }
        return b.str;
    }
    private static Xml.Doc* xml (HashTable<string,Bytes> files,string name) throws Error {
        var bytes=files.lookup(name);if(bytes==null)throw new SheetsFileError.INVALID ("Missing workbook part: "+name);
        string s=wbytes_text(bytes);
        if(s.contains("<!DOCTYPE")||s.contains("<!ENTITY"))throw new SheetsFileError.INVALID("XML declarations with external entities are not supported.");
        Xml.Doc* d=Xml.Parser.read_memory(s,s.length,null,null,Xml.ParserOption.NONET|Xml.ParserOption.NOERROR|Xml.ParserOption.NOWARNING);
        if(d==null)throw new SheetsFileError.INVALID("Invalid XML in "+name);
        return d;
    }
    private static string as_text(string s) {
        double n; return s.has_prefix("=")||s.has_prefix("'")||double.try_parse(s,out n)?"'"+s:s;
    }
    private static uint colour_value(owned string s){
        if(s.length==8)s=s.substring(2);uint value=0;
        return SheetDisplay.parse_hex(s,out value)?value:0;
    }
    private static uint[] theme_colours(HashTable<string,Bytes> files) throws Error {
        // Spreadsheet theme indices: light/dark, then six accents and two hyperlinks.
        uint[] theme={0xffffffffU,0xff000000U,0xffeeece1U,0xff1f497dU,0xff4f81bdU,0xffc0504dU,0xff9bbb59U,0xff8064a2U,0xff4bacc6U,0xfff79646U,0xff0000ffU,0xff800080U};
        if(!files.contains("xl/theme/theme1.xml"))return theme;
        Xml.Doc* d=xml(files,"xl/theme/theme1.xml");
        try{
            Xml.Node* scheme=wchild(wchild(d->get_root_element(),"themeElements"),"clrScheme");
            string[] names={"lt1","dk1","lt2","dk2","accent1","accent2","accent3","accent4","accent5","accent6","hlink","folHlink"};
            for(int i=0;i<names.length;i++){
                Xml.Node* entry=wchild(scheme,names[i]);
                string s=attr(wchild(entry,"srgbClr"),"val");
                if(s=="")s=attr(wchild(entry,"sysClr"),"lastClr");
                uint value=colour_value(s);if(value!=0)theme[i]=value;
            }
        }finally{delete d;}
        return theme;
    }
    private static uint[] indexed_colours(Xml.Node* root){
        uint[] colours={
            0x000000,0xffffff,0xff0000,0x00ff00,0x0000ff,0xffff00,0xff00ff,0x00ffff,
            0x000000,0xffffff,0xff0000,0x00ff00,0x0000ff,0xffff00,0xff00ff,0x00ffff,
            0x800000,0x008000,0x000080,0x808000,0x800080,0x008080,0xc0c0c0,0x808080,
            0x9999ff,0x993366,0xffffcc,0xccffff,0x660066,0xff8080,0x0066cc,0xccccff,
            0x000080,0xff00ff,0xffff00,0x00ffff,0x800080,0x800000,0x008080,0x0000ff,
            0x00ccff,0xccffff,0xccffcc,0xffff99,0x99ccff,0xff99cc,0xcc99ff,0xffcc99,
            0x3366ff,0x33cccc,0x99cc00,0xffcc00,0xff9900,0xff6600,0x666699,0x969696,
            0x003366,0x339966,0x003300,0x333300,0x993300,0x993366,0x333399,0x333333};
        for(int i=0;i<colours.length;i++)colours[i]|=0xff000000U;
        Xml.Node* custom=wchild(wchild(root,"colors"),"indexedColors");
        if(custom!=null){
            int i=0;for(Xml.Node* n=custom->children;n!=null&&i<colours.length;n=n->next){
                if(n->type!=Xml.ElementType.ELEMENT_NODE)continue;
                uint value=colour_value(attr(n,"rgb"));if(value!=0)colours[i]=value;i++;
            }
        }
        return colours;
    }
    private static uint rgb(Xml.Node* node,uint[] theme,uint[] indexed,SheetDocument doc,bool font=false){
        if(node==null||(attr(node,"auto")=="1"||attr(node,"auto")=="true"))return 0;
        uint value=colour_value(attr(node,"rgb"));
        string t=attr(node,"theme"),ix=attr(node,"indexed");int index=0;
        if(value==0&&t!=""&&int.try_parse(t,out index)&&index>=0&&index<theme.length){
            // Default dark theme text is automatic in Sheets; preserve contrast across UI themes.
            if(font&&index==1&&theme[index]==0xff000000U&&attr(node,"tint")=="")return 0;
            value=theme[index];
        }
        if(value==0&&ix!=""&&int.try_parse(ix,out index)&&index>=0&&index<indexed.length)value=indexed[index];
        if(value==0){if(ix!="64"&&ix!="65")doc.requires_save_as=true;return 0;}
        string tint=attr(node,"tint");double amount=0;
        if(tint!=""&&double.try_parse(tint,out amount)&&amount!=0){
            // Tint is approximated in RGB; protect the original workbook from a lossy overwrite.
            amount=double.max(-1,double.min(1,amount));doc.requires_save_as=true;
            uint red=(value>>16)&255,green=(value>>8)&255,blue=value&255;
            red=(uint)Math.round(amount<0?red*(1+amount):red+(255-red)*amount);
            green=(uint)Math.round(amount<0?green*(1+amount):green+(255-green)*amount);
            blue=(uint)Math.round(amount<0?blue*(1+amount):blue+(255-blue)*amount);
            value=0xff000000U|(red<<16)|(green<<8)|blue;
        }
        return value;
    }
    private static bool on(Xml.Node* n,string key) {
        Xml.Node* c=wchild(n,key);return c!=null&&attr(c,"val")!="0"&&attr(c,"val")!="false"&&attr(c,"val")!="none";
    }
    private static void num_format(SheetFormat f,int id,string code,SheetDocument doc) {
        string s=code.down();
        if(s=="general")return;
        if(id==49||s=="@")f.number_format=SheetNumberFormat.TEXT;
        else if(id==9||id==10||s.contains("%"))f.number_format=SheetNumberFormat.PERCENT;
        else if((id>=14&&id<=22)||(id>=45&&id<=47)||s.contains("yy")||s.contains("dd"))f.number_format=SheetNumberFormat.DATE;
        else if((id>=5&&id<=8)||(id>=42&&id<=44)||s.contains("$"))f.number_format=SheetNumberFormat.CURRENCY;
        else if(id==3||id==4||s.contains("#,##"))f.number_format=SheetNumberFormat.THOUSANDS;
        else if(id!=0||s!="")f.number_format=SheetNumberFormat.NUMBER;
        if(id==1||id==3||id==5||id==6||id==9||id==37||id==38)f.decimals=0;
        else if(id==2||id==4||id==7||id==8||id==10||id==39||id==40)f.decimals=2;
        else if(code!=""){
            int p=code.index_of(".");
            if(p>=0&&f.number_format!=SheetNumberFormat.DATE&&f.number_format!=SheetNumberFormat.TEXT){
                int n=0;for(int i=p+1;i<code.length&&(code[i]=='0'||code[i]=='#');i++)n++;
                f.decimals=int.min(n,10);
            }else if(f.number_format!=SheetNumberFormat.DATE&&f.number_format!=SheetNumberFormat.TEXT)f.decimals=0;
        }
        if(id>=37&&id<=40)f.number_format=SheetNumberFormat.THOUSANDS;
        // Preserve overwrite protection for custom formats outside the model's seven formats.
        if(code!=""){
            if(s!="general"&&s!="@"&&s!="yyyy-mm-dd"&&!Regex.match_simple("^(\\$)?(0|#,##0)(\\.0{1,10})?%?$",code))doc.requires_save_as=true;
        }else if(id!=0&&id!=1&&id!=2&&id!=3&&id!=4&&id!=9&&id!=10&&id!=49)doc.requires_save_as=true;
    }
    private static GenericArray<SheetFormat> read_styles(HashTable<string,Bytes> files,SheetDocument doc) throws Error {
        var result=new GenericArray<SheetFormat>();if(!files.contains("xl/styles.xml"))return result;
        Xml.Doc* d=xml(files,"xl/styles.xml");
        try {
            Xml.Node* root=d->get_root_element();
            uint[] theme=theme_colours(files);uint[] indexed=indexed_colours(root);
            var fonts=new GenericArray<SheetFormat>();var fills=new GenericArray<SheetFormat>();var borders=new GenericArray<SheetFormat>();
            var codes=new HashTable<int,string>(direct_hash,direct_equal);
            Xml.Node* group=wchild(root,"numFmts");
            for(Xml.Node* n=group==null?null:group->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE)codes.insert(int.parse(attr(n,"numFmtId")),attr(n,"formatCode"));
            group=wchild(root,"fonts");
            for(Xml.Node* n=group==null?null:group->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE){
                var f=new SheetFormat();f.bold=on(n,"b");f.italic=on(n,"i");f.underline=on(n,"u");f.color=rgb(wchild(n,"color"),theme,indexed,doc,true);
                string sz=attr(wchild(n,"sz"),"val"),name=attr(wchild(n,"name"),"val");
                if((sz!=""&&sz!="11")||(name!=""&&name!="Calibri")||on(n,"strike")||wchild(n,"vertAlign")!=null)doc.requires_save_as=true;
                fonts.add(f);
            }
            group=wchild(root,"fills");
            for(Xml.Node* n=group==null?null:group->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE){
                var f=new SheetFormat();Xml.Node* p=wchild(n,"patternFill");string pattern=attr(p,"patternType");
                if(pattern=="solid")f.fill=rgb(wchild(p,"fgColor"),theme,indexed,doc);
                else if((pattern!=""&&pattern!="none"&&pattern!="gray125")||wchild(n,"gradientFill")!=null)doc.requires_save_as=true;
                fills.add(f);
            }
            group=wchild(root,"borders");
            for(Xml.Node* n=group==null?null:group->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE){
                var f=new SheetFormat();string[] edges={"left","top","right","bottom"};for(int i=0;i<4;i++){string s=attr(wchild(n,edges[i]),"style");if(s!=""&&s!="none"){f.borders|=(uint8)(1<<i);if(s!="thin")doc.requires_save_as=true;Xml.Node* edge_colour=wchild(wchild(n,edges[i]),"color");if(edge_colour!=null&&attr(edge_colour,"auto")!="1")doc.requires_save_as=true;}}borders.add(f);
            }
            group=wchild(root,"cellXfs");
            for(Xml.Node* n=group==null?null:group->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE){
                int fi=int.parse(attr(n,"fontId")),fl=int.parse(attr(n,"fillId")),bi=int.parse(attr(n,"borderId")),ni=int.parse(attr(n,"numFmtId"));
                var f=fi>=0&&fi<fonts.length?fonts[fi].copy():new SheetFormat();
                if(fl>=0&&fl<fills.length)f.fill=fills[fl].fill;if(bi>=0&&bi<borders.length)f.borders=borders[bi].borders;
                string align=attr(wchild(n,"alignment"),"horizontal");f.align=align=="left"?1:align=="center"?2:align=="right"?3:0;
                Xml.Node* alignment=wchild(n,"alignment");
                if((align!=""&&align!="general"&&align!="left"&&align!="center"&&align!="right")||attr(alignment,"wrapText")=="1"||(attr(alignment,"textRotation")!=""&&attr(alignment,"textRotation")!="0")||(attr(alignment,"indent")!=""&&attr(alignment,"indent")!="0"))doc.requires_save_as=true;
                num_format(f,ni,codes.lookup(ni)??"",doc);result.add(f);
            }
        } finally {delete d;}
        return result;
    }
    private const string CHART_NS="http://schemas.openxmlformats.org/drawingml/2006/chart";
    private const string DRAW_NS="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing";
    private const string ART_NS="http://schemas.openxmlformats.org/drawingml/2006/main";
    private static string relationship(string id,string type,string target){
        return "<Relationship Id=\""+id+"\" Type=\""+REL_NS+"/"+type+"\" Target=\""+target+"\"/>";
    }
    private static string relationships(string items){return XML_HEAD+"<Relationships xmlns=\""+PKG_NS+"\">"+items+"</Relationships>";}
    private static string address_range(SheetDocument doc,int col,int r1,int r2){
        string name=doc.sheet_name==""?"Sheet1":doc.sheet_name;
        string c=SheetDocument.column_name(col);
        return "'"+name.replace("'","''")+"'!$"+c+"$"+(r1+1).to_string()+":$"+c+"$"+(r2+1).to_string();
    }
    private static string string_points(string[] values){
        var b=new StringBuilder("<c:ptCount val=\"%d\"/>".printf(values.length));
        for(int i=0;i<values.length;i++)b.append_printf("<c:pt idx=\"%d\"><c:v>%s</c:v></c:pt>",i,esc(values[i]));
        return b.str;
    }
    private static string number_points(double[] values){
        var b=new StringBuilder("<c:formatCode>General</c:formatCode><c:ptCount val=\"%d\"/>".printf(values.length));
        for(int i=0;i<values.length;i++)b.append_printf("<c:pt idx=\"%d\"><c:v>%s</c:v></c:pt>",i,values[i].to_string());
        return b.str;
    }
    private static string chart_xml(SheetDocument doc,SheetEmbeddedChart chart){
        var b=new StringBuilder(XML_HEAD+"<c:chartSpace xmlns:c=\""+CHART_NS+"\" xmlns:a=\""+ART_NS+"\"><c:chart>");
        if(chart.title!="")b.append("<c:title><c:tx><c:rich><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>"+esc(chart.title)+"</a:t></a:r></a:p></c:rich></c:tx><c:overlay val=\"0\"/></c:title>");
        else b.append("<c:autoTitleDeleted val=\"1\"/>");
        b.append("<c:plotArea><c:layout/>");
        bool pie=chart.kind==SheetChartKind.PIE,line=chart.kind==SheetChartKind.LINE;
        string tag=pie?"pieChart":line?"lineChart":"barChart";
        b.append("<c:"+tag+">");
        if(!pie&&!line)b.append("<c:barDir val=\""+(chart.kind==SheetChartKind.BAR?"bar":"col")+"\"/><c:grouping val=\"clustered\"/>");
        if(line)b.append("<c:grouping val=\"standard\"/>");
        b.append("<c:varyColors val=\""+(pie?"1":"0")+"\"/>");
        var data=chart.data_for(doc);
        if(data!=null){
            int count=pie?1:(int)data.series.length;
            for(int i=0;i<count;i++){
                var s=data.series[i];
                b.append_printf("<c:ser><c:idx val=\"%d\"/><c:order val=\"%d\"/>",i,i);
                b.append("<c:tx><c:v>"+esc(s.name)+"</c:v></c:tx>");
                if(line)b.append("<c:marker><c:symbol val=\"circle\"/><c:size val=\"5\"/></c:marker>");
                string cats=string_points(data.categories);
                b.append("<c:cat>");
                if(data.category_col>=0)b.append("<c:strRef><c:f>"+esc(address_range(doc,data.category_col,data.first_data_row,data.last_data_row))+"</c:f><c:strCache>"+cats+"</c:strCache></c:strRef>");
                else b.append("<c:strLit>"+cats+"</c:strLit>");
                b.append("</c:cat><c:val><c:numRef><c:f>"+esc(address_range(doc,s.source_col,data.first_data_row,data.last_data_row))+"</c:f><c:numCache>"+number_points(s.values)+"</c:numCache></c:numRef></c:val></c:ser>");
            }
        }
        if(!pie){
            if(line)b.append("<c:marker val=\"1\"/><c:smooth val=\"0\"/>");
            else b.append("<c:gapWidth val=\"100\"/><c:overlap val=\"0\"/>");
            b.append("<c:axId val=\"1\"/><c:axId val=\"2\"/>");
        }else b.append("<c:firstSliceAng val=\"0\"/>");
        b.append("</c:"+tag+">");
        if(!pie){
            string cat_pos=chart.kind==SheetChartKind.BAR?"l":"b",val_pos=chart.kind==SheetChartKind.BAR?"b":"l";
            b.append("<c:catAx><c:axId val=\"1\"/><c:scaling><c:orientation val=\"minMax\"/></c:scaling><c:delete val=\"0\"/><c:axPos val=\""+cat_pos+"\"/><c:tickLblPos val=\"nextTo\"/><c:crossAx val=\"2\"/><c:crosses val=\"autoZero\"/><c:auto val=\"1\"/><c:lblAlgn val=\"ctr\"/><c:lblOffset val=\"100\"/></c:catAx>");
            b.append("<c:valAx><c:axId val=\"2\"/><c:scaling><c:orientation val=\"minMax\"/></c:scaling><c:delete val=\"0\"/><c:axPos val=\""+val_pos+"\"/><c:majorGridlines/><c:tickLblPos val=\"nextTo\"/><c:crossAx val=\"1\"/><c:crosses val=\"autoZero\"/><c:crossBetween val=\"between\"/></c:valAx>");
        }
        b.append("</c:plotArea>");
        if(pie||(data!=null&&data.series.length>1))b.append("<c:legend><c:legendPos val=\"b\"/><c:overlay val=\"0\"/></c:legend>");
        b.append("<c:plotVisOnly val=\"0\"/><c:dispBlanksAs val=\"zero\"/></c:chart></c:chartSpace>");
        return b.str;
    }
    private static void write_charts(WZip zip,SheetDocument doc) throws Error {
        if(doc.chart_count==0)return;
        var drawing=new StringBuilder(XML_HEAD+"<xdr:wsDr xmlns:xdr=\""+DRAW_NS+"\" xmlns:a=\""+ART_NS+"\" xmlns:c=\""+CHART_NS+"\" xmlns:r=\""+REL_NS+"\">");
        var rel=new StringBuilder();
        for(int i=0;i<doc.chart_count;i++){
            var chart=doc.chart_at(i);if(chart==null)continue;
            int id=i+1;
            string description="CrimsonSheets:%d:%d:%d:%d".printf(chart.r1,chart.c1,chart.r2,chart.c2);
            drawing.append_printf("<xdr:oneCellAnchor><xdr:from><xdr:col>%d</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>%d</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from><xdr:ext cx=\"%d\" cy=\"%d\"/>",chart.col,chart.row,chart.width*9525,chart.height*9525);
            drawing.append_printf("<xdr:graphicFrame macro=\"\"><xdr:nvGraphicFramePr><xdr:cNvPr id=\"%d\" name=\"Chart %d\" descr=\"%s\"/><xdr:cNvGraphicFramePr/></xdr:nvGraphicFramePr>",id,id,description);
            drawing.append("<xdr:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/></xdr:xfrm><a:graphic><a:graphicData uri=\""+CHART_NS+"\"><c:chart r:id=\"rId"+id.to_string()+"\"/></a:graphicData></a:graphic></xdr:graphicFrame><xdr:clientData/></xdr:oneCellAnchor>");
            rel.append(relationship("rId"+id.to_string(),"chart","../charts/chart"+id.to_string()+".xml"));
            string s=chart_xml(doc,chart);zip.add("xl/charts/chart"+id.to_string()+".xml",s.data);
        }
        drawing.append("</xdr:wsDr>");zip.add("xl/drawings/drawing1.xml",drawing.str.data);
        string dr=relationships(rel.str);zip.add("xl/drawings/_rels/drawing1.xml.rels",dr.data);
        string sr=relationships(relationship("rId1","drawing","../drawings/drawing1.xml"));zip.add("xl/worksheets/_rels/sheet1.xml.rels",sr.data);
    }
    private static bool matches_relationship(HashTable<string,Bytes> files,string path,string id,string type,string target) throws Error {
        Xml.Doc* d=xml(files,path);
        try{
            for(Xml.Node* n=d->get_root_element()->children;n!=null;n=n->next)
                if(n->type==Xml.ElementType.ELEMENT_NODE&&attr(n,"Id")==id&&attr(n,"Type")==REL_NS+"/"+type&&attr(n,"Target")==target&&attr(n,"TargetMode")!="External")return true;
            return false;
        }finally{delete d;}
    }
    // Import the native range-backed subset. Unrecognized drawings remain protected.
    private static bool read_charts(HashTable<string,Bytes> files,SheetDocument doc,string target,string id){
        if(target!="xl/worksheets/sheet1.xml"||id!="rId1")return false;
        var loaded=new GenericArray<SheetEmbeddedChart>();
        try{
            if(!matches_relationship(files,"xl/worksheets/_rels/sheet1.xml.rels",id,"drawing","../drawings/drawing1.xml"))return false;
            Xml.Doc* drawing=xml(files,"xl/drawings/drawing1.xml");
            try{
                for(Xml.Node* node=drawing->get_root_element()->children;node!=null;node=node->next){
                    if(node->type!=Xml.ElementType.ELEMENT_NODE)continue;
                    if(node->name!="oneCellAnchor"||loaded.length>=SheetDocument.MAX_CHARTS)return false;
                    Xml.Node* from=wchild(node,"from");Xml.Node* ext=wchild(node,"ext");Xml.Node* frame=wchild(node,"graphicFrame");
                    Xml.Node* props=wchild(wchild(frame,"nvGraphicFramePr"),"cNvPr");
                    string[] parts=attr(props,"descr").split(":");
                    if(parts.length!=5||parts[0]!="CrimsonSheets")return false;
                    int r1=0,c1=0,r2=0,c2=0,row=0,col=0;
                    if(!int.try_parse(parts[1],out r1)||!int.try_parse(parts[2],out c1)||!int.try_parse(parts[3],out r2)||!int.try_parse(parts[4],out c2))return false;
                    if(!int.try_parse(text_of(wchild(from,"row")),out row)||!int.try_parse(text_of(wchild(from,"col")),out col)||!SheetDocument.valid(row,col))return false;
                    if(text_of(wchild(from,"rowOff"))!="0"||text_of(wchild(from,"colOff"))!="0")return false;
                    int64 cx=0,cy=0;
                    if(!int64.try_parse(attr(ext,"cx"),out cx)||!int64.try_parse(attr(ext,"cy"),out cy)||cx<240*9525||cx>1600*9525||cy<180*9525||cy>1200*9525)return false;
                    int index=(int)loaded.length+1;
                    string cid=attr(wchild(wchild(wchild(frame,"graphic"),"graphicData"),"chart"),"id");
                    string name="chart"+index.to_string()+".xml";
                    if(cid!="rId"+index.to_string()||!matches_relationship(files,"xl/drawings/_rels/drawing1.xml.rels",cid,"chart","../charts/"+name))return false;
                    Xml.Doc* cd=xml(files,"xl/charts/"+name);
                    try{
                        Xml.Node* chart=wchild(cd->get_root_element(),"chart"),plot=wchild(chart,"plotArea");
                        SheetChartKind kind=SheetChartKind.COLUMN;
                        if(wchild(plot,"pieChart")!=null)kind=SheetChartKind.PIE;
                        else if(wchild(plot,"lineChart")!=null)kind=SheetChartKind.LINE;
                        else if(wchild(plot,"barChart")!=null){
                            string dir=attr(wchild(wchild(plot,"barChart"),"barDir"),"val");
                            if(dir=="bar")kind=SheetChartKind.BAR;else if(dir!="col")return false;
                        }else return false;
                        string title="";
                        Xml.Node* rich=wchild(wchild(wchild(chart,"title"),"tx"),"rich");
                        for(Xml.Node* p=rich==null?null:rich->children;p!=null;p=p->next){
                            if(p->type!=Xml.ElementType.ELEMENT_NODE||p->name!="p")continue;
                            if(title!="")title+="\n";
                            for(Xml.Node* run=p->children;run!=null;run=run->next)if(run->type==Xml.ElementType.ELEMENT_NODE&&run->name=="r")title+=text_of(wchild(run,"t"));
                        }
                        var item=new SheetEmbeddedChart(r1,c1,r2,c2,row,col,kind,title,(int)(cx/9525),(int)(cy/9525));
                        if(!item.valid())return false;loaded.add(item);
                    }finally{delete cd;}
                }
            }finally{delete drawing;}
            if(loaded.length==0)return false;
            foreach(var chart in loaded)doc.load_chart(chart);
            return true;
        }catch(Error e){return false;}
    }
    private static string read_workbook(HashTable<string, Bytes> files, SheetDocument doc) throws Error {
        string rid="";
        Xml.Doc* wb=xml(files,"xl/workbook.xml");
        try {
            Xml.Node* root=wb->get_root_element();Xml.Node* sheets=wchild(root,"sheets");int count=0;
            for(Xml.Node* n=sheets==null?null:sheets->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE&&n->name=="sheet"){
                if(count++==0){rid=attr(n,"id");doc.sheet_name=attr(n,"name");}
            }
            if(count!=1)throw new SheetsFileError.UNSUPPORTED("Sheets supports one worksheet per workbook. Choose a different file to keep all worksheets intact.");
            if(wchild(root,"definedNames")!=null||attr(wchild(root,"workbookPr"),"date1904")=="1")doc.requires_save_as=true;
        } finally {delete wb;}
        return rid;
    }
    public static SheetDocument open(string path) throws Error {
        var files=wzip_read(path);var doc=new SheetDocument();
        string target="xl/worksheets/sheet1.xml";
        string rid=read_workbook(files,doc);
        if(rid!=""){
            Xml.Doc* rel=xml(files,"xl/_rels/workbook.xml.rels");
            try {for(Xml.Node* n=rel->get_root_element()->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE&&attr(n,"Id")==rid){
                string t=attr(n,"Target");if(attr(n,"TargetMode")=="External")throw new SheetsFileError.UNSUPPORTED("External worksheets are not supported.");
                target=t.has_prefix("/")?t.substring(1):"xl/"+t;break;
            }}finally{delete rel;}
        }
        var strings=new GenericArray<string>();
        if(files.contains("xl/sharedStrings.xml")){
            Xml.Doc* ss=xml(files,"xl/sharedStrings.xml");
            try {for(Xml.Node* n=ss->get_root_element()->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE&&n->name=="si")strings.add(rich_text(n));}finally{delete ss;}
        }
        var styles=read_styles(files,doc);
        Xml.Doc* sheet=xml(files,target);
        try {
            Xml.Node* root=sheet->get_root_element();Xml.Node* data=wchild(root,"sheetData");
            if(data==null)throw new SheetsFileError.INVALID("No worksheet data found.");
            foreach(string feature in new string[]{"mergeCells","conditionalFormatting","autoFilter","dataValidations","tableParts","hyperlinks","extLst"})
                if(wchild(root,feature)!=null)doc.requires_save_as=true;
            Xml.Node* drawing=wchild(root,"drawing");
            if(drawing!=null&&!read_charts(files,doc,target,attr(drawing,"id")))doc.requires_save_as=true;
            Xml.Node* pane=wchild(wchild(wchild(root,"sheetViews"),"sheetView"),"pane");
            if(pane!=null){
                string state=attr(pane,"state");
                double x=0,y=0;string sx=attr(pane,"xSplit"),sy=attr(pane,"ySplit");
                bool valid_x=sx==""||double.try_parse(sx,out x),valid_y=sy==""||double.try_parse(sy,out y);
                if((state=="frozen"||state=="frozenSplit")&&valid_x&&valid_y&&x>=0&&x<SheetDocument.MAX_COLS&&y>=0&&y<SheetDocument.MAX_ROWS&&Math.floor(x)==x&&Math.floor(y)==y)
                    doc.load_frozen((int)y,(int)x);
                else doc.requires_save_as=true;
            }
            // First collect masters, including masters appearing after a dependent in the XML.
            var shared=new HashTable<string,XlsxSharedFormula>(str_hash,str_equal);
            Xml.Node* cols=wchild(root,"cols");
            for(Xml.Node* node=cols==null?null:cols->children;node!=null;node=node->next){
                if(node->type!=Xml.ElementType.ELEMENT_NODE||node->name!="col")continue;
                if(attr(node,"hidden")=="1")doc.requires_save_as=true;
                double width=0;int min=int.parse(attr(node,"min")),max=int.parse(attr(node,"max"));
                if(min<1||max<min||max>SheetDocument.MAX_COLS){doc.requires_save_as=true;continue;}
                if(attr(node,"width")!=""&&double.try_parse(attr(node,"width"),out width)&&!width.is_nan()&&width.is_infinity()==0){
                    if(width>(1600-5)/7.0+0.001||width<(24-5)/7.0-0.001)doc.requires_save_as=true;
                    for(int col=min-1;col<max;col++)doc.load_size(true,col,(int)Math.round(double.max((24-5)/7.0,double.min((1600-5)/7.0,width))*7+5));
                }
            }
            int master_row=0;
            for(Xml.Node* row=data->children;row!=null;row=row->next){
                if(row->type!=Xml.ElementType.ELEMENT_NODE||row->name!="row")continue;
                int r=attr(row,"r")==""?master_row:int.parse(attr(row,"r"))-1;master_row=r+1;int ac=0;
                for(Xml.Node* n=row->children;n!=null;n=n->next){
                    if(n->type!=Xml.ElementType.ELEMENT_NODE||n->name!="c")continue;
                    int rr=r,cc=ac;string reference=attr(n,"r");
                    if(reference!=""&&!SheetDocument.parse_address(reference,out rr,out cc))throw new SheetsFileError.TOO_LARGE("Cell outside the supported worksheet: "+reference);
                    ac=cc+1;Xml.Node* fn=wchild(n,"f");string f=text_of(fn),id=attr(fn,"si");
                    if(attr(fn,"t")=="shared"&&f!=""&&id!="")shared.insert(id,new XlsxSharedFormula(rr,cc,"="+f));
                }
            }
            int ar=0;
            for(Xml.Node* row=data->children;row!=null;row=row->next){
                if(row->type!=Xml.ElementType.ELEMENT_NODE||row->name!="row")continue;
                int r=attr(row,"r")==""?ar:int.parse(attr(row,"r"))-1;ar=r+1;int ac=0;
                if(attr(row,"hidden")=="1"||attr(row,"hidden")=="true")doc.load_hidden(r);
                double height=0;
                if(attr(row,"ht")!=""&&double.try_parse(attr(row,"ht"),out height)&&!height.is_nan()&&height.is_infinity()==0){
                    if(height<12||height>600)doc.requires_save_as=true;
                    doc.load_size(false,r,(int)Math.round(double.max(12,double.min(600,height))/0.75));
                }
                for(Xml.Node* n=row->children;n!=null;n=n->next){
                    if(n->type!=Xml.ElementType.ELEMENT_NODE||n->name!="c")continue;
                    int rr=r,cc=ac;string reference=attr(n,"r");
                    if(reference!=""&&!SheetDocument.parse_address(reference,out rr,out cc))throw new SheetsFileError.TOO_LARGE("Cell outside the supported worksheet: "+reference);
                    if(!SheetDocument.valid(rr,cc))throw new SheetsFileError.TOO_LARGE("Worksheet exceeds the supported dimensions.");
                    ac=cc+1;string type=attr(n,"t"),raw=text_of(wchild(n,"v"));Xml.Node* fn=wchild(n,"f");
                    if(fn!=null){
                        string f=text_of(fn);
                        string ft=attr(fn,"t");
                        if(ft=="array"||ft=="dataTable")throw new SheetsFileError.UNSUPPORTED("Array and data-table formulas are not yet supported; the original workbook has not been changed.");
                        if(ft=="shared"&&f==""){
                            var master=shared.lookup(attr(fn,"si"));
                            if(master==null)throw new SheetsFileError.INVALID("Missing shared formula master at "+reference);
                            raw=SheetsFormula.shift_formula(master.raw,rr-master.row,cc-master.col);
                        }else{
                            if(f=="")throw new SheetsFileError.INVALID("Empty formula at "+reference);
                            raw="="+f;
                        }
                    }else if(type=="s"){
                        int i;if(!int.try_parse(raw,out i)||i<0||i>=strings.length)throw new SheetsFileError.INVALID("Invalid shared string index.");
                        raw=as_text(strings[i]);
                    }else if(type=="inlineStr")raw=as_text(rich_text(wchild(n,"is")));
                    else if(type=="str"||type=="e")raw=as_text(raw);
                    else if(type=="b")raw=raw=="1"?"=TRUE":"=FALSE";
                    int si=int.parse(attr(n,"s"));SheetFormat? fmt=si>=0&&si<styles.length?styles[si]:null;
                    doc.load_cell(rr,cc,new SheetCell(raw,fmt));
                }
            }
        }finally{delete sheet;}
        if(doc.requires_save_as)doc.import_notice="Some workbook layout or advanced features are not yet editable. Save as a new file to protect the original.";
        return doc;
    }
    private static string code(SheetFormat f){
        int d=f.decimals<0?(f.number_format==SheetNumberFormat.PERCENT?0:2):f.decimals.clamp(0,10);
        string decimals=d==0?"":"."+string.nfill(d,'0');
        switch(f.number_format){
            case SheetNumberFormat.NUMBER:return "0"+decimals;
            case SheetNumberFormat.THOUSANDS:return "#,##0"+decimals;
            case SheetNumberFormat.CURRENCY:return "$#,##0"+decimals;
            case SheetNumberFormat.PERCENT:return "0"+decimals+"%";
            case SheetNumberFormat.DATE:return "yyyy-mm-dd";
            case SheetNumberFormat.TEXT:return "@";
            default:return "";
        }
    }
    private static string color(uint v){return "%08X".printf(v|0xff000000U);}
    private static string edge(string name,bool enabled){return enabled?"<"+name+" style=\"thin\"><color auto=\"1\"/></"+name+">":"<"+name+"/>";}
    public static void save(SheetDocument doc,string path) throws Error {
        // Save As and external changes can bypass the open-time sheet count.
        if (FileUtils.test (path, FileTest.EXISTS))
            read_workbook (wzip_read (path), new SheetDocument ());
        var cells=new GenericArray<XlsxCell>();doc.each_cell((r,c,v)=>cells.add(new XlsxCell(r,c,v)));
        // Include a marker for rows containing only a custom height; never emit a fake cell.
        doc.each_row_size((i,v)=>cells.add(new XlsxCell(i,-1,new SheetCell())));
        doc.each_hidden_row((i,v)=>cells.add(new XlsxCell(i,-1,new SheetCell())));
        cells.sort((a,b)=>a.row==b.row?a.col-b.col:a.row-b.row);
        var engine=new SheetsFormula(doc);
        var sheet=new StringBuilder(XML_HEAD+"<worksheet xmlns=\""+SHEET_NS+"\" xmlns:r=\""+REL_NS+"\">");
        if(doc.frozen_rows>0||doc.frozen_cols>0){
            sheet.append("<sheetViews><sheetView workbookViewId=\"0\"><pane");
            if(doc.frozen_cols>0)sheet.append_printf(" xSplit=\"%d\"",doc.frozen_cols);
            if(doc.frozen_rows>0)sheet.append_printf(" ySplit=\"%d\"",doc.frozen_rows);
            string active=doc.frozen_rows>0&&doc.frozen_cols>0?"bottomRight":doc.frozen_rows>0?"bottomLeft":"topRight";
            sheet.append_printf(" topLeftCell=\"%s\" activePane=\"%s\" state=\"frozen\"/>",SheetDocument.address(doc.frozen_rows,doc.frozen_cols),active);
            sheet.append("</sheetView></sheetViews>");
        }
        sheet.append("<sheetFormatPr defaultRowHeight=\"18\"/>");
        int[] columns={};doc.each_column_size((i,v)=>{columns+=i;});
        if(columns.length>0){
            sheet.append("<cols>");
            // OOXML requires columns in ascending order.
            for(int i=0;i<SheetDocument.MAX_COLS;i++){
                int w=doc.column_width(i);if(w==(int)SheetDocument.DEFAULT_COL_WIDTH)continue;
                sheet.append_printf("<col min=\"%d\" max=\"%d\" width=\"%s\" customWidth=\"1\"/>",i+1,i+1,((w-5)/7.0).to_string());
            }
            sheet.append("</cols>");
        }
        sheet.append("<sheetData>");
        var fonts=new StringBuilder("<font><sz val=\"11\"/><name val=\"Calibri\"/></font>");
        var fills=new StringBuilder("<fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill>");
        var borders=new StringBuilder("<border><left/><right/><top/><bottom/><diagonal/></border>");
        var nums=new StringBuilder();var xfs=new StringBuilder("<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>");
        var styles=new HashTable<string,int>(str_hash,str_equal);
        int count=1,ncount=0,row=-1;
        foreach(var entry in cells){
            if(entry.row!=row){
                if(row>=0)sheet.append("</row>");row=entry.row;
                sheet.append_printf("<row r=\"%d\"",row+1);
                int height=doc.row_height(row);if(height!=(int)SheetDocument.DEFAULT_ROW_HEIGHT)sheet.append_printf(" ht=\"%s\" customHeight=\"1\"",(height*0.75).to_string());
                if(doc.row_hidden(row))sheet.append(" hidden=\"1\"");
                sheet.append(">");
            }
            if(entry.col<0)continue;
            var cell=entry.cell;var f=cell.format;int si=0;
            if(f!=null&&!f.is_default()){
                string key="%d/%d/%d/%u/%u/%u/%u/%d/%d".printf(f.bold?1:0,f.italic?1:0,f.underline?1:0,f.color,f.fill,(uint)f.align,(uint)f.borders,(int)f.number_format,f.decimals);
                si=styles.lookup(key);
                if(si==0){
                    si=count++;styles.insert(key,si);
                    fonts.append("<font><sz val=\"11\"/><name val=\"Calibri\"/>"+(f.bold?"<b/>":"")+(f.italic?"<i/>":"")+(f.underline?"<u/>":"")+(f.color!=0?"<color rgb=\""+color(f.color)+"\"/>":"")+"</font>");
                    fills.append(f.fill!=0?"<fill><patternFill patternType=\"solid\"><fgColor rgb=\""+color(f.fill)+"\"/><bgColor indexed=\"64\"/></patternFill></fill>":"<fill><patternFill patternType=\"none\"/></fill>");
                    borders.append("<border>"+edge("left",(f.borders&1)!=0)+edge("right",(f.borders&4)!=0)+edge("top",(f.borders&2)!=0)+edge("bottom",(f.borders&8)!=0)+"<diagonal/></border>");
                    string fmt=code(f);int ni=0;if(fmt!=""){ni=164+ncount++;nums.append_printf("<numFmt numFmtId=\"%d\" formatCode=\"%s\"/>",ni,esc(fmt));}
                    xfs.append_printf("<xf numFmtId=\"%d\" fontId=\"%d\" fillId=\"%d\" borderId=\"%d\" xfId=\"0\" applyFont=\"1\" applyFill=\"1\" applyBorder=\"1\" applyNumberFormat=\"1\"%s>",ni,si,si+1,si,f.align!=0?" applyAlignment=\"1\"":"");
                    if(f.align!=0)xfs.append("<alignment horizontal=\""+(f.align==1?"left":f.align==2?"center":"right")+"\"/>");xfs.append("</xf>");
                }
            }
            sheet.append_printf("<c r=\"%s\" s=\"%d\"",SheetDocument.address(entry.row,entry.col),si);
            string raw=cell.raw;double n=0;
            if(raw=="")sheet.append("/>");
            else if(raw.has_prefix("=")&&raw.length>1){
                var v=engine.evaluate(entry.row,entry.col);
                // Omit error caches from the incomplete engine so Excel/LibreOffice can recalculate.
                string t=v.kind==SheetValueKind.BOOLEAN?"b":v.kind==SheetValueKind.TEXT?"str":"";
                if(t!="")sheet.append(" t=\""+t+"\"");
                sheet.append("><f>"+esc(raw.substring(1))+"</f>");
                if(v.kind==SheetValueKind.NUMBER)sheet.append("<v>"+v.number.to_string()+"</v>");
                else if(v.kind==SheetValueKind.BOOLEAN)sheet.append(v.number!=0?"<v>1</v>":"<v>0</v>");
                else if(v.kind==SheetValueKind.TEXT)sheet.append("<v>"+esc(v.text)+"</v>");
                sheet.append("</c>");
            }else if(!raw.has_prefix("'")&&double.try_parse(raw,out n)&&!n.is_nan()&&n.is_infinity()==0)sheet.append("><v>"+n.to_string()+"</v></c>");
            else sheet.append(" t=\"inlineStr\"><is><t xml:space=\"preserve\">"+esc(raw.has_prefix("'")?raw.substring(1):raw)+"</t></is></c>");
        }
        if(row>=0)sheet.append("</row>");sheet.append("</sheetData>");
        if(doc.chart_count>0)sheet.append("<drawing r:id=\"rId1\"/>");
        sheet.append("</worksheet>");
        string st=XML_HEAD+"<styleSheet xmlns=\""+SHEET_NS+"\">"+
            "<numFmts count=\"%d\">%s</numFmts><fonts count=\"%d\">%s</fonts><fills count=\"%d\">%s</fills><borders count=\"%d\">%s</borders>".printf(ncount,nums.str,count,fonts.str,count+1,fills.str,count,borders.str)+
            "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>"+
            "<cellXfs count=\"%d\">%s</cellXfs>".printf(count,xfs.str)+"<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>";
        string types=XML_HEAD+"<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/></Types>";
        if(doc.chart_count>0){
            var extra=new StringBuilder("<Override PartName=\"/xl/drawings/drawing1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.drawing+xml\"/>");
            for(int i=1;i<=doc.chart_count;i++)extra.append_printf("<Override PartName=\"/xl/charts/chart%d.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.drawingml.chart+xml\"/>",i);
            types=types.replace("</Types>",extra.str+"</Types>");
        }
        string rels=XML_HEAD+"<Relationships xmlns=\""+PKG_NS+"\"><Relationship Id=\"rId1\" Type=\""+REL_NS+"/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>";
        string wb=XML_HEAD+"<workbook xmlns=\""+SHEET_NS+"\" xmlns:r=\""+REL_NS+"\"><bookViews><workbookView/></bookViews><sheets><sheet name=\""+esc(doc.sheet_name==""?"Sheet1":doc.sheet_name)+"\" sheetId=\"1\" r:id=\"rId1\"/></sheets><calcPr fullCalcOnLoad=\"1\"/></workbook>";
        string wr=XML_HEAD+"<Relationships xmlns=\""+PKG_NS+"\"><Relationship Id=\"rId1\" Type=\""+REL_NS+"/worksheet\" Target=\"worksheets/sheet1.xml\"/><Relationship Id=\"rId2\" Type=\""+REL_NS+"/styles\" Target=\"styles.xml\"/></Relationships>";
        // Write a temporary sibling and replace only after the ZIP has closed successfully.
        string tmp=Path.build_filename(Path.get_dirname(path),".crimson-sheets-"+Uuid.string_random()+".tmp");
        try{
            var zip=new WZip(tmp);zip.add("[Content_Types].xml",types.data);zip.add("_rels/.rels",rels.data);zip.add("xl/workbook.xml",wb.data);zip.add("xl/_rels/workbook.xml.rels",wr.data);zip.add("xl/styles.xml",st.data);zip.add("xl/worksheets/sheet1.xml",sheet.str.data);write_charts(zip,doc);zip.close();
            if(FileUtils.rename(tmp,path)!=0)throw new IOError.FAILED("Could not replace the workbook.");
        }finally{FileUtils.remove(tmp);}
    }
}
}
