// SPDX-License-Identifier: GPL-3.0-or-later
// Start's tiles: the pinned apps in named groups, each tile small (one cell), medium (2 × 2), wide (4 × 2) or large
// (4 × 4) on a group six cells wide, packed in order into the first place each fits, as Windows 10 packed them. Kept in
// settings.json as StartTiles, lines of tab-separated words ("g", a group's name; "t", a tile's key, size and whether
// it's live), with StartPins rewritten beside it so the C# shell still sees the same pins; a pin it adds or removes
// there is taken in here when the tiles are read. Without GTK, so the tests can check it.
namespace Session {

public enum TileSize {
    SMALL, MEDIUM, WIDE, LARGE;

    public int cols () { return this == SMALL ? 1 : this == MEDIUM ? 2 : 4; }
    public int rows () { return this == SMALL ? 1 : this == LARGE ? 4 : 2; }

    public string to_word () {
        switch (this) {
            case SMALL: return "small";
            case WIDE: return "wide";
            case LARGE: return "large";
            default: return "medium";
        }
    }

    public static TileSize from_word (string w) {
        switch (w) {
            case "small": return SMALL;
            case "wide": return WIDE;
            case "large": return LARGE;
            default: return MEDIUM;
        }
    }

    public string label () {
        switch (this) {
            case SMALL: return "Small";
            case WIDE: return "Wide";
            case LARGE: return "Large";
            default: return "Medium";
        }
    }
}

public class Tile : Object {
    public string key;
    public TileSize size;
    public bool live = true;

    public Tile (string key, TileSize size = TileSize.MEDIUM, bool live = true) {
        this.key = key;
        this.size = size;
        this.live = live;
    }
}

public class TileGroup : Object {
    public string name;
    public GenericArray<Tile> tiles = new GenericArray<Tile> ();

    public TileGroup (string name) { this.name = name; }
}

public class Tiles : Object {
    /// A group is this many small cells wide.
    public const int WIDTH = 6;
    /// The first start, with nothing pinned yet: two groups, a mix of sizes.
    public const string[] DEFAULT = {
        "g\tEveryday",
        "t\trs:calendar\twide\t1", "t\trs:messenger\tmedium\t1", "t\trs:files\twide\t1", "t\trs:online\tmedium\t1",
        "t\trs:writer\tmedium\t1", "t\trs:sheets\tmedium\t1", "t\trs:notes\tmedium\t1",
        "g\tTools and media",
        "t\trs:software\tmedium\t1", "t\trs:settings\tmedium\t1", "t\trs:terminal\tsmall\t1", "t\trs:calculator\tsmall\t1",
        "t\trs:taskmgr\tsmall\t1", "t\trs:screenshot\tsmall\t1", "t\trs:cdplayer\twide\t1", "t\trs:studio\tmedium\t1"
    };

    public GenericArray<TileGroup> groups = new GenericArray<TileGroup> ();

    /// From StartTiles' lines; without them, from StartPins (each a medium tile, some wider as the defaults have
    /// them), else the defaults. <pins> (StartPins, when the file has it) then adds what was pinned elsewhere and drops
    /// what was unpinned.
    public static Tiles load (string[] lines, string[]? pins) {
        var t = new Tiles ();
        if (lines.length > 0) {
            t.parse (lines);
            if (pins != null) t.sync (pins);
        } else if (pins != null) {
            var known = new Tiles ();
            known.parse (DEFAULT);
            var g = new TileGroup ("Pinned");
            foreach (var k in pins) {
                if (t.find_in (g, k) >= 0) continue;
                var d = known.tile (k);
                g.tiles.add (new Tile (k, d != null ? d.size : TileSize.MEDIUM));
            }
            t.groups.add (g);
        } else {
            t.parse (DEFAULT);
        }
        return t;
    }

    private void parse (string[] lines) {
        TileGroup? g = null;
        foreach (var line in lines) {
            var w = line.split ("\t");
            if (w.length >= 2 && w[0] == "g") {
                g = new TileGroup (w[1]);
                groups.add (g);
            } else if (w.length >= 2 && w[0] == "t" && w[1] != "" && !has (w[1])) {
                if (g == null) { g = new TileGroup (""); groups.add (g); }
                g.tiles.add (new Tile (w[1], TileSize.from_word (w.length > 2 ? w[2] : ""), w.length <= 3 || w[3] != "0"));
            }
        }
    }

    public string[] to_lines () {
        string[] r = {};
        foreach (var g in groups) {
            r += "g\t" + g.name.replace ("\t", " ").replace ("\n", " ");
            foreach (var t in g.tiles) r += "t\t%s\t%s\t%s".printf (t.key, t.size.to_word (), t.live ? "1" : "0");
        }
        return r;
    }

    /// Every tile's key, in order: what StartPins holds.
    public string[] keys () {
        string[] r = {};
        foreach (var g in groups) foreach (var t in g.tiles) r += t.key;
        return r;
    }

    private int find_in (TileGroup g, string key) {
        for (int i = 0; i < g.tiles.length; i++) if (g.tiles[i].key == key) return i;
        return -1;
    }

    public Tile? tile (string key) {
        foreach (var g in groups) foreach (var t in g.tiles) if (t.key == key) return t;
        return null;
    }

    public bool has (string key) { return tile (key) != null; }

