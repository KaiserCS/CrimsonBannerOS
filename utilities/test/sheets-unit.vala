// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;
int main (string[] args) {
    Test.init (ref args);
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
    return Test.run ();
}
