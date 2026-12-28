// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;
int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/sheets/delimited-file", () => {
        try {
            var dir = DirUtils.make_tmp ("sheets-invalid-XXXXXX");
            var file = Path.build_filename (dir, "input.csv");
            FileUtils.set_data (file, { 65, 0, 66 });
            try { SheetsDelimited.open (file); assert_not_reached (); }
            catch (IOError.INVALID_DATA e) { }
            assert (FileUtils.chmod (file, 0640) == 0);
            SheetsDelimited.save (SheetsDelimited.parse ("Stock,4", ','), file);
            assert (SheetsDelimited.open (file).raw (0, 0) == "Stock");
            var info = File.new_for_path (file).query_info (FileAttribute.UNIX_MODE, 0);
            assert ((info.get_attribute_uint32 (FileAttribute.UNIX_MODE) & 0777) == 0640);
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/sheets/address", () => {
        int r,c;
        assert (SheetDocument.parse_address ("$ZZ$100000", out r, out c));
        assert (r == 99999 && c == 701);
        assert (SheetDocument.address (r,c) == "ZZ100000");
        assert (!SheetDocument.parse_address ("AAA1", out r, out c));
        assert (!SheetDocument.parse_address ("A0", out r, out c));
    });
    Test.add_func ("/sheets/sparse-undo", () => {
        var d = new SheetDocument ();
        d.begin_edit (); d.set_raw (0,0,"10"); d.set_raw (99999,701,"last"); d.end_edit ();
        assert (d.used_rows == 100000 && d.used_cols == 702);
        assert (d.undo ()); assert (d.used_rows == 0 && d.used_cols == 0);
        assert (d.redo ()); assert (d.raw (99999,701) == "last");
        var fmt = new SheetFormat (); fmt.bold = true; d.set_format (0,0,fmt);
        assert (d.cell (0,0).format.bold);
        assert (d.undo ()); assert (d.cell (0,0).format == null);
    });
    Test.add_func ("/sheets/formulas", () => {
        var d = new SheetDocument (); var e = new SheetsFormula (d);
        d.set_raw (0,0,"10"); d.set_raw (1,0,"20");
        d.set_raw (0,1,"=SUM(A1:A2)*2"); assert (e.evaluate (0,1).number == 60);
        d.set_raw (0,0,"30"); assert (e.evaluate (0,1).number == 100);
        assert (d.undo ()); assert (e.evaluate (0,1).number == 60);
        d.set_raw (1,1,"=1/0"); assert (e.evaluate (1,1).text == "#DIV/0!");
        d.set_raw (2,1,"=B3"); assert (e.evaluate (2,1).text == "#CIRC!");
        d.set_raw (3,1,"=2+3*4"); assert (e.evaluate (3,1).number == 14);
        d.set_raw (4,1,"=AVERAGE(A1:A2)"); assert (e.evaluate (4,1).number == 15);
        d.set_raw (5,1,"=50%*200"); assert (e.evaluate (5,1).number == 100);
        d.set_raw (6,1,"=UPPER(\"hello\")"); assert (e.evaluate (6,1).text == "HELLO");
    });
    Test.add_func ("/sheets/delimited", () => {
        try {
            var d=SheetsDelimited.parse("Name,Amount,Note\r\n\"A, B\",10,\"He said \"\"hi\"\"\"\r\nSecond,20,\"line one\nline two\"\r\n",',');
            assert(d.raw(1,0)=="A, B");assert(d.raw(1,2)=="He said \"hi\"");assert(d.raw(2,2)=="line one\nline two");
            d.set_raw(3,1,"=SUM(B2:B3)");
            var csv=SheetsDelimited.parse(SheetsDelimited.serialize(d,','),',');
            assert(csv.raw(3,1)=="30");assert(csv.raw(2,2)==d.raw(2,2));
            var tsv=SheetsDelimited.parse(SheetsDelimited.serialize(d,'\t'),'\t');assert(tsv.raw(1,0)=="A, B");assert(tsv.raw(3,1)=="30");
            assert(!csv.can_undo);
        }catch(Error e){Test.message("%s",e.message);Test.fail();}
    });
    Test.add_func ("/sheets/xlsx-roundtrip", () => {
        string? dir=null;
        try {
            dir=DirUtils.make_tmp("crimson-sheets-test-XXXXXX");string path=Path.build_filename(dir,"roundtrip.xlsx");
            var d=new SheetDocument();d.sheet_name="Budget & costs";
            d.set_raw(0,0,"Text & <symbols>");d.set_raw(1,0,"10");d.set_raw(2,0,"20");d.set_raw(3,0,"=SUM(A2:A3)");
            d.set_raw(1,1,"'0012");d.set_raw(99999,701,"far cell");
            var f=new SheetFormat();f.bold=true;f.italic=true;f.underline=true;f.color=0xff112233U;f.fill=0xff445566U;f.borders=15;f.align=3;f.number_format=SheetNumberFormat.CURRENCY;f.decimals=2;d.set_format(3,0,f);
            SheetsXlsx.save(d,path);var restored=SheetsXlsx.open(path);
            assert(restored.sheet_name==d.sheet_name);assert(restored.raw(0,0)==d.raw(0,0));assert(restored.raw(1,1)=="'0012");
            assert(restored.raw(3,0)=="=SUM(A2:A3)");assert(new SheetsFormula(restored).evaluate(3,0).number==30);assert(restored.raw(99999,701)=="far cell");
            var rf=restored.cell(3,0).format;assert(rf!=null&&rf.bold&&rf.italic&&rf.underline&&rf.color==f.color&&rf.fill==f.fill&&rf.borders==15&&rf.align==3&&rf.number_format==SheetNumberFormat.CURRENCY&&rf.decimals==2);
            assert(!restored.can_undo);assert(!restored.requires_save_as);
        }catch(Error e){Test.message("%s",e.message);Test.fail();}
        finally{if(dir!=null){FileUtils.remove(Path.build_filename(dir,"roundtrip.xlsx"));DirUtils.remove(dir);}}
    });
    Test.add_func ("/sheets/ods", () => {
        assert (SheetsOds.convert ("of:=SUM([.A1:.B$2];3)", "S") == "=SUM(A1:B$2,3)");
        assert (SheetsOds.convert ("of:=[$S.A1]&\"a;[b]\"", "S") == "=A1&\"a;[b]\"");
        assert (SheetsOds.convert ("of:=[$Other.A1]", "S") == null && SheetsOds.convert ("of:={1;2}", "S") == null);
        string? dir = null;
        try {
            dir = DirUtils.make_tmp ("crimson-ods-test-XXXXXX");
            var path = Path.build_filename (dir, "budget.ods");
            string head = """<o:document-content xmlns:o="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:t="urn:oasis:names:tc:opendocument:xmlns:table:1.0" xmlns:x="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:s="urn:oasis:names:tc:opendocument:xmlns:style:1.0" xmlns:f="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" xmlns:n="urn:oasis:names:tc:opendocument:xmlns:datastyle:1.0"><o:automatic-styles>
                <n:currency-style n:name="E"><n:number n:decimal-places="2" n:grouping="true"/><n:currency-symbol>€</n:currency-symbol></n:currency-style>
                <s:style s:name="base" s:family="table-cell"><s:text-properties f:font-weight="bold" f:color="#000000"/></s:style>
                <s:style s:name="money" s:family="table-cell" s:parent-style-name="base" s:data-style-name="E"><s:table-cell-properties f:background-color="#112233" f:border-top="0.06pt solid #000000"/></s:style>
                <s:style s:name="wide" s:family="table-column"><s:table-column-properties s:column-width="2in"/></s:style></o:automatic-styles><o:body><o:spreadsheet>""";
            string foot = "</o:spreadsheet></o:body></o:document-content>";
            string first = """<t:table t:name="Costs"><t:table-column t:style-name="wide"/><t:table-column t:number-columns-repeated="1023"/>
                <t:table-row><t:table-cell o:value-type="string"><x:p>Paper<x:s x:c="2"/>A4</x:p></t:table-cell><t:table-cell t:style-name="money" o:value-type="currency" o:value="1200.5"><x:p>1.200,50 €</x:p></t:table-cell><t:table-cell o:value-type="date" o:date-value="2024-02-29"/><t:table-cell t:number-columns-repeated="1021"/></t:table-row>
                <t:table-row t:number-rows-repeated="2" t:visibility="filter"><t:table-cell/><t:table-cell o:value-type="float" o:value="10"/></t:table-row>
                <t:table-row><t:table-cell/><t:table-cell t:formula="of:=SUM([.B1:.B3])" o:value-type="float" o:value="1220.5"/><t:table-cell t:formula="of:=NOSUCH([.B1])" o:value-type="float" o:value="7"/><t:table-cell o:value-type="string"><x:p>007</x:p></t:table-cell><t:table-cell t:formula="of:=[$Other.A1]" o:value-type="string"><x:p>there</x:p></t:table-cell></t:table-row>
                <t:table-row t:number-rows-repeated="1048572"><t:table-cell t:style-name="money" t:number-columns-repeated="1024"/></t:table-row></t:table>""";
            var content = head + first + "<t:table t:name=\"Other\"/>" + foot;
            var zip = new WZip (path);
            zip.add ("mimetype", "application/vnd.oasis.opendocument.spreadsheet".data, true);
            zip.add ("content.xml", content.data);
            zip.close ();
            var d = SheetsOds.open (path);
            assert (d.sheet_name == "Costs" && d.used_rows == 4 && d.column_width (0) == 192);
            assert (d.raw (0, 0) == "Paper  A4" && d.raw (0, 1) == "1200.5" && d.raw (0, 2) == "45351");
            var f = d.cell (0, 1).format;
            assert (f.bold && f.color == 0 && f.fill == 0xff112233U && f.borders == 2 && f.number_format == SheetNumberFormat.THOUSANDS && f.decimals == 2);
            assert (d.cell (0, 2).format.number_format == SheetNumberFormat.DATE);
            assert (d.raw (2, 1) == "10" && d.row_hidden (1) && d.row_hidden (2) && !d.row_hidden (3));
            assert (d.raw (3, 1) == "=SUM(B1:B3)" && new SheetsFormula (d).evaluate (3, 1).number == 1220.5);
            assert (d.raw (3, 2) == "7" && d.raw (3, 3) == "'007" && d.raw (3, 4) == "there");      // what it can't work out, as it was
            assert (d.requires_save_as && d.import_notice.contains ("first of its 2") && d.import_notice.contains ("formulas"));

            zip = new WZip (path);
            zip.add ("META-INF/manifest.xml", "<manifest><encryption-data/></manifest>".data);
            zip.close ();
            bool refused = false;
            try { SheetsOds.open (path); } catch (SheetsFileError e) { refused = e.message.contains ("password"); }
            assert (refused);
            content = head + "<t:table><t:table-row t:number-rows-repeated=\"200000\"><t:table-cell o:value-type=\"float\" o:value=\"1\"/></t:table-row></t:table>" + foot;
            zip = new WZip (path);
            zip.add ("content.xml", content.data);
            zip.close ();
            refused = false;
            try { SheetsOds.open (path); } catch (SheetsFileError.TOO_LARGE e) { refused = true; }
            assert (refused);
            FileUtils.remove (path);
        } catch (Error e) { Test.message ("%s", e.message); Test.fail (); }
        if (dir != null) DirUtils.remove (dir);
    });
    Test.add_func ("/sheets/lazy-logic", () => {
        var d=new SheetDocument();var e=new SheetsFormula(d);
        d.set_raw(0,0,"=IF(TRUE,42,1/0)");assert(e.evaluate(0,0).number==42);
        d.set_raw(0,0,"=IF(FALSE,A1,7)");assert(e.evaluate(0,0).number==7);
        d.set_raw(0,0,"=IFERROR(1/0,9)");assert(e.evaluate(0,0).number==9);
        d.set_raw(0,0,"=IFNA(#N/A,8)");assert(e.evaluate(0,0).number==8);
        d.set_raw(0,0,"=IFNA(1/0,8)");assert(e.evaluate(0,0).text=="#DIV/0!");
        d.set_raw(0,0,"=CHOOSE(2,1/0,5)");assert(e.evaluate(0,0).number==5);
        d.set_raw(0,0,"=AND(ISERROR(1/0),ISNUMBER(5),ISTEXT(\"x\"),ISBLANK(B1),NOT(FALSE()))");assert(e.evaluate(0,0).kind==SheetValueKind.BOOLEAN&&e.evaluate(0,0).number==1);
        d.set_raw(0,0,"=OR(FALSE(),TRUE())");assert(e.evaluate(0,0).number==1);
        d.set_raw(0,0,"=IF(TRUE,CONCAT(\"a,b\",\"c\"),0)");assert(e.evaluate(0,0).text=="a,bc");
    });
    Test.add_func ("/sheets/statistics-criteria-lookup", () => {
        var d=new SheetDocument();var e=new SheetsFormula(d);
        for(int i=0;i<4;i++){d.set_raw(i,0,(i+1).to_string());d.set_raw(i,1,((i+1)*10).to_string());}
        d.set_raw(0,2,"Apple");d.set_raw(1,2,"Apricot");d.set_raw(2,2,"Banana");d.set_raw(3,2,"Pear");
        string[] expressions={"MEDIAN(A1:A4)","STDEV(A1:A4)","LARGE(B1:B4,2)","SMALL(B1:B4,2)","SUMPRODUCT(A1:A4,B1:B4)","COUNTBLANK(A1:A6)","COUNTIF(C1:C4,\"A*\")","SUMIF(A1:A4,\">2\",B1:B4)","AVERAGEIF(A1:A4,\">2\",B1:B4)","COUNTIFS(A1:A4,\">1\",B1:B4,\"<=30\")","SUMIFS(B1:B4,A1:A4,\">1\",C1:C4,\"A*\")","VLOOKUP(3,A1:B4,2,FALSE)","INDEX(B1:B4,4)","MATCH(30,B1:B4,0)","ROWS(A1:B4)","COLUMNS(A1:B4)","ROW(B4)","COLUMN(B4)","ROW()","COLUMN()","HLOOKUP(10,A1:B2,2,FALSE)"};
        double[] expected={2.5,Math.sqrt(5.0/3),30,20,300,2,2,70,35,2,20,30,40,3,4,2,4,2,1,5,20};
        for(int i=0;i<expressions.length;i++){d.set_raw(0,4,"="+expressions[i]);var v=e.evaluate(0,4);Test.message("%s => %s",expressions[i],v.display());assert(v.kind==SheetValueKind.NUMBER&&Math.fabs(v.number-expected[i])<1e-9);}
    });
    Test.add_func ("/sheets/math-text-date", () => {
        var d=new SheetDocument();var e=new SheetsFormula(d);
        string[] expressions={"EXP(0)","LN(1)","LOG10(100)","LOG(8,2)","TRUNC(-1.29,1)","SIGN(-5)","ROUNDUP(-1.21,1)","ROUNDDOWN(1.29,1)","CEILING(11,5)","FLOOR(11,5)","RANDBETWEEN(5,5)","YEAR(DATE(2024,2,29))","MONTH(DATE(2024,2,29))","DAY(DATE(2024,2,29))","WEEKDAY(DATE(2024,2,29))","FIND(\"b\",\"abc\")","SEARCH(\"B\",\"abc\")"};
        double[] expected={1,0,2,3,-1.2,-1,-1.3,1.2,15,10,5,2024,2,29,5,2,2};
        for(int i=0;i<expressions.length;i++){d.set_raw(0,0,"="+expressions[i]);var v=e.evaluate(0,0);Test.message("%s => %s",expressions[i],v.display());assert(v.kind==SheetValueKind.NUMBER&&Math.fabs(v.number-expected[i])<1e-9);}
        string[] texts={"LEFT(\"abc\",2)","RIGHT(\"abc\",2)","MID(\"abcde\",2,3)","PROPER(\"hELLO wORLD\")","TRIM(\" a   b \")","SUBSTITUTE(\"a-a-a\",\"a\",\"b\",2)","REPT(\"ab\",3)","TEXT(1234.5,\"$#,##0.00\")","TEXT(DATE(2024,2,29),\"yyyy-mm-dd\")","CONCATENATE(\"a\",\"b\")"};
        string[] outputs={"ab","bc","bcd","Hello World","a b","a-b-a","ababab","$1,234.50","2024-02-29","ab"};
        for(int i=0;i<texts.length;i++){d.set_raw(0,0,"="+texts[i]);var v=e.evaluate(0,0);Test.message("%s => %s",texts[i],v.display());assert(v.kind==SheetValueKind.TEXT&&v.text==outputs[i]);}
        d.set_raw(0,0,"=EXACT(\"a\",\"A\")");assert(e.evaluate(0,0).kind==SheetValueKind.BOOLEAN&&e.evaluate(0,0).number==0);
    });
    Test.add_func ("/sheets/shift-formula", () => {
        assert(SheetsFormula.shift_formula("=A1+$B2+C$3+$D$4+SUM(A1:B2)+LOG10(100)+\"A1\"",2,1)=="=B3+$B4+D$3+$D$4+SUM(B3:C4)+LOG10(100)+\"A1\"");
        assert(SheetsFormula.shift_formula("=A1",-1,0)=="=#REF!");
        assert(SheetsFormula.shift_formula("=ZZ100000",1,0)=="=#REF!");
        assert(SheetsFormula.shift_formula("=1E3+A1",1,0)=="=1E3+A2");
    });
    Test.add_func ("/sheets/xlsx-shared", () => {
        string? dir=null;
        try{
            dir=DirUtils.make_tmp("crimson-shared-test-XXXXXX");string path=Path.build_filename(dir,"shared.xlsx");
            SheetsXlsx.save(new SheetDocument(),path);
            var entries=wzip_read(path);
            var sheet="<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData><row r=\"1\"><c r=\"A1\"><v>10</v></c><c r=\"B1\"><f t=\"shared\" si=\"0\" ref=\"B1:B2\">A1*2+$A$1</f><v>30</v></c></row><row r=\"2\"><c r=\"A2\"><v>20</v></c><c r=\"B2\"><f t=\"shared\" si=\"0\"/><v>50</v></c></row></sheetData></worksheet>";
            var zip=new WZip(path);
            foreach(string key in entries.get_keys()){if(key=="xl/worksheets/sheet1.xml")zip.add(key,sheet.data);else zip.add(key,entries.lookup(key).get_data());}
            zip.close();
            var d=SheetsXlsx.open(path);assert(d.raw(0,1)=="=A1*2+$A$1");assert(d.raw(1,1)=="=A2*2+$A$1");assert(new SheetsFormula(d).evaluate(1,1).number==50);
        }catch(Error e){Test.message("%s",e.message);Test.fail();}
        finally{if(dir!=null){FileUtils.remove(Path.build_filename(dir,"shared.xlsx"));DirUtils.remove(dir);}}
    });
    Test.add_func ("/sheets/grid-sizes", () => {
        var d=new SheetDocument();
        assert(d.column_width(0)==96&&d.row_height(0)==24);
        d.begin_edit();d.set_size(true,0,150);d.set_size(false,2,48);d.end_edit();
        assert(d.column_offset(0,2)==246&&d.row_offset(0,3)==96);
        assert(d.undo());assert(d.column_width(0)==96&&d.row_height(2)==24);
        assert(d.redo());assert(d.column_width(0)==150&&d.row_height(2)==48);
        d.reset_sizes();assert(d.column_width(0)==96&&d.row_height(2)==24);
        assert(d.undo());assert(d.column_width(0)==150&&d.row_height(2)==48);
    });
    Test.add_func ("/sheets/fill", () => {
        var d=new SheetDocument();var f=new SheetFormat();f.bold=true;
        d.set_raw(0,0,"2");d.set_raw(1,0,"4");d.set_format(0,0,f);
        assert(d.fill(0,0,1,0,0,0,5,0));
        assert(d.raw(2,0)=="6"&&d.raw(5,0)=="12"&&d.cell(2,0).format.bold);
        assert(d.undo());assert(d.raw(2,0)=="");assert(d.redo());
        d.set_raw(0,1,"=A1+$A$1");assert(d.fill(0,1,0,1,0,1,2,1));
        assert(d.raw(2,1)=="=A3+$A$1");
        d.set_raw(0,2,"Item009");assert(d.fill(0,2,0,2,0,2,2,2));
        assert(d.raw(1,2)=="Item010"&&d.raw(2,2)=="Item011");
        d.set_raw(5,3,"10");d.set_raw(5,4,"20");assert(d.fill(5,3,5,4,5,1,5,4));
        assert(d.raw(5,1)=="-10"&&d.raw(5,2)=="0");
        d.set_raw(7,0,"7");assert(d.fill(7,0,7,0,7,0,9,0,false));assert(d.raw(9,0)=="7");
    });
    Test.add_func ("/sheets/clipboard-block", () => {
        var d=new SheetDocument();var f=new SheetFormat();f.italic=true;
        d.set_raw(0,0,"=B1+$A$9");d.set_format(0,0,f);d.set_raw(3,3,"old");d.set_raw(3,4,"clear me");
        var block=new SheetBlock(d,0,0,0,1);
        assert(block.paste(d,3,3));
        assert(d.raw(3,3)=="=E4+$A$9"&&d.cell(3,3).format.italic&&d.raw(3,4)=="");
        assert(d.undo());assert(d.raw(3,3)=="old"&&d.raw(3,4)=="clear me");
        assert(block.paste(d,5,5,false));assert(d.raw(5,5)=="=B1+$A$9");
        var other=new SheetDocument();assert(block.paste(other,1,1));assert(other.raw(1,1)=="=C2+$A$9");
        assert(!block.paste(other,0,701));
        d.clear_range(0,0,99999,701);assert(d.raw(0,0)==""&&d.cell(0,0).format.italic);
    });
    Test.add_func ("/sheets/xlsx-sizes", () => {
        string? dir=null;
        try{
            dir=DirUtils.make_tmp("crimson-sizes-test-XXXXXX");string path=Path.build_filename(dir,"sizes.xlsx");
            var d=new SheetDocument();d.set_raw(1,1,"value");d.set_size(true,1,180);d.set_size(true,5,71);
            d.set_size(false,1,42);d.set_size(false,90,66);
            SheetsXlsx.save(d,path);var loaded=SheetsXlsx.open(path);
            assert(loaded.column_width(1)==180&&loaded.column_width(5)==71);
            assert(loaded.row_height(1)==42&&loaded.row_height(90)==66);
            assert(loaded.raw(1,1)=="value"&&!loaded.requires_save_as&&!loaded.can_undo);
        }catch(Error e){Test.message("%s",e.message);Test.fail();}
        finally{if(dir!=null){FileUtils.remove(Path.build_filename(dir,"sizes.xlsx"));DirUtils.remove(dir);}}
    });
    Test.add_func ("/sheets/typed-entry", () => {
        var d=new SheetDocument();var e=new SheetsFormula(d);
        d.enter(0,0,"12.50%");assert(d.cell(0,0).format.number_format==SheetNumberFormat.PERCENT&&d.cell(0,0).format.decimals==2);
        assert(Math.fabs(e.evaluate(0,0).number-0.125)<1e-12);
        d.enter(0,1,"-$1,234.50");assert(d.cell(0,1).format.number_format==SheetNumberFormat.CURRENCY&&e.evaluate(0,1).number==-1234.5);
        d.enter(0,2,"2024-02-29");assert(d.cell(0,2).format.number_format==SheetNumberFormat.DATE&&e.evaluate(0,2).number==45351);
        d.enter(1,2,"2/29/2024");assert(e.evaluate(1,2).number==45351);
        d.enter(2,2,"2023-02-29");assert(e.evaluate(2,2).kind==SheetValueKind.TEXT);
        d.enter(0,3,"1,250");assert(e.evaluate(0,3).number==1250);
        d.enter(1,3,"1,2");assert(e.evaluate(1,3).kind==SheetValueKind.TEXT);
        d.enter(0,4,"'00123");assert(e.evaluate(0,4).text=="00123");
        var f=new SheetFormat();f.number_format=SheetNumberFormat.TEXT;d.set_format(0,5,f);
        d.enter(0,5,"00123");assert(e.evaluate(0,5).kind==SheetValueKind.TEXT&&e.evaluate(0,5).text=="00123");
        d.enter(1,5,"=2+3");assert(e.evaluate(1,5).number==5);
        d.set_format(1,5,f);assert(e.evaluate(1,5).number==5);
        d.enter(0,5,"=2+3");assert(e.evaluate(0,5).kind==SheetValueKind.TEXT&&e.evaluate(0,5).text=="=2+3");
        assert(d.undo());assert(e.evaluate(0,5).text=="00123");
        uint colour=0;assert(SheetDisplay.parse_hex("#000000",out colour)&&colour==0xff000000U);
        assert(SheetDisplay.parse_hex("a1B2c3",out colour)&&colour==0xffa1b2c3U);
        assert(!SheetDisplay.parse_hex("#123",out colour)&&!SheetDisplay.parse_hex("zzzzzz",out colour));
    });
    Test.add_func ("/sheets/number-display", () => {
        var d=new SheetDocument();var e=new SheetsFormula(d);var f=new SheetFormat();
        d.enter(0,0,"-$1,234.50");assert(SheetDisplay.formatted(e.evaluate(0,0),d.cell(0,0).format)=="-$1,234.50");
        d.enter(0,1,"12.50%");assert(SheetDisplay.formatted(e.evaluate(0,1),d.cell(0,1).format)=="12.50%");
        d.enter(0,2,"2024-02-29");assert(SheetDisplay.formatted(e.evaluate(0,2),d.cell(0,2).format)=="2024-02-29");
        f.number_format=SheetNumberFormat.THOUSANDS;f.decimals=0;assert(SheetDisplay.formatted(new SheetValue.numeric(1234567),f)=="1,234,567");
        f.number_format=SheetNumberFormat.NUMBER;f.decimals=3;assert(SheetDisplay.formatted(new SheetValue.numeric(-12.5),f)=="-12.500");
        f.number_format=SheetNumberFormat.GENERAL;assert(SheetDisplay.formatted(new SheetValue.numeric(1.5),f)=="1.500");
        try{
            string csv=SheetsDelimited.serialize(d,',');assert(csv=="\"-$1,234.50\",12.50%,2024-02-29\r\n");
            var restored=SheetsDelimited.parse(csv,',');var eval=new SheetsFormula(restored);
            assert(eval.evaluate(0,0).number==-1234.5&&eval.evaluate(0,1).number==0.125&&eval.evaluate(0,2).number==45351);
            assert(!restored.can_undo);
        }catch(Error err){Test.message("%s",err.message);Test.fail();}
    });
    Test.add_func ("/sheets/borders", () => {
        var d=new SheetDocument();var f=new SheetFormat();f.bold=true;d.set_format(0,0,f);
        assert(d.set_borders(0,0,2,2,"outline"));
        assert(d.cell(0,0).format.borders==3&&d.cell(0,0).format.bold);
        assert(d.cell(0,1).format.borders==2&&d.cell(0,2).format.borders==6);
        assert(d.cell(1,0).format.borders==1&&d.cell(1,1)==null&&d.cell(1,2).format.borders==4);
        assert(d.cell(2,0).format.borders==9&&d.cell(2,1).format.borders==8&&d.cell(2,2).format.borders==12);
        assert(d.set_borders(0,0,2,2,"top"));assert(d.cell(2,2).format.borders==14);
        assert(d.undo());assert(d.cell(2,2).format.borders==12);
        assert(d.set_borders(0,0,2,2,"none"));assert(d.cell(0,0).format.bold&&d.cell(0,0).format.borders==0&&d.cell(2,2)==null);
        assert(d.undo());assert(d.cell(2,2).format.borders==12);
    });
    Test.add_func ("/sheets/xlsx-formatting", () => {
        string? dir=null;
        try{
            dir=DirUtils.make_tmp("crimson-format-test-XXXXXX");string path=Path.build_filename(dir,"formats.xlsx");
            var d=new SheetDocument();var f=new SheetFormat();f.color=0xff000000U;f.fill=0xffe5dbffU;f.bold=true;f.italic=true;f.underline=true;f.align=2;f.borders=9;f.number_format=SheetNumberFormat.THOUSANDS;f.decimals=0;
            d.set_raw(0,0,"1234");d.set_format(0,0,f);
            d.enter(0,1,"12.50%");d.enter(0,2,"2024-02-29");
            f.number_format=SheetNumberFormat.TEXT;f.decimals=-1;d.set_format(0,3,f);d.enter(0,3,"00123");
            d.set_raw(0,4,"42");d.set_format(0,4,f);
            d.enter(0,5,"$1234");f.number_format=SheetNumberFormat.CURRENCY;f.decimals=0;d.set_format(0,5,f);
            SheetsXlsx.save(d,path);var loaded=SheetsXlsx.open(path);var e=new SheetsFormula(loaded);
            var fmt=loaded.cell(0,0).format;
            assert(fmt.color==0xff000000U&&fmt.fill==0xffe5dbffU&&fmt.bold&&fmt.italic&&fmt.underline&&fmt.align==2&&fmt.borders==9&&fmt.decimals==0);
            assert(SheetDisplay.formatted(e.evaluate(0,0),fmt)=="1,234");
            assert(SheetDisplay.formatted(e.evaluate(0,1),loaded.cell(0,1).format)=="12.50%");
            assert(SheetDisplay.formatted(e.evaluate(0,2),loaded.cell(0,2).format)=="2024-02-29");
            assert(e.evaluate(0,3).kind==SheetValueKind.TEXT&&e.evaluate(0,3).text=="00123");
            assert(e.evaluate(0,4).kind==SheetValueKind.NUMBER&&e.evaluate(0,4).number==42);
            assert(SheetDisplay.formatted(e.evaluate(0,5),loaded.cell(0,5).format)=="$1,234");
            assert(!loaded.requires_save_as);
        }catch(Error err){Test.message("%s",err.message);Test.fail();}
        finally{if(dir!=null){FileUtils.remove(Path.build_filename(dir,"formats.xlsx"));DirUtils.remove(dir);}}
    });
    Test.add_func ("/sheets/xlsx-style-import", () => {
        string? dir=null;
        try{
            dir=DirUtils.make_tmp("crimson-style-import-XXXXXX");string path=Path.build_filename(dir,"styles.xlsx");
            var d=new SheetDocument();var f=new SheetFormat();f.color=0xff112233U;f.fill=0xff445566U;
            d.set_raw(0,0,"Sample");d.set_format(0,0,f);SheetsXlsx.save(d,path);
            var entries=wzip_read(path);
            string styles=wbytes_text(entries.lookup("xl/styles.xml")).replace("rgb=\"FF112233\"","theme=\"4\"").replace("rgb=\"FF445566\"","indexed=\"10\"");
            string theme="<a:theme xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><a:themeElements><a:clrScheme name=\"Test\"><a:accent1><a:srgbClr val=\"123456\"/></a:accent1></a:clrScheme></a:themeElements></a:theme>";
            for(int pass=0;pass<2;pass++){
                var zip=new WZip(path);
                string xml=pass==0?styles:styles.replace("theme=\"4\"","theme=\"4\" tint=\"0.5\"");
                foreach(string key in entries.get_keys()){
                    if(key=="xl/styles.xml")zip.add(key,xml.data);else zip.add(key,entries.lookup(key).get_data());
                }
                zip.add("xl/theme/theme1.xml",theme.data);zip.close();
                var loaded=SheetsXlsx.open(path);var fmt=loaded.cell(0,0).format;
                assert(fmt.fill==0xffff0000U);
                if(pass==0){assert(fmt.color==0xff123456U&&!loaded.requires_save_as);}
                else{assert(fmt.color!=0xff123456U&&loaded.requires_save_as);}
            }
        }catch(Error err){Test.message("%s",err.message);Test.fail();}
        finally{if(dir!=null){FileUtils.remove(Path.build_filename(dir,"styles.xlsx"));DirUtils.remove(dir);}}
    });
    Test.add_func ("/sheets/sort", () => {
        var d=new SheetDocument();
        d.set_raw(0,0,"Name");d.set_raw(0,1,"Amount");d.set_raw(0,2,"Formula");
        d.set_raw(1,0,"Alpha");d.set_raw(1,1,"20");d.set_raw(1,2,"=B2*2");
        d.set_raw(2,0,"Beta");d.set_raw(2,1,"3");
        d.set_raw(3,0,"Gamma");d.set_raw(3,1,"20");
        d.set_raw(4,0,"Delta");d.set_raw(4,1,"");
        var f=new SheetFormat();f.bold=true;f.fill=0xffc5f6faU;d.set_format(1,0,f);
        assert(d.looks_like_header(0,0,2,4));
        assert(d.sort_rows(1,4,0,2,1,true));
        assert(d.raw(0,0)=="Name"&&d.raw(1,0)=="Beta"&&d.raw(2,0)=="Alpha"&&d.raw(3,0)=="Gamma"&&d.raw(4,0)=="Delta");
        assert(d.cell(2,0).format.bold&&d.cell(2,0).format.fill==0xffc5f6faU&&d.raw(2,2)=="=B2*2");
        assert(d.undo());assert(d.raw(1,0)=="Alpha"&&d.raw(1,2)=="=B2*2");
        assert(d.redo());assert(d.raw(1,0)=="Beta");
        assert(d.sort_rows(1,4,0,2,1,false));
        assert(d.raw(1,0)=="Alpha"&&d.raw(2,0)=="Gamma"&&d.raw(3,0)=="Beta"&&d.raw(4,0)=="Delta");
        assert(d.sort_rows(1,4,0,2,0,true));
        assert(d.raw(1,0)=="Alpha"&&d.raw(2,0)=="Beta"&&d.raw(3,0)=="Delta"&&d.raw(4,0)=="Gamma");
    });
    Test.add_func ("/sheets/filter", () => {
        var d=new SheetDocument();d.set_raw(0,0,"Heading");d.set_raw(1,0,"Apple");d.set_raw(2,0,"apricot");d.set_raw(3,0,"Banana");d.set_raw(4,0,"12");d.set_raw(5,0,"3");d.set_raw(6,1,"Other");
        d.set_size(false,2,48);
        assert(d.apply_filter(0,"contains","AP",1,6)==4);
        assert(!d.row_hidden(0)&&!d.row_hidden(1)&&!d.row_hidden(2)&&d.row_hidden(3)&&d.row_hidden(4)&&d.row_hidden(5)&&d.row_hidden(6));
        assert(d.next_visible_row(3)==7&&d.next_visible_row(6,-1)==2);
        assert(d.visible_row_offset(1,7)==72);
        assert(d.apply_filter(0,"equals","a*",1,6)==4);
        assert(d.apply_filter(0,">","5",1,6)==5&&!d.row_hidden(4)&&d.row_hidden(5));
        assert(d.apply_filter(0,"<","5",1,6)==5&&!d.row_hidden(5));
        assert(d.apply_filter(0,"blank","",1,6)==5&&!d.row_hidden(6));
        assert(d.apply_filter(0,"not blank","",1,6)==1&&d.row_hidden(6));
        assert(d.apply_filter(0,"not equal","Apple",1,6)==1&&d.row_hidden(1));
        assert(d.undo()&&d.hidden_count==1&&d.row_hidden(6));
        assert(d.redo()&&d.row_hidden(1));
        d.clear_filter();assert(d.hidden_count==0&&d.visible_row_height(2)==48);
        assert(d.undo()&&d.hidden_count==1);
        assert(d.sort_rows(1,6,0,1,0,true)&&d.hidden_count==0);
        assert(d.undo()&&d.hidden_count==1&&d.row_hidden(1));
    });
    Test.add_func ("/sheets/freeze", () => {
        var d=new SheetDocument();d.freeze(1,0);assert(d.frozen_rows==1&&d.frozen_cols==0);
        d.freeze(1,2);assert(d.frozen_rows==1&&d.frozen_cols==2);
        d.freeze(0,0);assert(d.frozen_rows==0&&d.frozen_cols==0);
        assert(d.undo()&&d.frozen_rows==1&&d.frozen_cols==2);
        assert(d.undo()&&d.frozen_rows==1&&d.frozen_cols==0);
        assert(d.redo()&&d.frozen_cols==2);
        d.set_raw(2,0,"20");d.set_raw(3,0,"3");
        assert(d.apply_filter(0,">","10",2,3)==1);
        assert(d.frozen_rows==1&&d.frozen_cols==2&&d.row_hidden(3));
        d.freeze(2,1);assert(d.row_hidden(3));
        assert(d.undo()&&d.frozen_rows==1&&d.frozen_cols==2&&d.row_hidden(3));
    });
    Test.add_func ("/sheets/xlsx-layout", () => {
        string? dir=null;
        try{
            dir=DirUtils.make_tmp("crimson-layout-test-XXXXXX");string path=Path.build_filename(dir,"layout.xlsx");
            var d=new SheetDocument();d.set_raw(0,0,"Heading");d.set_raw(1,0,"Keep");d.set_raw(2,0,"Hide");d.set_size(false,2,47);
            d.freeze(1,2);assert(d.apply_filter(0,"equals","Keep",1,5)==4);
            SheetsXlsx.save(d,path);var loaded=SheetsXlsx.open(path);
            assert(loaded.frozen_rows==1&&loaded.frozen_cols==2);
            assert(loaded.hidden_count==4&&!loaded.row_hidden(1)&&loaded.row_hidden(2)&&loaded.row_hidden(5));
            assert(loaded.row_height(2)==47&&loaded.visible_row_height(2)==0&&loaded.raw(2,0)=="Hide");
            assert(!loaded.requires_save_as&&!loaded.can_undo);
            loaded.clear_filter();assert(loaded.visible_row_height(2)==47&&loaded.hidden_count==0);
            assert(loaded.undo()&&loaded.hidden_count==4);
        }catch(Error err){Test.message("%s",err.message);Test.fail();}
        finally{if(dir!=null){FileUtils.remove(Path.build_filename(dir,"layout.xlsx"));DirUtils.remove(dir);}}
    });
    Test.add_func ("/sheets/chart-data", () => {
        var d=new SheetDocument();
        d.set_raw(0,0,"Item");d.set_raw(0,1,"Quantity");d.set_raw(0,2,"Total");d.set_raw(0,3,"Notes");
        d.set_raw(1,0,"Paper");d.set_raw(1,1,"10");d.set_raw(1,2,"=B2*2");d.set_raw(1,3,"Text");
        d.set_raw(2,0,"Pens");d.set_raw(2,1,"3");d.set_raw(2,2,"=B3*2");
        d.set_raw(3,0,"Folders");d.set_raw(3,2,"-5");
        var chart=SheetChartData.from_range(d,0,0,3,3);
        assert(chart!=null&&chart.categories.length==3&&chart.series.length==2);
        assert(chart.categories[0]=="Paper"&&chart.categories[2]=="Folders");
        assert(chart.series[0].name=="Quantity"&&chart.series[1].name=="Total");
        assert(chart.series[0].values[0]==10&&chart.series[0].values[2]==0);
        assert(chart.series[1].values[0]==20&&chart.series[1].values[1]==6&&chart.series[1].values[2]==-5);
        d.set_raw(1,1,"99");assert(chart.series[0].values[0]==10);
        assert(SheetChartData.from_range(d,0,3,3,3)==null);
        assert(SheetChartData.from_range(d,2,1,1,1)==null);
    });
    Test.add_func ("/sheets/chart-region", () => {
        var d=new SheetDocument();
        for(int r=3;r<=5;r++)for(int c=2;c<=4;c++)d.set_raw(r,c,(r+c).to_string());
        d.set_raw(30,10,"far");
        int r1,c1,r2,c2;SheetChartData.region(d,4,3,out r1,out c1,out r2,out c2);
        assert(r1==3&&c1==2&&r2==5&&c2==4);
        var chart=SheetChartData.from_range(d,r1,c1,r2,c2);
        assert(chart!=null&&chart.categories[0]=="1"&&chart.series.length==3&&chart.series[0].name=="Series 1");
        SheetChartData.region(d,0,0,out r1,out c1,out r2,out c2);
        assert(r1==0&&c1==0&&r2==30&&c2==10);
        var big=new SheetDocument();big.set_raw(0,0,"1");
        var limited=SheetChartData.from_range(big,0,0,99999,0);
        assert(limited!=null&&limited.truncated&&limited.categories.length==2001);
    });
    Test.add_func ("/sheets/chart-scale-pie", () => {
        var d=new SheetDocument();d.set_raw(0,0,"-5");d.set_raw(1,0,"15");d.set_raw(2,0,"5");
        var data=SheetChartData.from_range(d,0,0,2,0);assert(data!=null);
        var scale=new SheetChartScale(data);
        assert(scale.fraction(-5)>=0&&scale.fraction(15)<=1&&scale.fraction(0)>0&&scale.fraction(0)<1);
        assert(scale.tick_count>1&&scale.tick_count<20);
        double[] shares=data.pie_fractions();
        assert(shares[0]==0&&Math.fabs(shares[1]-0.75)<1e-10&&Math.fabs(shares[2]-0.25)<1e-10);
        d.set_raw(0,0,"0");d.set_raw(1,0,"0");d.set_raw(2,0,"0");
        data=SheetChartData.from_range(d,0,0,2,0);scale=new SheetChartScale(data);
        assert(scale.hi>scale.lo&&scale.tick_count>1&&data.pie_fractions()[0]==0);
        d.set_raw(0,0,"1e308");d.set_raw(1,0,"1e308");d.set_raw(2,0,"-1e308");
        data=SheetChartData.from_range(d,0,0,2,0);scale=new SheetChartScale(data);shares=data.pie_fractions();
        assert(!scale.fraction(1e308).is_nan()&&Math.fabs(shares[0]-0.5)<1e-10&&shares[2]==0);
    });
    Test.add_func ("/sheets/embedded-chart", () => {
        var d=new SheetDocument();d.set_raw(0,0,"Item");d.set_raw(0,1,"Amount");
        d.set_raw(1,0,"Paper");d.set_raw(1,1,"10");d.set_raw(2,0,"Pens");d.set_raw(2,1,"20");
        var chart=new SheetEmbeddedChart(0,0,2,1,0,3,SheetChartKind.COLUMN,"Sales");
        assert(d.add_chart(chart)&&d.chart_count==1);
        assert(chart.data_for(d).series[0].values[0]==10);
        d.set_raw(1,1,"42");assert(chart.data_for(d).series[0].values[0]==42);
        assert(d.update_chart(0,chart.with_layout(4,5,640,400)));
        assert(d.chart_at(0).row==4&&d.chart_at(0).col==5&&d.chart_at(0).width==640);
        assert(d.undo()&&d.chart_at(0).row==0&&d.chart_at(0).width==480);
        assert(d.redo()&&d.chart_at(0).row==4);
        assert(d.update_chart(0,d.chart_at(0).with_style(SheetChartKind.PIE,"New title")));
        assert(d.chart_at(0).kind==SheetChartKind.PIE&&d.chart_at(0).title=="New title");
        assert(d.remove_chart(0)&&d.chart_count==0);
        assert(d.undo()&&d.chart_count==1&&d.chart_at(0).title=="New title");
        assert(d.redo()&&d.chart_count==0);
    });
    Test.add_func ("/sheets/xlsx-embedded-chart", () => {
        string? dir=null;
        try{
            dir=DirUtils.make_tmp("crimson-chart-test-XXXXXX");string path=Path.build_filename(dir,"charts.xlsx");
            var d=new SheetDocument();d.sheet_name="Sales & profit";
            d.set_raw(0,0,"Name");d.set_raw(0,1,"Amount");d.set_raw(1,0,"Paper");d.set_raw(1,1,"42");d.set_raw(2,0,"Pens");d.set_raw(2,1,"10");
            for(int i=0;i<4;i++)assert(d.add_chart(new SheetEmbeddedChart(0,0,2,1,i*15,3,(SheetChartKind)i,"Chart & "+i.to_string(),600,360)));
            SheetsXlsx.save(d,path);
            var files=wzip_read(path);
            assert(files.contains("xl/drawings/drawing1.xml")&&files.contains("xl/worksheets/_rels/sheet1.xml.rels")&&files.contains("xl/drawings/_rels/drawing1.xml.rels"));
            string first=wbytes_text(files.lookup("xl/charts/chart1.xml"));
            assert(first.contains("<c:barChart>")&&first.contains("<c:numRef>")&&first.contains("$B$2:$B$3"));
            assert(wbytes_text(files.lookup("xl/charts/chart3.xml")).contains("<c:lineChart>"));
            assert(wbytes_text(files.lookup("xl/charts/chart4.xml")).contains("<c:pieChart>"));
            var restored=SheetsXlsx.open(path);
            assert(!restored.requires_save_as&&!restored.can_undo&&restored.chart_count==4);
            for(int i=0;i<4;i++){
                var chart=restored.chart_at(i);
                assert(chart.kind==(SheetChartKind)i&&chart.title=="Chart & "+i.to_string());
                assert(chart.row==i*15&&chart.col==3&&chart.width==600&&chart.height==360);
                assert(chart.data_for(restored).series[0].values[0]==42);
            }
            restored.set_raw(1,1,"100");assert(restored.chart_at(0).data_for(restored).series[0].values[0]==100);
        }catch(Error err){Test.message("%s",err.message);Test.fail();}
        finally{if(dir!=null){FileUtils.remove(Path.build_filename(dir,"charts.xlsx"));DirUtils.remove(dir);}}
    });
    Test.add_func ("/sheets/refuse-hidden-second-worksheet", () => {
        try {
            var dir = DirUtils.make_tmp ("sheets-protected-XXXXXX");
            var path = Path.build_filename (dir, "multiple.xlsx");
            var zip = new WZip (path);
            zip.add ("xl/workbook.xml", """<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheets>
                <sheet name="Budget" sheetId="1"/><sheet name="Notes" sheetId="2" state="hidden"/>
                </sheets></workbook>""".data);
            zip.add ("xl/worksheets/sheet1.xml", "<worksheet><sheetData/></worksheet>".data);
            zip.add ("xl/worksheets/sheet2.xml", "<worksheet><sheetData/></worksheet>".data);
            zip.close ();
            uint8[] before, after;
            FileUtils.get_data (path, out before);
            try {
                SheetsXlsx.open (path);
                error ("Opened a workbook with a hidden second sheet");
            } catch (SheetsFileError.UNSUPPORTED e) {
                assert (e.message.contains ("one worksheet"));
            }
            try {
                SheetsXlsx.save (new SheetDocument (), path);
                error ("Overwrote a workbook with a hidden second sheet");
            } catch (SheetsFileError.UNSUPPORTED e) {
                assert (e.message.contains ("one worksheet"));
            }
            FileUtils.get_data (path, out after);
            assert (before.length == after.length && Memory.cmp (before, after, before.length) == 0);
            FileUtils.remove (path);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    return Test.run ();
}
