// SPDX-License-Identifier: GPL-3.0-or-later
// The games' rules, apart from drawing: Blocks (a 10×20 well, seven pieces, turning with wall kicks, lines, levels
// and points), Mahjongg (a three-layer pyramid of 136 tiles dealt so it can always be cleared, free pairs, hints,
// undo and shuffling), Gems (an 8×8 board of six kinds, swaps that must make a line, chains, refills), Ping Pong's
// levels, and the scores all four keep (~/.config/redstaros/games.ini).
namespace Games {

// ── scores and choices ──

/// The games' scores and choices. The first time, they're taken from the shell's settings.json, where the games
/// kept them before they were programs of their own.
public class Scores : Object {
    private string file;
    private KeyFile kf = new KeyFile ();
    private const string G = "games";
    private const string[] KEYS = { "PongBest", "PongAiWins", "PongLevel", "BlocksBest", "GemsBest", "MahjonggWins" };

    public Scores (string? file = null, string? old_settings = null) {
        this.file = file ?? Path.build_filename (Utility.config_dir (), "games.ini");
        if (!reload ()) import (old_settings ?? Path.build_filename (Utility.config_dir (), "settings.json"));
    }

    private bool reload () {
        try { kf.load_from_file (file, KeyFileFlags.NONE); return true; }
        catch (Error e) { kf = new KeyFile (); return false; }
    }

    private void import (string settings) {
        try {
            var p = new Json.Parser ();
            p.load_from_file (settings);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
            var o = root.get_object ();
            foreach (var k in KEYS) if (o.has_member (k)) kf.set_integer (G, k, (int) o.get_int_member_with_default (k, 0));
            if (o.has_member ("MahjonggTheme")) kf.set_string (G, "MahjonggTheme", o.get_string_member_with_default ("MahjonggTheme", "Smooth"));
            if (o.has_member ("PongLevel")) kf.set_integer (G, "PongLevel", (int) o.get_int_member_with_default ("PongLevel", 1));
            save ();
        } catch (Error e) { }
    }

    private void save () {
        try { DirUtils.create_with_parents (Path.get_dirname (file), 0700); kf.save_to_file (file); }
        catch (Error e) { warning ("couldn't save the scores: %s", e.message); }
    }

    public int number (string key, int fallback = 0) {
        try { return kf.get_integer (G, key); } catch (Error e) { return fallback; }
    }

    public string text (string key, string fallback) {
        try { return kf.get_string (G, key); } catch (Error e) { return fallback; }
    }

    /// Saves one value, read afresh first: another game may have saved its own since.
    public void put (string key, int value) {
        reload ();
        kf.set_integer (G, key, value);
        save ();
    }

    public void put_text (string key, string value) {
        reload ();
        kf.set_string (G, key, value);
        save ();
    }

    public void reset_scores () throws Error {
        // Keep game choices and unknown keys. A read error must not overwrite an existing file.
        if (FileUtils.test (file, FileTest.EXISTS)) kf.load_from_file (file, KeyFileFlags.KEEP_COMMENTS);
        foreach (var key in new string[] {"PongBest", "PongAiWins", "BlocksBest", "GemsBest", "MahjonggWins"})
            kf.set_integer (G, key, 0);
        if (DirUtils.create_with_parents (Path.get_dirname (file), 0700) != 0)
            throw new FileError.FAILED ("Couldn’t create the game settings folder.");
        kf.save_to_file (file);
    }

    /// A new best is kept; true when it is one.
    public bool best (string key, int score) {
        if (score <= number (key)) return false;
        put (key, score);
        return true;
    }
}

/// "12,345": thousands grouped, the same everywhere.
public string grouped (int n) {
    var s = n.abs ().to_string ();
    var b = new StringBuilder ();
    for (int i = 0; i < s.length; i++) {
        if (i > 0 && (s.length - i) % 3 == 0) b.append_c (',');
        b.append_c (s[i]);
    }
    return (n < 0 ? "-" : "") + b.str;
}

/// Shuffles 0 … n-1.
private int[] shuffled (Rand rng, int n) {
    int[] a = new int[n];
    for (int i = 0; i < n; i++) a[i] = i;
    for (int i = n - 1; i > 0; i--) { int j = rng.int_range (0, i + 1); int t = a[i]; a[i] = a[j]; a[j] = t; }
    return a;
}

// ── Ping Pong ──

/// How hard Ping Pong is: the ball's speed and how quickly it gets faster, and how well the computer plays: how often
/// it looks again, how far off its aim is and how fast its racket moves.
public struct PongLevel {
    public string name;
    public double ball;
    public double speedup;
    public double max_ball;
    public double ai_look;
    public double ai_error;
    public double ai_speed;
}

public PongLevel[] pong_levels () {
    PongLevel[] l = {
        { "Easy",   0.80, 1.03, 1.7, 0.34, 1.10, 0.38 },
        { "Normal", 1.00, 1.06, 2.2, 0.22, 0.70, 0.55 },
        { "Hard",   1.15, 1.08, 2.6, 0.14, 0.40, 0.75 },
        { "Expert", 1.30, 1.10, 3.0, 0.08, 0.15, 1.00 }
    };
    return l;
}

// ── Blocks ──

public class Blocks : Object {
    public const int COLS = 10;
    public const int ROWS = 20;
    public const string[] COLOURS = { "#00B5D8", "#ECC94B", "#9F7AEA", "#48BB78", "#E53E3E", "#3182CE", "#ED8936" };

