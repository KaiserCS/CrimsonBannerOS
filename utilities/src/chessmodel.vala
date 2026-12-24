// SPDX-License-Identifier: GPL-3.0-or-later
// Squares run from a1 (0) to h8 (63). White pieces are positive, black negative.
namespace Games {
public struct ChessMove {
    public int start;
    public int end;
    public int promotion;

    public ChessMove (int a, int b, int promote = 0) {
        start = a;
        end = b;
        promotion = promote;
    }

    public string notation () {
        return Chess.square (start) + Chess.square (end) + (promotion == 0 ? "" : "  nbrq".substring (promotion, 1));
    }
}

public class Chess : Object {
    public const int PAWN = 1;
    public const int KNIGHT = 2;
    public const int BISHOP = 3;
    public const int ROOK = 4;
    public const int QUEEN = 5;
    public const int KING = 6;
    public int[] cells = new int[64];
    public int turn = 1;
    public Chess? previous;
    public ChessMove last;
    // One bit for each rook's original corner, in square order.
    private int rights = 15;
    private int ep = -1;
    private int quiet;
    private string? written;

    public Chess () {
        int[] row = {ROOK, KNIGHT, BISHOP, QUEEN, KING, BISHOP, KNIGHT, ROOK};
        for (int i = 0; i < 8; i++) {
            cells[i] = row[i];
            cells[i + 8] = PAWN;
            cells[48 + i] = -PAWN;
            cells[56 + i] = -row[i];
        }
    }

    public static string square (int i) {
        return "%c%d".printf ('a' + i % 8, 1 + i / 8);
    }

    private static int corner (int i) {
        switch (i) {
            case 0: return 1;
            case 7: return 2;
            case 56: return 4;
            case 63: return 8;
            default: return 0;
        }
    }

    // Called only for generated moves. Keeping positions immutable makes undo exact.
    public Chess.after (Chess p, ChessMove m) {
        previous = p;
        last = m;
        turn = -p.turn;
        int a = m.start, b = m.end, piece = p.cells[a].abs ();
        cells = p.cells;
        rights = p.rights & ~(corner (a) | corner (b));
        quiet = piece == PAWN || cells[b] != 0 ? 0 : p.quiet + 1;
        if (piece == PAWN) {
            if (b == p.ep) cells[b + 8 * turn] = 0;
            if ((b - a).abs () == 16) ep = (a + b) / 2;
        }
        if (piece == KING) {
            rights &= p.turn == 1 ? 12 : 3;
            if ((b - a).abs () == 2) {
                cells[b > a ? a + 3 : a - 4] = 0;
                cells[(a + b) / 2] = ROOK * p.turn;
            }
        }
        cells[b] = m.promotion == 0 ? cells[a] : m.promotion * p.turn;
        cells[a] = 0;
    }

    private bool clear_path (int a, int b) {
        int dx = (b % 8 - a % 8).clamp (-1, 1);
        int dy = (b / 8 - a / 8).clamp (-1, 1);
        int step = dy * 8 + dx;
        for (int i = a + step; i != b; i += step)
            if (cells[i] != 0) return false;
        return true;
    }

    private bool attacks (int a, int b) {
        int x = (b % 8 - a % 8).abs (), y = (b / 8 - a / 8).abs ();
        if (a == b) return false;
        switch (cells[a].abs ()) {
            case PAWN: return x == 1 && b / 8 - a / 8 == cells[a];
            case KNIGHT: return x * y == 2;
            case BISHOP: return x == y && clear_path (a, b);
            case ROOK: return (x == 0 || y == 0) && clear_path (a, b);
            case QUEEN: return (x == y || x == 0 || y == 0) && clear_path (a, b);
            case KING: return x <= 1 && y <= 1;
            default: return false;
        }
    }

    private bool threatened (int b, int side) {
        for (int a = 0; a < 64; a++)
            if (cells[a] * side < 0 && attacks (a, b)) return true;
        return false;
    }

    public bool check (int side) {
        for (int i = 0; i < 64; i++)
            if (cells[i] == KING * side) return threatened (i, side);
        return true;
    }

    private bool candidate (int a, int b) {
        if (cells[b] * turn > 0) return false;
        int piece = cells[a] * turn;
        if (piece == PAWN) {
            if (attacks (a, b)) return cells[b] != 0 || ep == b;
            if (cells[b] != 0) return false;
            if (b - a == turn * 8) return true;
            return b - a == turn * 16 && a / 8 == (turn == 1 ? 1 : 6) && cells[a + turn * 8] == 0;
        }
        if (piece == KING && (b - a).abs () == 2 && a == (turn == 1 ? 4 : 60)) {
            int rook = b > a ? a + 3 : a - 4;
            return (rights & corner (rook)) != 0 && cells[rook] == turn * ROOK && clear_path (a, rook)
                && !threatened (a, turn) && !threatened ((a + b) / 2, turn);
        }
        return attacks (a, b);
    }

    public ChessMove[] moves () {
        ChessMove[] result = {};
        for (int a = 0; a < 64; a++) {
            if (cells[a] * turn <= 0) continue;
            for (int b = 0; b < 64; b++) {
                if (!candidate (a, b)) continue;
                var m = ChessMove (a, b);
                if (new Chess.after (this, m).check (turn)) continue;
                if (cells[a].abs () == PAWN && (b < 8 || b >= 56)) {
                    for (int piece = QUEEN; piece >= KNIGHT; piece--) result += ChessMove (a, b, piece);
                } else result += m;
            }
        }
        return result;
    }

