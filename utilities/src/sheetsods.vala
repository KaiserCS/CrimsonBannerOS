// SPDX-License-Identifier: GPL-3.0-or-later
// Opens OpenDocument spreadsheets (.ods, from LibreOffice and others). They are saved as XLSX: what Sheets can't
// show is left out, so nothing is ever written over the original.
namespace Utility {

public class SheetsOds : Object {
    // a style as the file gives it: its own properties over its parent's, and how its numbers are written
    private class Style : Object {
        public string parent = "";
        public string data = "";
        public HashTable<string, string> props = new HashTable<string, string> (str_hash, str_equal);
    }

    private const int MAX_CELLS = 2000000;      // a repeated cell can stand for millions
    private SheetDocument doc = new SheetDocument ();
    private HashTable<string, Style> styles = new HashTable<string, Style> (str_hash, str_equal);
    private HashTable<string, SheetFormat> numbers = new HashTable<string, SheetFormat> (str_hash, str_equal);
    private HashTable<string, SheetFormat> formats = new HashTable<string, SheetFormat> (str_hash, str_equal);
    private string[] column_styles = {};
    private HashTable<int, SheetCell> results = new HashTable<int, SheetCell> (direct_hash, direct_equal);   // formulas' own results, by cell
    private int row = 0;
    private int cells = 0;
    private bool simplified = false;
    private bool values_kept = false;

    public static SheetDocument open (string path) throws Error {
        var files = wzip_read (path);
        if (wbytes_text (files["META-INF/manifest.xml"]).contains ("encryption-data"))
            throw new SheetsFileError.UNSUPPORTED ("This spreadsheet has a password. Save it without one in the program that made it, then open it here.");
        return new SheetsOds ().read (files);
    }

    private static string attr (Xml.Node* n, string key) { return n == null ? "" : wattr (n, key) ?? ""; }

    private static Xml.Doc* part (HashTable<string, Bytes> files, string name) throws Error {
        var bytes = files[name];
        if (bytes == null) throw new SheetsFileError.INVALID ("The spreadsheet has no %s.", name);
        string text = wbytes_text (bytes);
        if (text.contains ("<!DOCTYPE") || text.contains ("<!ENTITY"))
            throw new SheetsFileError.INVALID ("XML declarations with external entities are not supported.");
        Xml.Doc* tree = Xml.Parser.read_memory (text, text.length, null, null,
            Xml.ParserOption.NONET | Xml.ParserOption.NOERROR | Xml.ParserOption.NOWARNING);
        if (tree == null) throw new SheetsFileError.INVALID ("Invalid XML in %s.", name);
        return tree;
    }

    private SheetDocument read (HashTable<string, Bytes> files) throws Error {
        if (files.contains ("styles.xml")) {
            Xml.Doc* shared = part (files, "styles.xml");
            try { read_styles (shared->get_root_element ()); } finally { delete shared; }
        }
        int tables = 0;
        Xml.Doc* content = part (files, "content.xml");
        try {
            Xml.Node* root = content->get_root_element ();
            read_styles (root);
            Xml.Node* book = wchild (wchild (root, "body"), "spreadsheet");
            if (book == null) throw new SheetsFileError.INVALID ("This isn't an OpenDocument spreadsheet.");
            Xml.Node* first = null;
            for (Xml.Node* n = book->children; n != null; n = n->next)
                if (n->type == Xml.ElementType.ELEMENT_NODE && n->name == "table" && tables++ == 0) first = n;
            if (first == null) throw new SheetsFileError.INVALID ("The file has no worksheet.");
            if (attr (first, "name") != "") doc.sheet_name = attr (first, "name");
            read_columns (first);
            read_rows (first);
        } finally { delete content; }
        keep_results ();

        doc.requires_save_as = true;
        string[] notes = {};
        if (tables > 1) notes += "Only the first of its %d worksheets is shown.".printf (tables);
        if (values_kept) notes += "Some formulas can't be worked out here, so they show the values they had.";
        if (simplified) notes += "Charts, pictures, comments or merged cells aren't shown.";
        if (notes.length > 0) doc.import_notice = string.joinv (" ", notes) + " The original isn't changed: saving makes a new Excel workbook.";
        return doc;
    }

    // ── styles ──