    // [piece][rotation][cell] as x, y in the piece's 4×4 box
    private static int[] shapes;

    public int[,] well = new int[COLS, ROWS];        // 0 empty, else piece + 1
    public int piece;
    public int rotation;
    public int x;
    public int y;
    public int next;
    public int score;
    public int lines;
    public int last_cleared;
    public bool over;
    private Rand rng;
    private int[] bag = {};
    private int bag_at;

    public int level { get { return 1 + lines / 10; } }

    /// Seconds between steps down at this level.
    public double step_seconds { get { return double.max (0.05, 0.8 * Math.pow (0.85, level - 1)); } }

    private static void build () {
        if (shapes != null) return;
        string[] art = {
            "....####........",   // I
            ".##..##.........",   // O
            ".#..###.........",   // T
            ".##.##..........",   // S
            "##...##.........",   // Z
            "#...###.........",   // J
            "..#.###........."    // L
        };
        shapes = new int[7 * 4 * 4 * 2];
        for (int k = 0; k < 7; k++) {
            int n = 0;
            for (int i = 0; i < 16; i++) if (art[k][i] == '#') {
                shapes[((k * 4) * 4 + n) * 2] = i % 4;
                shapes[((k * 4) * 4 + n) * 2 + 1] = i / 4;
                n++;
            }
            int size = k == 0 ? 4 : k == 1 ? 2 : 3;          // turned inside the piece's own box
            for (int r = 1; r < 4; r++)
                for (int c = 0; c < 4; c++) {
                    int px = shapes[((k * 4 + r - 1) * 4 + c) * 2], py = shapes[((k * 4 + r - 1) * 4 + c) * 2 + 1];
                    bool o = k == 1;                          // O doesn't turn
                    shapes[((k * 4 + r) * 4 + c) * 2] = o ? px : size - 1 - py;
                    shapes[((k * 4 + r) * 4 + c) * 2 + 1] = o ? py : px;
                }
        }
    }

    public static void cell (int piece, int rotation, int i, out int cx, out int cy) {
        build ();
        cx = shapes[((piece * 4 + rotation) * 4 + i) * 2];
        cy = shapes[((piece * 4 + rotation) * 4 + i) * 2 + 1];
    }

    public Blocks (int seed = -1) {
        build ();
        if (seed >= 0) rng = new Rand.with_seed ((uint32) seed);
        else rng = new Rand ();
        next = draw ();
        spawn ();
    }

    private int draw () {
        if (bag_at >= bag.length) { bag = shuffled (rng, 7); bag_at = 0; }      // every piece once in seven
        return bag[bag_at++];
    }

    public bool fits (int p, int r, int px, int py) {
        for (int i = 0; i < 4; i++) {
            int cx, cy;
            cell (p, r, i, out cx, out cy);
            cx += px; cy += py;
            if (cx < 0 || cx >= COLS || cy >= ROWS) return false;
            if (cy >= 0 && well[cx, cy] != 0) return false;
        }
        return true;
    }

    /// Where the piece would land.
    public int ghost_y () {
        int gy = y;
        while (fits (piece, rotation, x, gy + 1)) gy++;
        return gy;
    }

    private void spawn () {
        piece = next; next = draw (); rotation = 0;
        x = piece == 1 ? 4 : 3;
        y = piece == 0 ? -1 : 0;
        if (!fits (piece, rotation, x, y)) over = true;
    }

    public bool move (int dx) {
        if (over || !fits (piece, rotation, x + dx, y)) return false;
        x += dx;
        return true;
    }

