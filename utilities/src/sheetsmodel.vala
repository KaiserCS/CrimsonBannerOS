// SPDX-License-Identifier: GPL-3.0-or-later
// Sparse worksheet storage. Coordinates and defaults match Services/SheetModel.cs.
namespace Utility {
public enum SheetNumberFormat { GENERAL, NUMBER, THOUSANDS, CURRENCY, PERCENT, DATE, TEXT }
public class SheetFormat : Object {
    public bool bold;
    public bool italic;
    public bool underline;
    public uint color;
    public uint fill;
    public uint8 align;
    public uint8 borders;
    public SheetNumberFormat number_format;
    public int decimals = -1;
    public SheetFormat copy () {
        var f = new SheetFormat ();
        f.bold = bold; f.italic = italic; f.underline = underline;
        f.color = color; f.fill = fill; f.align = align; f.borders = borders;
        f.number_format = number_format; f.decimals = decimals; return f;
    }
    public bool is_default () {
        return !bold && !italic && !underline && color == 0 && fill == 0 && align == 0 &&
            borders == 0 && number_format == SheetNumberFormat.GENERAL && decimals == -1;
    }
}
public class SheetCell : Object {
    public string raw;
    public SheetFormat? format;
    public SheetCell (string raw = "", SheetFormat? format = null) { this.raw = raw; this.format = format; }
}
private class SheetChange : Object {
    public int key;
    public SheetCell? before;
    public SheetCell? after;
    public SheetChange (int key, SheetCell? before, SheetCell? after) {
        this.key = key; this.before = before; this.after = after;
    }
}
private class SheetEdit : Object {
    public GenericArray<SheetChange> changes = new GenericArray<SheetChange> ();
    public HashTable<int, SheetChange> index = new HashTable<int, SheetChange> (direct_hash, direct_equal);
}
public delegate void SheetCellVisitor (int row, int column, SheetCell cell);
public class SheetDocument : Object {
    public string sheet_name = "Sheet1";
    // Imported features outside the preview's model must not be silently overwritten.
    public bool requires_save_as;
    public string import_notice = "";
    public void each_cell (SheetCellVisitor visit) {
        cells.foreach ((k, v) => visit (k >> 10, k & 1023, v));
    }
    public void load_cell (int r, int c, SheetCell value) {
        if (!valid (r,c)) return;
        if (value.raw == "" && (value.format == null || value.format.is_default ())) return;
        put (key (r,c),value);
    }
    public bool has_formulas () {
        bool found = false;
        cells.foreach ((k,v) => { if (v.raw.has_prefix ("=") && v.raw.length > 1) found = true; });
        return found;
    }
    public bool has_formatting () {
        bool found = false;
        cells.foreach ((k,v) => { if (v.format != null && !v.format.is_default ()) found = true; });
        return found;
    }
    public const int MAX_ROWS = 100000;
    public const int MAX_COLS = 702;
    public const double DEFAULT_COL_WIDTH = 96;
    public const double DEFAULT_ROW_HEIGHT = 24;
    private HashTable<int, SheetCell> cells = new HashTable<int, SheetCell> (direct_hash, direct_equal);
    private GenericArray<SheetEdit> undo_stack = new GenericArray<SheetEdit> ();
    private GenericArray<SheetEdit> redo_stack = new GenericArray<SheetEdit> ();
    private SheetEdit? pending;
    private int depth;
    private bool extent_dirty = true;
    public uint64 revision { get; private set; }
    private int rows;
    private int cols;
    public signal void changed ();
    public bool can_undo { get { return undo_stack.length > 0; } }
    public bool can_redo { get { return redo_stack.length > 0; } }
    public int used_rows { get { measure (); return rows; } }
    public int used_cols { get { measure (); return cols; } }
    public static bool valid (int r, int c) { return r >= 0 && r < MAX_ROWS && c >= 0 && c < MAX_COLS; }
    private static int key (int r, int c) { return (r << 10) | c; }
    private void measure () {
        if (!extent_dirty) return;
        rows = 0; cols = 0;
        cells.foreach ((k, cell) => { rows = int.max (rows, (k >> 10) + 1); cols = int.max (cols, (k & 1023) + 1); });
        extent_dirty = false;
    }
    public SheetCell? cell (int r, int c) { return valid (r, c) ? cells.lookup (key (r, c)) : null; }
    public string raw (int r, int c) { var v = cell (r, c); return v != null ? v.raw : ""; }
    public void begin_edit () { if (depth++ == 0) pending = new SheetEdit (); }
    public void end_edit () {
        if (depth == 0 || --depth > 0) return;
        var group = pending; pending = null;
        if (group == null || group.changes.length == 0) return;
        undo_stack.add (group);
        if (undo_stack.length > 200) undo_stack.remove_index (0);
        redo_stack.remove_range (0, redo_stack.length); changed ();
    }
    private void put (int k, SheetCell? value) {
        if (value == null) cells.remove (k); else cells.insert (k, value);
        extent_dirty = true; revision++;
    }
    public void set_cell (int r, int c, SheetCell? value) {
        if (!valid (r, c)) return;
        int k = key (r, c); var old = cells.lookup (k);
        if (value != null && value.raw == "" && (value.format == null || value.format.is_default ())) value = null;
        if (old == value) return;
        bool own = depth == 0; if (own) begin_edit ();
        var group = pending;
        if (group != null) {
            var entry = group.index.lookup (k);
            if (entry != null) entry.after = value;
            else { entry = new SheetChange (k, old, value); group.changes.add (entry); group.index.insert (k, entry); }
        }
        put (k, value); if (own) end_edit ();
    }
    public void set_raw (int r, int c, string value) {
        var old = cell (r, c); if (raw (r, c) == value) return;
        set_cell (r, c, new SheetCell (value, old != null ? old.format : null));
    }
    public void set_format (int r, int c, SheetFormat format) {
        set_cell (r, c, new SheetCell (raw (r, c), format.copy ()));
    }
    public bool undo () {
        if (depth != 0 || !can_undo) return false;
        var g = undo_stack[undo_stack.length - 1]; undo_stack.remove_index (undo_stack.length - 1);
        for (int i = (int) g.changes.length - 1; i >= 0; i--) { var e = g.changes[i]; put (e.key, e.before); }
        redo_stack.add (g); changed (); return true;
    }
    public bool redo () {
        if (depth != 0 || !can_redo) return false;
        var g = redo_stack[redo_stack.length - 1]; redo_stack.remove_index (redo_stack.length - 1);
        for (uint i = 0; i < g.changes.length; i++) { var e = g.changes[i]; put (e.key, e.after); }
        undo_stack.add (g); changed (); return true;
    }
    public void clear_history () { undo_stack.remove_range (0, undo_stack.length); redo_stack.remove_range (0, redo_stack.length); }
    public static string column_name (int c) {
        string s = ""; for (int n = c + 1; n > 0; n = (n - 1) / 26) s = "%c".printf ((char) ('A' + (n - 1) % 26)) + s;
        return s;
    }
    public static string address (int r, int c) { return column_name (c) + (r + 1).to_string (); }
    public static bool parse_address (string text, out int r, out int c) {
        r = -1; c = -1; int i = 0; string s = text.up ();
        if (s[i] == '$') i++;
        int col = 0; int count = 0;
        while (s[i] >= 'A' && s[i] <= 'Z') { col = col * 26 + s[i++] - 'A' + 1; if (++count > 3) return false; }
        if (count == 0) return false;
        if (s[i] == '$') i++;
        int row = 0; count = 0;
        while (s[i] >= '0' && s[i] <= '9') { row = row * 10 + s[i++] - '0'; if (++count > 7) return false; }
        if (count == 0 || s[i] != 0 || !valid (row - 1, col - 1)) return false;
        r = row - 1; c = col - 1; return true;
    }
}
}
