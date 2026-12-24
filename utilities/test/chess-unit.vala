// SPDX-License-Identifier: GPL-3.0-or-later
using Games;

private Chess play (owned Chess p, string line) {
    foreach (var text in line.split (" ")) {
        bool found = false;
        foreach (var m in p.moves ()) {
            if (m.notation () != text) continue;
            p = new Chess.after (p, m);
            found = true;
            break;
        }
        assert (found);
    }
    return p;
}

private int nodes (Chess p, int depth) {
    var legal = p.moves ();
    if (depth == 1) return legal.length;
    int count = 0;
    foreach (var m in legal) count += nodes (new Chess.after (p, m), depth - 1);
    return count;
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/chess/opening", () => {
        var p = new Chess ();
        assert (nodes (p, 1) == 20);
        assert (nodes (p, 2) == 400);
        assert (nodes (p, 3) == 8902);
        assert (nodes (p, 4) == 197281);
        assert (p.previous == null && p.turn == 1);
    });
    Test.add_func ("/chess/castling", () => {
        var p = play (new Chess (), "e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 e1g1");
        assert (p.cells[6] == Chess.KING && p.cells[5] == Chess.ROOK && p.cells[7] == 0);
        assert (p.previous.cells[4] == Chess.KING && p.previous.cells[7] == Chess.ROOK);
        var q = play (p.previous, "h1g1 a7a6 g1h1 a6a5");
        foreach (var m in q.moves ()) assert (m.notation () != "e1g1");
        var r = play (new Chess (), "e2e4 b7b6 g1f3 c8a6 g2g3 g8f6 f1g2 h7h6");
        foreach (var m in r.moves ()) assert (m.notation () != "e1g1");
    });
    Test.add_func ("/chess/pawns", () => {
        var p = play (new Chess (), "e2e4 a7a6 e4e5 d7d5 e5d6");
        assert (p.cells[43] == Chess.PAWN && p.cells[35] == 0 && p.previous.cells[35] == -Chess.PAWN);
        var q = play (new Chess (), "a2a4 h7h5 a4a5 h5h4 a5a6 h4h3 a6b7 h3g2 b7a8n");
        assert (q.cells[56] == Chess.KNIGHT);
    });
    Test.add_func ("/chess/endings", () => {
        var p = play (new Chess (), "f2f3 e7e5 g2g4");
        var choice = p.choose (p.moves ());
        assert (choice.notation () == "d8h4");
        var mate = new Chess.after (p, choice);
        assert (mate.outcome (mate.moves ()) == "Black wins by checkmate");
        var q = play (new Chess (), "g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8");
        assert (q.outcome (q.moves ()) == "Draw by repetition");
        var r = new Chess ();
        r.cells = new int[64];
        r.cells[0] = Chess.KING;
        r.cells[18] = -Chess.KING;
        assert (r.outcome (r.moves ()) == "Draw by insufficient material");
        r.cells[17] = -Chess.QUEEN;
        assert (r.outcome (r.moves ()) == "Stalemate");
    });
    Test.add_func ("/chess/notation", () => {
        assert (new Chess ().san () == "" && new Chess ().score ().length == 0);
        assert (string.joinv (" ", play (new Chess (), "e2e4 e7e5 g1f3").score ()) == "e4 e5 Nf3");
        assert (play (new Chess (), "e2e4").san () == "e4");
        assert (play (new Chess (), "g1f3").san () == "Nf3");
        assert (play (new Chess (), "e2e4 d7d5 e4d5").san () == "exd5");
        assert (play (new Chess (), "e2e4 a7a6 e4e5 d7d5 e5d6").san () == "exd6");
        assert (play (new Chess (), "e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 e1g1").san () == "O-O");
        assert (play (new Chess (), "d2d4 d7d5 b1c3 b8c6 c1f4 c8f5 d1d2 d8d7 e1c1").san () == "O-O-O");
        assert (play (new Chess (), "a2a4 h7h5 a4a5 h5h4 a5a6 h4h3 a6b7 h3g2 b7a8n").san () == "bxa8=N");
        assert (play (new Chess (), "e2e4 e7e5 d1h5 b8c6 h5f7").san () == "Qxf7+");
        assert (play (new Chess (), "f2f3 e7e5 g2g4 d8h4").san () == "Qh4#");
        // one knight can reach d2, then two can, then two rooks on one file, then queens that need both
        assert (play (new Chess (), "g1f3 a7a6 d2d3 a6a5 f3d2 a5a4 b1c3 h7h6 d2b1 h6h5 c1g5 h5h4 b1d2").san () == "Nd2");
        assert (play (new Chess (), "g1f3 a7a6 d2d3 a6a5 c1g5 a5a4 b1d2").san () == "Nbd2");
        var r = new Chess ();
        r.cells = new int[64];
        r.cells[7] = Chess.KING;
        r.cells[62] = -Chess.KING;
        r.cells[0] = r.cells[32] = Chess.ROOK;
        assert (play (r, "a1a3").san () == "R1a3");
        r.cells[0] = r.cells[32] = 0;
        r.cells[24] = r.cells[27] = r.cells[0] = Chess.QUEEN;
        assert (play (r, "a4d1").san () == "Qa4d1");
    });
    Test.add_func ("/chess/taken", () => {
        var p = play (new Chess (), "e2e4 a7a6 e4e5 d7d5 e5d6 d8d6 f1a6 b8a6");
        var white = p.taken (1), black = p.taken (-1);
        assert (white.length == 2 && white[0] == Chess.BISHOP && white[1] == Chess.PAWN);
        assert (black.length == 2 && black[0] == -Chess.PAWN && black[1] == -Chess.PAWN);
        assert (p.previous.taken (1).length == 1);
        // a promoted pawn that is taken counts as what it became
        var q = play (new Chess (), "a2a4 h7h5 a4a5 h5h4 a5a6 h4h3 a6b7 h3g2 b7a8n g2h1q");
        assert (q.taken (-1)[0] == -Chess.ROOK && q.taken (1)[0] == Chess.ROOK);
    });
    return Test.run ();
}