    // An en passant target distinguishes positions only if a legal capture exists.
    private int effective_ep () {
        if (ep >= 0) {
            foreach (var m in moves ())
                if (m.end == ep && cells[m.start].abs () == PAWN && m.start % 8 != ep % 8) return ep;
        }
        return -1;
    }

    private bool same (Chess other) {
        if (turn != other.turn || rights != other.rights) return false;
        for (int i = 0; i < 64; i++)
            if (cells[i] != other.cells[i]) return false;
        return effective_ep () == other.effective_ep ();
    }

    private bool insufficient () {
        int minors = 0, colour = -1;
        bool knight = false;
        for (int i = 0; i < 64; i++) {
            int piece = cells[i].abs ();
            if (piece == 0 || piece == KING) continue;
            if (piece == KNIGHT) knight = true;
            else if (piece == BISHOP) {
                int shade = (i / 8 + i % 8) % 2;
                if (colour >= 0 && colour != shade) return false;
                colour = shade;
            } else return false;
            minors++;
        }
        return minors <= 1 || !knight;
    }

    public string outcome (ChessMove[] legal) {
        if (legal.length == 0) {
            if (!check (turn)) return "Stalemate";
            return turn == 1 ? "Black wins by checkmate" : "White wins by checkmate";
        }
        if (insufficient ()) return "Draw by insufficient material";
        if (quiet >= 100) return "Draw by fifty-move rule";
        int count = 1;
        for (var p = previous; p != null; p = p.previous)
            if (same (p) && ++count == 3) return "Draw by repetition";
        return "";
    }

    // The pawn taken in passing stands beside the square the move ends on.
    private int captured () {
        if (previous == null) return 0;
        int piece = previous.cells[last.end];
        return piece == 0 && last.end == previous.ep && previous.cells[last.start].abs () == PAWN ? PAWN * turn : piece;
    }

    /// The pieces of one side taken so far, the most valuable first.
    public int[] taken (int side) {
        int[] counts = new int[KING];
        for (var p = this; p.previous != null; p = p.previous)
            if (p.captured () * side > 0) counts[p.captured ().abs ()]++;
        int[] result = {};
        for (int piece = QUEEN; piece >= PAWN; piece--)
            for (int i = 0; i < counts[piece]; i++) result += piece * side;
        return result;
    }

    /// The last move as players write it (Nf3, exd5, O-O, b8=Q+), with English piece letters.
    public string san () {
        if (written == null) written = write_move ();
        return written;
    }

    /// Every move so far, as san () writes it.
    public string[] score () {
        var moves = new GenericArray<string> ();
        for (var p = this; p.previous != null; p = p.previous) moves.insert (0, p.san ());
        return moves.data;
    }

    private string write_move () {
        if (previous == null) return "";
        int a = last.start, b = last.end, piece = previous.cells[a].abs ();
        var text = new StringBuilder ();
        if (piece == KING && (b - a).abs () == 2) text.append (b > a ? "O-O" : "O-O-O");
        else {
            bool takes = captured () != 0;
            if (piece == PAWN) {
                if (takes) text.append (square (a).substring (0, 1));
            } else {
                text.append ("  NBRQK".substring (piece, 1));
                // Another piece of the same kind could have gone there: say the file, else the rank, else both.
                bool other = false, file = false, rank = false;
                foreach (var m in previous.moves ()) {
                    if (m.end != b || m.start == a || previous.cells[m.start] != previous.cells[a]) continue;
                    other = true;
                    if (m.start % 8 == a % 8) file = true;
                    if (m.start / 8 == a / 8) rank = true;
                }
                if (other && (!file || rank)) text.append (square (a).substring (0, 1));
                if (file) text.append (square (a).substring (1));
            }
            if (takes) text.append_c ('x');
            text.append (square (b));
            if (last.promotion != 0) text.append ("=" + "  NBRQ".substring (last.promotion, 1));
        }
        if (check (turn)) text.append_c (moves ().length == 0 ? '#' : '+');
        return text.str;
    }

    private static int centre (int i) {
        return 14 - (i % 8 * 2 - 7).abs () - (i / 8 * 2 - 7).abs ();
    }

    private int gain (ChessMove m) {
        const int[] values = {0, 100, 320, 335, 500, 900, 0};
        int piece = cells[m.start].abs ();
        int score = values[cells[m.end].abs ()];
        if (piece == PAWN && ep == m.end) score += 100;
        if (m.promotion != 0) score += values[m.promotion] - 100;
        if (piece == KING && (m.start - m.end).abs () == 2) score += 45;
        return score + (centre (m.end) - centre (m.start)) * (piece == KING ? -3 : 4);
    }

    public ChessMove choose (ChessMove[] legal, bool easy = false) {
        if (easy && Random.boolean ()) return legal[Random.int_range (0, legal.length)];
        int best = int.MIN;
        var choice = legal[0];
        foreach (var m in legal) {
            var next = new Chess.after (this, m);
            var replies = next.moves ();
            int score = gain (m) + Random.int_range (0, 8);
            if (replies.length == 0) {
                if (next.check (next.turn)) return m;
                score = 0;
            } else if (!easy) {
                int risk = 0;
                foreach (var reply in replies) risk = int.max (risk, next.gain (reply));
                score -= risk;
            }
            if (score > best) { best = score; choice = m; }
        }
        return choice;
    }
}
}
