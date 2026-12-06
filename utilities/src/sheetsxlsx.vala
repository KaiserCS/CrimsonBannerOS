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
    private static uint rgb(Xml.Node* node) {
        string s=attr(node,"rgb");if(s.length!=6&&s.length!=8)return 0;
        return (uint)uint64.parse(s,16)|0xff000000U;
    }
    private static bool on(Xml.Node* n,string key) {
        Xml.Node* c=wchild(n,key);return c!=null&&attr(c,"val")!="0"&&attr(c,"val")!="false"&&attr(c,"val")!="none";
    }
    private static void num_format(SheetFormat f,int id,string code) {
        string s=code.down();
        if(id==49||s=="@")f.number_format=SheetNumberFormat.TEXT;
        else if(id==9||id==10||s.contains("%"))f.number_format=SheetNumberFormat.PERCENT;
        else if((id>=14&&id<=22)||(id>=45&&id<=47)||s.contains("yy")||s.contains("dd"))f.number_format=SheetNumberFormat.DATE;
        else if((id>=5&&id<=8)||(id>=42&&id<=44)||s.contains("$"))f.number_format=SheetNumberFormat.CURRENCY;
        else if(id==3||id==4||s.contains("#,##"))f.number_format=SheetNumberFormat.THOUSANDS;
        else if(id!=0||s!="")f.number_format=SheetNumberFormat.NUMBER;
        if(id==1||id==3||id==9)f.decimals=0;
        else if(id==2||id==4||id==10)f.decimals=2;
        else if(code!="") { int p=code.index_of(".");if(p>=0){int n=0;for(int i=p+1;i<code.length&&code[i]=='0';i++)n++;f.decimals=int.min(n,10);} }
    }
    private static GenericArray<SheetFormat> read_styles(HashTable<string,Bytes> files) throws Error {
        var result=new GenericArray<SheetFormat>();if(!files.contains("xl/styles.xml"))return result;
        Xml.Doc* d=xml(files,"xl/styles.xml");
        try {
            Xml.Node* root=d->get_root_element();
            var fonts=new GenericArray<SheetFormat>();var fills=new GenericArray<SheetFormat>();var borders=new GenericArray<SheetFormat>();
            var codes=new HashTable<int,string>(direct_hash,direct_equal);
            Xml.Node* group=wchild(root,"numFmts");
            for(Xml.Node* n=group==null?null:group->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE)codes.insert(int.parse(attr(n,"numFmtId")),attr(n,"formatCode"));
            group=wchild(root,"fonts");
            for(Xml.Node* n=group==null?null:group->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE){
                var f=new SheetFormat();f.bold=on(n,"b");f.italic=on(n,"i");f.underline=on(n,"u");f.color=rgb(wchild(n,"color"));fonts.add(f);
            }
            group=wchild(root,"fills");
            for(Xml.Node* n=group==null?null:group->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE){
                var f=new SheetFormat();Xml.Node* p=wchild(n,"patternFill");if(attr(p,"patternType")=="solid")f.fill=rgb(wchild(p,"fgColor"));fills.add(f);
            }
            group=wchild(root,"borders");
            for(Xml.Node* n=group==null?null:group->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE){
                var f=new SheetFormat();string[] edges={"left","top","right","bottom"};for(int i=0;i<4;i++){string s=attr(wchild(n,edges[i]),"style");if(s!=""&&s!="none")f.borders|=(uint8)(1<<i);}borders.add(f);
            }
            group=wchild(root,"cellXfs");
            for(Xml.Node* n=group==null?null:group->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE){
                int fi=int.parse(attr(n,"fontId")),fl=int.parse(attr(n,"fillId")),bi=int.parse(attr(n,"borderId")),ni=int.parse(attr(n,"numFmtId"));
                var f=fi>=0&&fi<fonts.length?fonts[fi].copy():new SheetFormat();
                if(fl>=0&&fl<fills.length)f.fill=fills[fl].fill;if(bi>=0&&bi<borders.length)f.borders=borders[bi].borders;
                string align=attr(wchild(n,"alignment"),"horizontal");f.align=align=="left"?1:align=="center"?2:align=="right"?3:0;
                num_format(f,ni,codes.lookup(ni)??"");result.add(f);
            }
        } finally {delete d;}
        return result;
    }
    public static SheetDocument open(string path) throws Error {
        var files=wzip_read(path);var doc=new SheetDocument();
        string target="xl/worksheets/sheet1.xml";string rid="";
        Xml.Doc* wb=xml(files,"xl/workbook.xml");
        try {
            Xml.Node* root=wb->get_root_element();Xml.Node* sheets=wchild(root,"sheets");int count=0;
            for(Xml.Node* n=sheets==null?null:sheets->children;n!=null;n=n->next)if(n->type==Xml.ElementType.ELEMENT_NODE&&n->name=="sheet"){
                if(count++==0){rid=attr(n,"id");doc.sheet_name=attr(n,"name");}
            }
            if(count!=1)throw new SheetsFileError.UNSUPPORTED("This preview supports one worksheet per workbook. Multi-worksheet files are not opened to avoid losing data.");
            if(wchild(root,"definedNames")!=null||attr(wchild(root,"workbookPr"),"date1904")=="1")doc.requires_save_as=true;
        } finally {delete wb;}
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
        var styles=read_styles(files);
        Xml.Doc* sheet=xml(files,target);
        try {
            Xml.Node* root=sheet->get_root_element();Xml.Node* data=wchild(root,"sheetData");
            if(data==null)throw new SheetsFileError.INVALID("No worksheet data found.");
            foreach(string feature in new string[]{"mergeCells","drawing","conditionalFormatting","autoFilter","dataValidations","tableParts","hyperlinks","extLst"})
                if(wchild(root,feature)!=null)doc.requires_save_as=true;
            if(wchild(wchild(wchild(root,"sheetViews"),"sheetView"),"pane")!=null)doc.requires_save_as=true;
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
                if(attr(row,"hidden")=="1")doc.requires_save_as=true;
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
        var cells=new GenericArray<XlsxCell>();doc.each_cell((r,c,v)=>cells.add(new XlsxCell(r,c,v)));
        // Include a marker for rows containing only a custom height; never emit a fake cell.
        doc.each_row_size((i,v)=>cells.add(new XlsxCell(i,-1,new SheetCell())));
        cells.sort((a,b)=>a.row==b.row?a.col-b.col:a.row-b.row);
        var engine=new SheetsFormula(doc);
        var sheet=new StringBuilder(XML_HEAD+"<worksheet xmlns=\""+SHEET_NS+"\"><sheetFormatPr defaultRowHeight=\"18\"/>");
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
            }else if(!raw.has_prefix("'")&&(f==null||f.number_format!=SheetNumberFormat.TEXT)&&double.try_parse(raw,out n)&&!n.is_nan()&&n.is_infinity()==0)sheet.append("><v>"+n.to_string()+"</v></c>");
            else sheet.append(" t=\"inlineStr\"><is><t xml:space=\"preserve\">"+esc(raw.has_prefix("'")?raw.substring(1):raw)+"</t></is></c>");
        }
        if(row>=0)sheet.append("</row>");sheet.append("</sheetData></worksheet>");
        string st=XML_HEAD+"<styleSheet xmlns=\""+SHEET_NS+"\">"+
            "<numFmts count=\"%d\">%s</numFmts><fonts count=\"%d\">%s</fonts><fills count=\"%d\">%s</fills><borders count=\"%d\">%s</borders>".printf(ncount,nums.str,count,fonts.str,count+1,fills.str,count,borders.str)+
            "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>"+
            "<cellXfs count=\"%d\">%s</cellXfs>".printf(count,xfs.str)+"<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>";
        string types=XML_HEAD+"<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/></Types>";
        string rels=XML_HEAD+"<Relationships xmlns=\""+PKG_NS+"\"><Relationship Id=\"rId1\" Type=\""+REL_NS+"/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>";
        string wb=XML_HEAD+"<workbook xmlns=\""+SHEET_NS+"\" xmlns:r=\""+REL_NS+"\"><sheets><sheet name=\""+esc(doc.sheet_name==""?"Sheet1":doc.sheet_name)+"\" sheetId=\"1\" r:id=\"rId1\"/></sheets><calcPr fullCalcOnLoad=\"1\"/></workbook>";
        string wr=XML_HEAD+"<Relationships xmlns=\""+PKG_NS+"\"><Relationship Id=\"rId1\" Type=\""+REL_NS+"/worksheet\" Target=\"worksheets/sheet1.xml\"/><Relationship Id=\"rId2\" Type=\""+REL_NS+"/styles\" Target=\"styles.xml\"/></Relationships>";
        // Write a temporary sibling and replace only after the ZIP has closed successfully.
        string tmp=Path.build_filename(Path.get_dirname(path),".crimson-sheets-"+Uuid.string_random()+".tmp");
        try{
            var zip=new WZip(tmp);zip.add("[Content_Types].xml",types.data);zip.add("_rels/.rels",rels.data);zip.add("xl/workbook.xml",wb.data);zip.add("xl/_rels/workbook.xml.rels",wr.data);zip.add("xl/styles.xml",st.data);zip.add("xl/worksheets/sheet1.xml",sheet.str.data);zip.close();
            if(FileUtils.rename(tmp,path)!=0)throw new IOError.FAILED("Could not replace the workbook.");
        }finally{FileUtils.remove(tmp);}
    }
}
}