    private void read_styles (Xml.Node* root) {
        foreach (var section in new string[] { "styles", "automatic-styles" }) {
            Xml.Node* group = wchild (root, section);
            for (Xml.Node* n = group == null ? null : group->children; n != null; n = n->next) {
                if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
                if (n->name == "style" || n->name == "default-style") {
                    var s = new Style ();
                    s.parent = attr (n, "parent-style-name");
                    s.data = attr (n, "data-style-name");
                    for (Xml.Node* p = n->children; p != null; p = p->next) {
                        if (p->type != Xml.ElementType.ELEMENT_NODE) continue;
                        for (Xml.Attr* a = p->properties; a != null; a = a->next) s.props[a->name] = attr (p, a->name);
                    }
                    styles[attr (n, "family") + "/" + attr (n, "name")] = s;
                } else if (n->name.has_suffix ("-style") && attr (n, "name") != "") numbers[attr (n, "name")] = number_format (n);
            }
        }
    }

    // how a number is written: number:number-style, currency-style, percentage-style, date-style and the like
    private static SheetFormat number_format (Xml.Node* n) {
        var f = new SheetFormat ();
        Xml.Node* number = wchild (n, "number");
        string places = attr (number, "decimal-places");
        switch (n->name) {
            case "percentage-style": f.number_format = SheetNumberFormat.PERCENT; break;
            case "date-style": f.number_format = SheetNumberFormat.DATE; return f;
            case "text-style": f.number_format = SheetNumberFormat.TEXT; return f;
            case "currency-style":
                // Sheets writes dollars only: other currencies keep their figures, not a wrong sign
                Xml.Node* sign = wchild (n, "currency-symbol");
                f.number_format = sign != null && sign->get_content ().contains ("$") ? SheetNumberFormat.CURRENCY : SheetNumberFormat.THOUSANDS;
                break;
            case "number-style":
                if (attr (number, "grouping") == "true") f.number_format = SheetNumberFormat.THOUSANDS;
                else if (places != "") f.number_format = SheetNumberFormat.NUMBER;
                break;
            default: return f;
        }
        if (places != "") f.decimals = int.parse (places).clamp (0, 10);
        return f;
    }

    private string prop (string family, string name, string key) {
        string at = name;
        for (int depth = 0; depth < 16; depth++) {
            var s = styles[family + "/" + at];
            if (s == null) return "";
            if (key == "data-style-name" && s.data != "") return s.data;
            if (s.props.contains (key)) return s.props[key];
            if (at == "") return "";
            at = s.parent;
        }
        return "";
    }

    private static uint colour (string text) {
        uint value = 0;
        return SheetDisplay.parse_hex (text, out value) ? value : 0;
    }

    private SheetFormat format_of (string name) {
        var known = formats[name];
        if (known != null) return known;
        var data = numbers[prop ("table-cell", name, "data-style-name")];
        var f = data != null ? data.copy () : new SheetFormat ();
        f.bold = prop ("table-cell", name, "font-weight") == "bold";
        f.italic = prop ("table-cell", name, "font-style") == "italic";
        var line = prop ("table-cell", name, "text-underline-style");
        f.underline = line != "" && line != "none";
        f.color = colour (prop ("table-cell", name, "color"));
        if (f.color == 0xff000000U) f.color = 0;            // black is the ordinary colour, so it follows light and dark
        f.fill = colour (prop ("table-cell", name, "background-color"));
        switch (prop ("table-cell", name, "text-align")) {
            case "start": case "left": f.align = 1; break;
            case "center": f.align = 2; break;
            case "end": case "right": f.align = 3; break;
        }
        string[] edges = { "border-left", "border-top", "border-right", "border-bottom" };
        for (int i = 0; i < edges.length; i++) {
            var edge = prop ("table-cell", name, edges[i]);
            if (edge == "") edge = prop ("table-cell", name, "border");
            if (edge != "" && !edge.contains ("none")) f.borders |= (uint8) (1 << i);
        }
        formats[name] = f;
        return f;
    }

    // ── columns, rows and cells ──

    private static int repeated (Xml.Node* n, string key) {
        int count = 0;
        return int.try_parse (attr (n, key), out count) && count > 0 ? count : 1;
    }