    /// Turns the piece (1 clockwise, -1 back), nudging it off a wall or the stack when it doesn't fit.
    public bool rotate (int dir) {
        if (over) return false;
        int r = (rotation + dir + 4) % 4;
        int[] kicks = { 0, 0, -1, 0, 1, 0, 0, -1, -2, 0, 2, 0, -1, -1, 1, -1 };
        for (int i = 0; i < kicks.length; i += 2)
            if (fits (piece, r, x + kicks[i], y + kicks[i + 1])) { rotation = r; x += kicks[i]; y += kicks[i + 1]; return true; }
        return false;
    }

    /// One step down; lands the piece when it can't go further. True while it's still falling.
    public bool step (bool soft = false) {
        if (over) return false;
        if (fits (piece, rotation, x, y + 1)) { y++; if (soft) score += 1; return true; }
        lock_piece ();
        return false;
    }

    public int hard_drop () {
        int n = 0;
        while (!over && fits (piece, rotation, x, y + 1)) { y++; n++; }
        score += 2 * n;
        lock_piece ();
        return n;
    }

    private void lock_piece () {
        for (int i = 0; i < 4; i++) {
            int cx, cy;
            cell (piece, rotation, i, out cx, out cy);
            cx += x; cy += y;
            if (cy < 0) { over = true; continue; }
            well[cx, cy] = piece + 1;
        }
        int cleared = 0;
        for (int row = ROWS - 1; row >= 0; row--) {
            bool full = true;
            for (int c = 0; c < COLS; c++) if (well[c, row] == 0) { full = false; break; }
            if (!full) continue;
            cleared++;
            for (int r = row; r > 0; r--) for (int c = 0; c < COLS; c++) well[c, r] = well[c, r - 1];
            for (int c = 0; c < COLS; c++) well[c, 0] = 0;
            row++;                                    // the same row again: it holds the one above now
        }
        last_cleared = cleared;
        int[] points = { 0, 100, 300, 500, 800 };
        score += points[int.min (cleared, 4)] * level;
        lines += cleared;
        if (!over) spawn ();
    }
}

// ── Mahjongg ──

public class Tile : Object {
    public int index;
    public int layer;
    public int x;                 // in half tiles
    public int y;
    public int face = -1;
    public bool removed;
}

public class Mahjongg : Object {
    public const int FACES = 34;
    public GenericArray<Tile> tiles = new GenericArray<Tile> ();
    private GenericArray<Tile> undo_a = new GenericArray<Tile> ();
    private GenericArray<Tile> undo_b = new GenericArray<Tile> ();
    private Rand rng;

    /// Layer 0 is 12×7 tiles, layer 1 8×5 on top of it, layer 2 4×3 on top of that: 136.
    public Mahjongg (int seed = -1) {
        if (seed >= 0) rng = new Rand.with_seed ((uint32) seed);
        else rng = new Rand ();
        for (int yy = 0; yy < 7; yy++) for (int xx = 0; xx < 12; xx++) add (0, xx * 2, yy * 2);
        for (int yy = 0; yy < 5; yy++) for (int xx = 0; xx < 8; xx++) add (1, 4 + xx * 2, 2 + yy * 2);
        for (int yy = 0; yy < 3; yy++) for (int xx = 0; xx < 4; xx++) add (2, 8 + xx * 2, 4 + yy * 2);
        bool[] all = new bool[tiles.length];
        for (int i = 0; i < all.length; i++) all[i] = true;
        int[] faces = {};
        for (int f = 0; f < FACES; f++) { faces += f; faces += f; }          // pairs of pairs
        if (!deal (all, faces)) error ("couldn't deal a Mahjongg board");
    }

    private void add (int l, int xx, int yy) {
        var t = new Tile ();
        t.index = tiles.length; t.layer = l; t.x = xx; t.y = yy;
        tiles.add (t);
    }

    public int left { get { int n = 0; foreach (var t in tiles) if (!t.removed) n++; return n; } }
    public bool won { get { return left == 0; } }

    private static bool overlaps (Tile a, Tile b) { return (a.x - b.x).abs () < 2 && (a.y - b.y).abs () < 2; }

    /// Free: nothing on top of it, and nothing beside it on at least one side. standing: which tiles count (by
    /// index); null for the ones not taken.
    public bool is_free (Tile t, bool[]? standing = null) {
        bool left_side = false, right_side = false;
        foreach (var o in tiles) {
            if (o == t) continue;
            if (standing != null ? !standing[o.index] : o.removed) continue;
            if (o.layer == t.layer + 1 && overlaps (o, t)) return false;
            if (o.layer == t.layer && (o.y - t.y).abs () < 2) {
                if (o.x == t.x - 2) left_side = true;
                else if (o.x == t.x + 2) right_side = true;
            }
        }
        return !(left_side && right_side);
    }

