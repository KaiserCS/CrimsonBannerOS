// SPDX-License-Identifier: GPL-3.0-or-later
// CSV and TSV exchange. Delimited files export calculated values, matching the legacy Sheets editor.
namespace Utility {
public errordomain SheetsFileError { INVALID, UNSUPPORTED, TOO_LARGE }
public class SheetsDelimited : Object {
    public static SheetDocument parse (owned string text, char delimiter, bool infer = true) throws Error {
        if (text.has_prefix ("﻿")) text = text.substring (3);
        if (!text.validate ()) throw new SheetsFileError.INVALID ("The file is not valid UTF-8.");
        var doc = new SheetDocument ();
        var field = new StringBuilder ();
        bool quoted = false;
        bool closed = false;
        int r = 0;
        int c = 0;
        for (int i = 0; i < text.length; i++) {
            char ch = text[i];
            if (quoted) {
                if (ch == '"') {
                    if (i+1 < text.length && text[i+1] == '"') { field.append_c ('"'); i++; }
                    else { quoted = false; closed = true; }
                } else field.append_c (ch);
                continue;
            }
            if (ch == delimiter || ch == '\r' || ch == '\n') {
                store (doc,r,c,field.str,infer); field.truncate (0); closed = false;
                if (ch == delimiter) c++;
                else { r++; c = 0; if (ch == '\r' && i+1 < text.length && text[i+1] == '\n') i++; }
                continue;
            }
            if (closed) throw new SheetsFileError.INVALID ("Unexpected text after a quoted field in row %d.",r+1);
            if (ch == '"' && field.len == 0) quoted = true;
            else field.append_c (ch);
        }
        if (quoted) throw new SheetsFileError.INVALID ("Unclosed quoted field in row %d.",r+1);
        if (field.len > 0 || closed || c > 0) store (doc,r,c,field.str,infer);
        return doc;
    }
    private static void store (SheetDocument doc,int r,int c,string raw,bool infer) throws Error {
        if (!SheetDocument.valid (r,c)) throw new SheetsFileError.TOO_LARGE ("The file exceeds Sheets' 100,000 rows or 702 columns.");
        if (raw != "") doc.load_cell (r,c,infer?SheetDisplay.typed(raw):new SheetCell(raw));
    }
    private static string quote (string value,char delimiter) {
        if (value.index_of_char (delimiter) >= 0 || value.contains ("\"") || value.contains ("\r") || value.contains ("\n"))
            return "\"" + value.replace ("\"","\"\"") + "\"";
        return value;
    }
    public static string serialize (SheetDocument doc,char delimiter) throws Error {
        // A sparse far-away cell can make a rectangular text export enormous.
        if ((int64)doc.used_rows * doc.used_cols > 10000000)
            throw new SheetsFileError.TOO_LARGE ("The rectangular text export is too large; use XLSX instead.");
        var b = new StringBuilder ();
        var engine = new SheetsFormula (doc);
        for (int r=0;r<doc.used_rows;r++) {
            for (int c=0;c<doc.used_cols;c++) {
                if (c>0) b.append_c (delimiter);
                var cell=doc.cell(r,c);
                b.append (quote (SheetDisplay.formatted(engine.evaluate(r,c),cell!=null?cell.format:null),delimiter));
            }
            b.append ("\r\n");
        }
        return b.str;
    }
    public static SheetDocument open (string path) throws Error {
        string text; FileUtils.get_contents (path,out text);
        return parse (text,path.down ().has_suffix (".csv")?',':'\t');
    }
    public static void save (SheetDocument doc,string path) throws Error {
        string text = serialize (doc,path.down ().has_suffix (".csv")?',':'\t');
        File.new_for_path (path).replace_contents (text.data,null,false,FileCreateFlags.NONE,null);
    }
}
}
