// SPDX-License-Identifier: GPL-3.0-or-later
namespace Games {

public class Minefield : Object {
    public const int SIDE = 10;
    public const int SIZE = SIDE * SIDE;
    public bool[] mined = new bool[SIZE];
    public bool[] opened = new bool[SIZE];
    public bool[] flagged = new bool[SIZE];
    public int count;
    public int flags;
    public int cleared;
    public int hit = -1;
    public bool scanned;
    public bool won { get { return cleared == SIZE - count; } }
    public bool finished { get { return won || hit >= 0; } }

    public Minefield (int mines) {
        count = mines.clamp (1, SIZE - 9);
    }

    private bool nearby (int a, int b) {
        return (a % SIDE - b % SIDE).abs () <= 1 && (a / SIDE - b / SIDE).abs () <= 1;
    }

    private int around (int cell, bool[] marks) {
        int n = 0;
        for (int i = 0; i < SIZE; i++)
            if (i != cell && marks[i] && nearby (i, cell)) n++;
        return n;
    }

    public int clue (int cell) {
        return around (cell, mined);
    }

    public void flag (int cell) {
        if (finished || opened[cell]) return;
        flagged[cell] = !flagged[cell];
        flags += flagged[cell] ? 1 : -1;
    }

    public void reveal (int cell) {
        if (finished || flagged[cell]) return;
        // Wait for the opening move so even its neighbours are safe.
        if (cleared == 0) {
            for (int left = count; left > 0;) {
                int i = Random.int_range (0, SIZE);
                if (mined[i] || nearby (cell, i)) continue;
                mined[i] = true;
                left--;
            }
        }
        if (!opened[cell]) uncover (cell);
        else if (around (cell, flagged) == clue (cell)) expand (cell);
    }

    private void uncover (int cell) {
        if (finished || opened[cell] || flagged[cell]) return;
        if (mined[cell]) {
            hit = cell;
            return;
        }
        opened[cell] = true;
        cleared++;
        if (clue (cell) == 0) expand (cell);
    }

    private void expand (int cell) {
        for (int i = 0; i < SIZE; i++)
            if (nearby (cell, i)) uncover (i);
    }

    // Prefer the edge of explored ground. Never spend a scan on a flag.
    public int scan () {
        if (finished || scanned || cleared == 0) return -1;
        int target = -1;
        for (int i = 0; i < SIZE; i++) {
            if (opened[i] || flagged[i] || mined[i]) continue;
            target = i;
            if (around (i, opened) > 0) break;
        }
        if (target >= 0) {
            scanned = true;
            uncover (target);
        }
        return target;
    }
}
}
