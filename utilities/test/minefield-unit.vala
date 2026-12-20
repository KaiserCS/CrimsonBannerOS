// SPDX-License-Identifier: GPL-3.0-or-later
using Games;

int main () {
    Random.set_seed (42);
    foreach (int count in new int[] { 10, 16, 22 }) {
        for (int start = 0; start < Minefield.SIZE; start++) {
            var board = new Minefield (count);
            board.flag (start);
            board.reveal (start);
            assert (board.cleared == 0 && board.flags == 1 && board.scan () == -1);
            board.flag (start);
            board.reveal (start);
            assert (board.opened[start] && board.clue (start) == 0);
            int mines = 0;
            int mine = -1;
            for (int i = 0; i < Minefield.SIZE; i++) {
                if (board.mined[i]) {
                    assert (!board.opened[i]);
                    mines++;
                    mine = i;
                }
            }
            assert (mines == count);
            if (!board.finished) {
                int safe = board.scan ();
                assert (safe >= 0 && board.opened[safe] && board.scan () == -1);
            }
            if (start % 2 == 0 && !board.won) {
                board.reveal (mine);
                board.flag (mine);
                assert (board.hit == mine && !board.won && board.flags == 0);
            } else {
                for (int i = 0; i < Minefield.SIZE; i++)
                    if (!board.mined[i]) board.reveal (i);
                assert (board.won && board.hit == -1);
            }
        }
    }
    var edge = new Minefield (1);
    edge.mined[9] = true;
    edge.cleared = 1;
    edge.opened[8] = true;
    assert (edge.clue (10) == 0 && edge.clue (18) == 1);
    edge.flag (7);
    edge.reveal (8);
    assert (edge.hit == 9);
    return 0;
}