    private void read_columns (Xml.Node* parent) {
        for (Xml.Node* n = parent->children; n != null; n = n->next) {
            if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
            if (n->name == "table-columns" || n->name == "table-column-group" || n->name == "table-header-columns") read_columns (n);
            if (n->name != "table-column") continue;
            var width = OdtReader.length_pt (prop ("table-column", attr (n, "style-name"), "column-width")) / 0.75;
            for (int i = repeated (n, "number-columns-repeated"); i > 0 && column_styles.length < SheetDocument.MAX_COLS; i--) {
                if (width > 0) doc.load_size (true, column_styles.length, (int) Math.round (width));
                column_styles += attr (n, "default-cell-style-name");
            }
        }
    }

    private void read_rows (Xml.Node* parent) throws Error {
        for (Xml.Node* n = parent->children; n != null; n = n->next) {
            if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
            if (n->name == "table-rows" || n->name == "table-row-group" || n->name == "table-header-rows") read_rows (n);
            else if (n->name == "shapes") simplified = true;
            else if (n->name == "table-row") read_row (n);
        }
    }

    private void read_row (Xml.Node* n) throws Error {
        int times = repeated (n, "number-rows-repeated");
        var height = OdtReader.length_pt (prop ("table-row", attr (n, "style-name"), "row-height")) / 0.75;
        bool hidden = attr (n, "visibility") == "collapse" || attr (n, "visibility") == "filter";
        bool content = has_content (n);
        if (!content && times > 64) { row = (int) int64.min ((int64) row + times, SheetDocument.MAX_ROWS); return; }   // blank to the foot of the sheet
        for (int i = 0; i < times; i++, row++) {
            if (row >= SheetDocument.MAX_ROWS) {
                if (content) throw too_large ();
                return;
            }
            read_cells (n, attr (n, "default-cell-style-name"));
            if (height > 0) doc.load_size (false, row, (int) Math.round (height));
            if (hidden) doc.load_hidden (row);
        }
    }

    private static Error too_large () {
        return new SheetsFileError.TOO_LARGE ("The spreadsheet is larger than Sheets' 100,000 rows or 702 columns.");
    }

    private static bool has_content (Xml.Node* row) {
        for (Xml.Node* c = row->children; c != null; c = c->next)
            if (c->type == Xml.ElementType.ELEMENT_NODE && (attr (c, "value-type") != "" || attr (c, "formula") != "" || wchild (c, "p") != null)) return true;
        return false;
    }

    private void read_cells (Xml.Node* n, string row_style) throws Error {
        int col = 0;
        for (Xml.Node* c = n->children; c != null; c = c->next) {
            if (c->type != Xml.ElementType.ELEMENT_NODE || (c->name != "table-cell" && c->name != "covered-table-cell")) continue;
            int times = repeated (c, "number-columns-repeated");
            if (attr (c, "number-columns-spanned") != "" || attr (c, "number-rows-spanned") != "" ||
                wchild (c, "annotation") != null || wchild (c, "frame") != null) simplified = true;
            var value = value_of (c);
            var formula = attr (c, "formula");
            bool filled = value.raw != "" || formula != "";
            if (filled && (int64) col + times > SheetDocument.MAX_COLS) throw too_large ();
            for (int i = 0; i < times && col + i < SheetDocument.MAX_COLS; i++) {
                int at = col + i;
                var style = attr (c, "style-name");
                if (style == "") style = row_style;
                if (style == "" && at < column_styles.length) style = column_styles[at];
                var format = format_of (style);
                if (!filled && (format.is_default () || times > 64)) break;      // a style to the edge of the sheet
                if (++cells > MAX_CELLS) throw too_large ();
                put (at, value, formula, format, value.format);
            }
            col = (int) int64.min ((int64) col + times, SheetDocument.MAX_COLS);
        }
    }

    private void put (int col, SheetCell value, string formula, SheetFormat style, SheetFormat? own) {
        var format = style;
        if (own != null && style.number_format == SheetNumberFormat.GENERAL) {
            format = style.copy ();
            format.number_format = own.number_format;
        }
        var plain = new SheetCell (value.raw, format);
        string? converted = formula != "" ? convert (formula, doc.sheet_name) : null;
        if (formula != "" && converted == null) values_kept = true;
        if (converted != null) results[(row << 10) | col] = plain;
        doc.load_cell (row, col, converted != null ? new SheetCell (converted, format) : plain);
    }