    /// Gives the standing tiles faces by taking them away two free tiles at a time and giving each pair the same
    /// face: played back, that order clears them, so the deal can be won. pairs: one face per pair to give.
    private bool deal (bool[] standing_in, int[] pairs) {
        for (int attempt = 0; attempt < 200; attempt++) {
            bool[] standing = standing_in;            // a copy
            int[] order = shuffled (rng, pairs.length);
            int count = 0;
            foreach (var s in standing) if (s) count++;
            int next = 0;
            bool ok = true;
            while (count > 0) {
                var free = new GenericArray<Tile> ();
                foreach (var t in tiles) if (standing[t.index] && is_free (t, standing)) free.add (t);
                if (free.length < 2 || next >= pairs.length) { ok = false; break; }
                int ia = rng.int_range (0, free.length);
                var a = free[ia];
                free.remove_index (ia);
                var b = free[rng.int_range (0, free.length)];
                a.face = pairs[order[next++]];
                b.face = a.face;
                standing[a.index] = false; standing[b.index] = false;
                count -= 2;
            }
            if (ok) return true;
        }
        return false;
    }

    public static bool match (int a, int b) { return a == b; }

    public bool try_remove (Tile a, Tile b) {
        if (a == b || a.removed || b.removed || !match (a.face, b.face) || !is_free (a) || !is_free (b)) return false;
        a.removed = true; b.removed = true;
        undo_a.add (a); undo_b.add (b);
        return true;
    }

    public bool undo () {
        if (undo_a.length == 0) return false;
        int i = undo_a.length - 1;
        undo_a[i].removed = false; undo_b[i].removed = false;
        undo_a.remove_index (i); undo_b.remove_index (i);
        return true;
    }

    /// A free pair that can be taken, if there is one.
    public bool hint (out Tile? a, out Tile? b) {
        a = null; b = null;
        var free = new GenericArray<Tile> ();
        foreach (var t in tiles) if (!t.removed && is_free (t)) free.add (t);
        for (int i = 0; i < free.length; i++)
            for (int j = i + 1; j < free.length; j++)
                if (match (free[i].face, free[j].face)) { a = free[i]; b = free[j]; return true; }
        return false;
    }

    public bool has_move () { Tile? a, b; return hint (out a, out b); }

    /// Deals the remaining tiles' faces again so that they can be cleared (when no pair is free).
    public void shuffle () {
        bool[] standing = new bool[tiles.length];
        int[] pairs = {};
        int[] count = new int[FACES];
        foreach (var t in tiles) if (!t.removed) { standing[t.index] = true; count[t.face]++; }
        for (int f = 0; f < FACES; f++) for (int k = 0; k < count[f] / 2; k++) pairs += f;
        if (deal (standing, pairs)) { undo_a = new GenericArray<Tile> (); undo_b = new GenericArray<Tile> (); }
    }

    /// Where a face is on GNOME Mahjongg's sheet: dots 0–8, the winds North, West, South, East (9–12), red and
    /// green dragons (13, 14), characters (15–23), bamboo (24–32), flowers (33–36), the white dragon (37), seasons
    /// (38–41) and a blank tile (42).
    public static int sheet_index (int face) {
        if (face < 9) return face;                    // dots
        if (face < 18) return 24 + face - 9;          // bamboo
        if (face < 27) return 15 + face - 18;         // characters
        switch (face) {
        case 27: return 12;                           // East
        case 28: return 11;                           // South
        case 29: return 10;                           // West
        case 30: return 9;                            // North
        case 31: return 13;                           // red dragon
        case 32: return 14;                           // green dragon
        case 33: return 37;                           // white dragon
        default: return 42;
        }
    }
}

// ── Gems ──

public class Gems : Object {
    public const int SIZE = 8;
    public const int KINDS = 6;
    public int[,] board = new int[SIZE, SIZE];        // [x, y], y = 0 at the top; -1 while empty
    public int score;
    public int moves;
    private Rand rng;

    public Gems (int seed = -1) {
        if (seed >= 0) rng = new Rand.with_seed ((uint32) seed);
        else rng = new Rand ();
        fill ();
    }