    /// The group a tile is in (its index), or -1.
    public int group_of (string key) {
        for (int i = 0; i < groups.length; i++) if (find_in (groups[i], key) >= 0) return i;
        return -1;
    }

    /// A new medium tile at the end of the last group (a group called "Pinned" when there's none).
    public void pin (string key) {
        if (has (key)) return;
        if (groups.length == 0) groups.add (new TileGroup ("Pinned"));
        groups[groups.length - 1].tiles.add (new Tile (key));
    }

    public bool unpin (string key) {
        foreach (var g in groups) {
            int i = find_in (g, key);
            if (i >= 0) { g.tiles.remove_index (i); return true; }
        }
        return false;
    }

    /// Pins as the C# shell left them: new ones added, missing ones taken away. Groups that empty stay, named.
    public void sync (string[] pins) {
        foreach (var k in keys ()) if (!(k in pins)) unpin (k);
        foreach (var k in pins) pin (k);
    }

    public void resize (string key, TileSize size) {
        var t = tile (key);
        if (t != null) t.size = size;
    }

    /// The tile to group <g>, before the tile at <before> there (-1: at the end).
    public void move (string key, int g, int before = -1) {
        var t = tile (key);
        if (t == null || g < 0 || g >= groups.length) return;
        var into = groups[g];
        int old = find_in (into, key);
        if (old >= 0 && before > old) before--;
        unpin (key);
        if (before < 0 || before > into.tiles.length) into.tiles.add (t);
        else into.tiles.insert (before, t);
    }

    /// The tile into a new group of its own, after the others.
    public void move_to_new_group (string key, string name = "") {
        var t = tile (key);
        if (t == null) return;
        unpin (key);
        var g = new TileGroup (name);
        g.tiles.add (t);
        groups.add (g);
    }

    /// A group taken off Start with its tiles.
    public void remove_group (int g) {
        if (g >= 0 && g < groups.length) groups.remove_index (g);
    }

    /// Groups with no tiles and no name go: they'd only be an empty heading.
    public void tidy () {
        for (int i = groups.length - 1; i >= 0; i--)
            if (groups[i].tiles.length == 0 && groups[i].name.strip () == "") groups.remove_index (i);
    }

    /// Where each tile goes on a group <width> cells wide: x and y in cells, two numbers a tile. Each takes the first
    /// place, row by row, that's free and inside the width, after the tile before it never goes back above that one's
    /// row (as Windows 10 packed them: small tiles fill in beside each other, a wide one starts a new row if it must).
    public static int[] pack (TileSize[] sizes, int width = WIDTH) {
        int[] r = {};
        var used = new Cells (width);
        int from_row = 0;
        foreach (var s in sizes) {
            int w = int.min (s.cols (), width), h = s.rows ();
            bool placed = false;
            for (int y = from_row; !placed; y++) {
                if (s != TileSize.SMALL && y % 2 == 1) continue;       // bigger tiles start on even rows
                // cells may only start at multiples of the tile's own width, so a medium one keeps to the 2 × 2 grid
                for (int x = 0; x + w <= width && !placed; x += (w == 1 ? 1 : 2)) {
                    if (!free (used, x, y, w, h, width)) continue;
                    take (used, x, y, w, h, width);
                    r += x;
                    r += y;
                    placed = true;
                    // a small tile may fill in below its neighbours; bigger ones keep the order by rows of two
                    from_row = s == TileSize.SMALL ? (y / 2) * 2 : y;
                }
            }
        }
        return r;
    }

    private static bool free (Cells used, int x, int y, int w, int h, int width) {
        for (int j = y; j < y + h; j++) for (int i = x; i < x + w; i++) if (used.at (i, j)) return false;
        return true;
    }

    private static void take (Cells used, int x, int y, int w, int h, int width) {
        for (int j = y; j < y + h; j++) for (int i = x; i < x + w; i++) used.set_at (i, j);
    }

    /// How many cells tall the packed tiles are.
    public static int height_of (TileSize[] sizes, int[] places) {
        int h = 0;
        for (int i = 0; i < sizes.length; i++) h = int.max (h, places[2 * i + 1] + sizes[i].rows ());
        return h;
    }

    /// Groups into <columns> columns, in order, each to the column that's shortest so far (ties to the left), given
    /// each group's height: the column of each group.
    public static int[] columns (int[] heights, int columns) {
        columns = int.max (1, columns);
        var tall = new int[columns];
        int[] r = {};
        foreach (var h in heights) {
            int best = 0;
            for (int c = 1; c < columns; c++) if (tall[c] < tall[best]) best = c;
            r += best;
            tall[best] += h;
        }
        return r;
    }

    /// How many group columns fit <width> pixels, a group <group> pixels wide and <gap> between them: at least one.
    public static int fit_columns (int width, int group, int gap) {
        return int.max (1, (width + gap) / (group + gap));
    }
}

/// Which cells of a group are taken, row by row.
private class Cells {
    private bool[] cells = {};
    private int width;

    public Cells (int width) { this.width = width; }

    public bool at (int x, int y) {
        int i = y * width + x;
        return i < cells.length && cells[i];
    }

    public void set_at (int x, int y) {
        int i = y * width + x;
        while (cells.length <= i) cells += false;
        cells[i] = true;
    }
}

}
