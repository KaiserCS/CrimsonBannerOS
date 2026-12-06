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
    return Test.run ();
}