    // what a cell holds, with the format its type asks for when its style says nothing
    private SheetCell value_of (Xml.Node* c) {
        var f = new SheetFormat ();
        double n = 0;
        switch (attr (c, "value-type")) {
            case "float": case "currency": case "percentage":
                if (!double.try_parse (attr (c, "value"), out n)) break;
                if (attr (c, "value-type") == "percentage") f.number_format = SheetNumberFormat.PERCENT;
                return new SheetCell (attr (c, "value"), f);
            case "boolean": return new SheetCell (attr (c, "boolean-value") == "true" ? "=TRUE" : "=FALSE");
            case "date":
                if (!date_serial (attr (c, "date-value"), out n)) break;
                f.number_format = SheetNumberFormat.DATE;
                return new SheetCell (n.to_string (), f);
        }
        var text = attr (c, "string-value");
        if (text == "") text = words (c);
        if (text == "") return new SheetCell ("");
        return new SheetCell (text.has_prefix ("=") || text.has_prefix ("'") || double.try_parse (text, out n) ? "'" + text : text);
    }

    private static bool date_serial (string text, out double serial) {
        serial = 0;
        var date = new DateTime.from_iso8601 (text.contains ("T") ? text : text + "T00:00:00", new TimeZone.utc ());
        if (date == null) return false;
        serial = (double) date.difference (new DateTime.utc (1899, 12, 30, 0, 0, 0)) / TimeSpan.DAY;
        return true;
    }

    private static string words (Xml.Node* cell) {
        var b = new StringBuilder ();
        int lines = 0;
        for (Xml.Node* p = cell->children; p != null; p = p->next) {
            if (p->type != Xml.ElementType.ELEMENT_NODE || p->name != "p") continue;
            if (lines++ > 0) b.append_c ('\n');
            inline_text (p, b);
        }
        return b.str;
    }

    private static void inline_text (Xml.Node* n, StringBuilder b) {
        for (Xml.Node* c = n->children; c != null; c = c->next) {
            if (c->type == Xml.ElementType.TEXT_NODE || c->type == Xml.ElementType.CDATA_SECTION_NODE) b.append (c->content);
            else if (c->type != Xml.ElementType.ELEMENT_NODE || c->name == "annotation") continue;
            else if (c->name == "s") b.append (string.nfill (repeated (c, "c").clamp (1, 1000), ' '));
            else if (c->name == "tab") b.append_c ('\t');
            else if (c->name == "line-break") b.append_c ('\n');
            else inline_text (c, b);
        }
    }

    // ── formulas ──

    /// "of:=SUM([.A1:.B2];3)" → "=SUM(A1:B2,3)"; null for one that needs another worksheet or an array.
    public static string? convert (string formula, string sheet) {
        int start = formula.index_of ("=");
        if (start < 0) return null;
        var prefix = formula.substring (0, start);
        if (prefix != "" && prefix != "of:" && prefix != "oooc:") return null;
        var b = new StringBuilder ("=");
        bool quoted = false;
        for (int i = start + 1; i < formula.length; i++) {
            char ch = formula[i];
            if (ch == '"') quoted = !quoted;
            if (quoted || ch == '"') { b.append_c (ch); continue; }
            if (ch == '{') return null;
            if (ch == ';') { b.append_c (','); continue; }
            if (ch != '[') { b.append_c (ch); continue; }
            int end = formula.index_of ("]", i);
            if (end < 0) return null;
            var parts = formula.substring (i + 1, end - i - 1).split (":");
            if (parts.length > 2) return null;
            for (int p = 0; p < parts.length; p++) {
                var address = parts[p];
                foreach (var own in new string[] { "$" + sheet, sheet, "$'" + sheet.replace ("'", "''") + "'" })
                    if (address.has_prefix (own + ".")) { address = address.substring (own.length); break; }
                int r, c;
                if (!address.has_prefix (".") || !SheetDocument.parse_address (address.substring (1), out r, out c)) return null;
                if (p > 0) b.append_c (':');
                b.append (address.substring (1));
            }
            i = end;
        }
        return quoted ? null : b.str;
    }

    // a formula Sheets can't work out, though the program that made it could: the result it had
    private void keep_results () {
        var engine = new SheetsFormula (doc);
        int[] failed = {};
        results.foreach ((k, was) => {
            if (was.raw != "" && !was.raw.has_prefix ("#") && engine.evaluate (k >> 10, k & 1023).kind == SheetValueKind.ERROR) failed += k;
        });
        foreach (var k in failed) doc.load_cell (k >> 10, k & 1023, results[k]);
        if (failed.length > 0) values_kept = true;
    }
}

}
