// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/blocks", () => {
        // a game that starts with the bar: stood up at the right, it fills the last column of two rows
        Games.Blocks g = new Games.Blocks (0);
        for (int seed = 0; seed < 200 && g.piece != 0; seed++) g = new Games.Blocks (seed);
        yes (g.piece == 0, "a game that starts with the bar");
        for (int y = Games.Blocks.ROWS - 2; y < Games.Blocks.ROWS; y++)
            for (int x = 0; x < Games.Blocks.COLS - 1; x++) g.well[x, y] = 2;
        yes (g.rotate (1), "the bar stands up");
        while (g.move (1)) { }
        for (int i = 0; i < 4; i++) { int cx, cy; Games.Blocks.cell (g.piece, g.rotation, i, out cx, out cy); yes (g.x + cx == Games.Blocks.COLS - 1, "at the right"); }
        g.hard_drop ();
        eq (g.lines.to_string (), "2", "two rows cleared");
        yes (g.score >= 300, "two rows at level 1, and the drop: %d".printf (g.score));

        var h = new Games.Blocks (2);
        for (int i = 0; i < 20; i++) h.move (-1);
        for (int i = 0; i < 4; i++) h.rotate (1);
        for (int i = 0; i < 4; i++) { int cx, cy; Games.Blocks.cell (h.piece, h.rotation, i, out cx, out cy); yes (h.x + cx >= 0 && h.x + cx < Games.Blocks.COLS, "inside the well"); }

        var full = new Games.Blocks (3);
        for (int i = 0; i < 200 && !full.over; i++) full.hard_drop ();
        yes (full.over, "the game ends when the well is full");
        yes (new Games.Blocks (1).step_seconds == 0.8, "level 1: a step every 0.8 s");
    });

    Test.add_func ("/mahjongg", () => {
        var g = new Games.Mahjongg (4);
        eq (g.tiles.length.to_string (), "136", "136 tiles");
        int[] count = new int[Games.Mahjongg.FACES];
        foreach (var t in g.tiles) count[t.face]++;
        foreach (var c in count) yes (c == 4, "four of each face");
        for (int seed = 0; seed < 5; seed++) {
            var b = new Games.Mahjongg (seed);
            for (int i = 0; i < 200 && !b.won; i++) {
                Games.Tile? x, y;
                if (b.hint (out x, out y)) yes (b.try_remove (x, y), "a hinted pair goes");
                else b.shuffle ();
            }
            yes (b.won, "board %d cleared".printf (seed));
        }
        var m = new Games.Mahjongg (5);
        Games.Tile? covered = null, other = null;
        foreach (var t in m.tiles) if (t.layer == 0 && !m.is_free (t)) { covered = t; break; }
        foreach (var t in m.tiles) if (t != covered && t.face == covered.face) { other = t; break; }
        yes (!m.try_remove (covered, other), "a covered tile stays");
        yes (!m.undo (), "nothing to undo");
        // every face has its own picture on GNOME Mahjongg's sheet
        bool[] used = new bool[43];
        for (int f = 0; f < Games.Mahjongg.FACES; f++) {
            int i = Games.Mahjongg.sheet_index (f);
            yes (i >= 0 && i <= 41 && !used[i], "face %d has its own picture".printf (f));
            used[i] = true;
        }
        yes (Games.Mahjongg.sheet_index (27) == 12 && Games.Mahjongg.sheet_index (33) == 37, "the East wind, the white dragon");
    });

    Test.add_func ("/gems", () => {
        for (int seed = 0; seed < 10; seed++) {
            var g = new Games.Gems (seed);
            yes (g.match_count () == 0, "no lines to begin with");
            yes (g.has_move (), "a move to make");
        }
        var g = new Games.Gems (6);
        int ax, ay, bx, by;
        yes (g.find_move (out ax, out ay, out bx, out by), "a move");
        yes (g.try_swap (ax, ay, bx, by), "the swap makes a line");
        int chain = 0;
        int[] fell;
        while (g.settle (++chain, out fell) > 0) { }
        yes (g.score > 0, "points");
        yes (g.match_count () == 0, "settled");
        for (int x = 0; x < Games.Gems.SIZE; x++) for (int y = 0; y < Games.Gems.SIZE; y++)
            yes (g.board[x, y] >= 0 && g.board[x, y] < Games.Gems.KINDS, "every cell holds a gem");
        yes (!g.try_swap (0, 0, 2, 0), "only neighbours swap");
    });

    Test.add_func ("/pong", () => {
        var l = Games.pong_levels ();
        eq (l.length.to_string (), "4", "four levels");
        for (int i = 1; i < l.length; i++)
            yes (l[i].ball > l[i - 1].ball && l[i].ai_speed > l[i - 1].ai_speed && l[i].ai_error < l[i - 1].ai_error, "harder step by step");
    });

    Test.add_func ("/scores", () => {
        try {
            var dir = DirUtils.make_tmp ("scores-XXXXXX");
            var settings = Path.build_filename (dir, "settings.json");
            FileUtils.set_contents (settings, "{\"Theme\":\"Dark\",\"PongBest\":17,\"BlocksBest\":12000,\"MahjonggTheme\":\"Postmodern\",\"PongLevel\":2}");
            var file = Path.build_filename (dir, "games.ini");
            var s = new Games.Scores (file, settings);
            yes (s.number ("PongBest") == 17 && s.number ("BlocksBest") == 12000, "the scores the shell kept, taken over");
            yes (s.number ("PongLevel") == 2 && s.text ("MahjonggTheme", "Smooth") == "Postmodern", "and the choices");
            yes (s.number ("GemsBest") == 0, "none yet: 0");
            yes (!s.best ("BlocksBest", 900) && s.best ("BlocksBest", 15000), "only a better score is a best");
            // another game saves meanwhile: both stay
            var other = new Games.Scores (file, settings);
            other.put ("GemsBest", 420);
            yes (other.best ("BreakerBest", 760), "Brick Breaker best saved");
            s.put ("PongAiWins", 3);
            var again = new Games.Scores (file, settings);
            yes (again.number ("GemsBest") == 420 && again.number ("PongAiWins") == 3 && again.number ("BlocksBest") == 15000, "nothing lost");
            FileUtils.set_contents (settings, "{\"PongBest\":99}");
            yes (new Games.Scores (file, settings).number ("PongBest") == 17, "taken over once, not again");
            yes (again.number ("BreakerBest") == 760, "Brick Breaker best kept");
            again.reset_scores ();
            yes (again.number ("GemsBest") == 0 && again.number ("BlocksBest") == 0 && again.number ("BreakerBest") == 0, "scores reset");
            yes (again.number ("PongLevel") == 2 && again.text ("MahjonggTheme", "Smooth") == "Postmodern", "choices preserved");
            s.increment ("PongAiWins");
            yes (s.number ("PongAiWins") == 1 && s.best ("PongBest", 2), "open games honor the reset");
            eq (Games.grouped (1234567), "1,234,567", "thousands grouped");
            eq (Games.grouped (12), "12", "small numbers as they are");
            new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait ();
        } catch (Error e) { error (e.message); }
    });

    return Test.run ();
}