    /// A board with no lines already made, and at least one move.
    public void fill () {
        int ax, ay, bx, by;
        do {
            for (int yy = 0; yy < SIZE; yy++)
                for (int xx = 0; xx < SIZE; xx++) {
                    int k = 0;
                    do { k = rng.int_range (0, KINDS); }
                    while ((xx >= 2 && board[xx - 1, yy] == k && board[xx - 2, yy] == k) || (yy >= 2 && board[xx, yy - 1] == k && board[xx, yy - 2] == k));
                    board[xx, yy] = k;
                }
        } while (!find_move (out ax, out ay, out bx, out by));
    }

    /// The cells in lines of three or more (hit[x * SIZE + y]), and how many.
    public int matches (out bool[] hit) {
        hit = new bool[SIZE * SIZE];
        int count = 0;
        for (int yy = 0; yy < SIZE; yy++)
            for (int xx = 0; xx < SIZE; ) {
                int k = board[xx, yy], n = 1;
                while (xx + n < SIZE && k >= 0 && board[xx + n, yy] == k) n++;
                if (n >= 3 && k >= 0) for (int i = 0; i < n; i++) if (!hit[(xx + i) * SIZE + yy]) { hit[(xx + i) * SIZE + yy] = true; count++; }
                xx += n;
            }
        for (int xx = 0; xx < SIZE; xx++)
            for (int yy = 0; yy < SIZE; ) {
                int k = board[xx, yy], n = 1;
                while (yy + n < SIZE && k >= 0 && board[xx, yy + n] == k) n++;
                if (n >= 3 && k >= 0) for (int i = 0; i < n; i++) if (!hit[xx * SIZE + yy + i]) { hit[xx * SIZE + yy + i] = true; count++; }
                yy += n;
            }
        return count;
    }

    public int match_count () { bool[] h; return matches (out h); }

    private void swap (int ax, int ay, int bx, int by) { int t = board[ax, ay]; board[ax, ay] = board[bx, by]; board[bx, by] = t; }

    public static bool adjacent (int ax, int ay, int bx, int by) { return (ax - bx).abs () + (ay - by).abs () == 1; }

    /// A swap that would make a line, if any (hints, and knowing the game can go on).
    public bool find_move (out int ax, out int ay, out int bx, out int by) {
        ax = -1; ay = -1; bx = -1; by = -1;
        for (int yy = 0; yy < SIZE; yy++)
            for (int xx = 0; xx < SIZE; xx++)
                for (int d = 0; d < 2; d++) {
                    int nx = xx + (d == 0 ? 1 : 0), ny = yy + (d == 1 ? 1 : 0);
                    if (nx >= SIZE || ny >= SIZE) continue;
                    swap (xx, yy, nx, ny);
                    bool ok = match_count () > 0;
                    swap (xx, yy, nx, ny);
                    if (ok) { ax = xx; ay = yy; bx = nx; by = ny; return true; }
                }
        return false;
    }

    public bool has_move () { int a, b, c, d; return find_move (out a, out b, out c, out d); }

    /// Swaps two neighbours if that makes a line; false, and nothing changed, otherwise.
    public bool try_swap (int ax, int ay, int bx, int by) {
        if (!adjacent (ax, ay, bx, by)) return false;
        swap (ax, ay, bx, by);
        if (match_count () == 0) { swap (ax, ay, bx, by); return false; }
        moves++;
        return true;
    }

    /// One link of a chain: clears the lines (more for longer lines and later links), lets the rest fall and fills
    /// from the top. fell[x * SIZE + y]: how many cells each gem fell. Returns how many were cleared (0: nothing).
    public int settle (int chain, out int[] fell) {
        fell = new int[SIZE * SIZE];
        bool[] hit;
        int n = matches (out hit);
        if (n == 0) return 0;
        score += n * 10 * chain + int.max (0, n - 3) * 20;
        for (int xx = 0; xx < SIZE; xx++) for (int yy = 0; yy < SIZE; yy++) if (hit[xx * SIZE + yy]) board[xx, yy] = -1;
        for (int xx = 0; xx < SIZE; xx++) {
            int write = SIZE - 1;
            for (int yy = SIZE - 1; yy >= 0; yy--)
                if (board[xx, yy] >= 0) {
                    if (write != yy) { board[xx, write] = board[xx, yy]; fell[xx * SIZE + write] = write - yy; }
                    write--;
                }
            for (int yy = write; yy >= 0; yy--) { board[xx, yy] = rng.int_range (0, KINDS); fell[xx * SIZE + yy] = write + 1; }
        }
        return n;
    }
}

}
