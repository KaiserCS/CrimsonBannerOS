// SPDX-License-Identifier: GPL-3.0-or-later
using Games;

int main () {
    var b = new Breaker ();
    assert (b.left == 84 && b.lives == 3);
    b.move_to (-20);
    assert (b.bat == b.half && b.x == b.bat);
    b.serve ();
    b.pause ();
    double y = b.y;
    b.step (1, 1);
    assert (b.y == y && b.bat == b.half);
    b.pause ();
    b.step (0.1, 1);
    assert (b.y < y && b.bat > b.half);

    // A full-speed vertical shot must not skip a brick within a slow frame.
    b.level = 12;
    b.x = Breaker.bx (72) + 30;
    b.y = 355;
    b.vx = 0;
    b.vy = -b.speed;
    b.step (0.1, 0);
    assert (b.vy > 0 && !b.bricks[72] && b.score == 10 && b.left == 83);
    b.x = 11;
    b.vx = -300;
    b.step (0.01, 0);
    assert (b.vx > 0);
    b.x = b.bat - b.half * 0.8;
    b.y = Breaker.BAT_Y - Breaker.RADIUS - 1;
    b.step (0.01, 0);
    assert (b.vx < 0 && b.vy < 0);
    assert ((Math.sqrt (b.vx * b.vx + b.vy * b.vy) - b.speed).abs () < 0.01);

    // Last brick, hit from the side.
    for (int i = 0; i < b.bricks.length; i++) b.bricks[i] = i == 1;
    b.left = 1;
    b.x = Breaker.bx (1) - 11;
    b.y = Breaker.by (1) + 18;
    b.vx = 500;
    b.vy = 0;
    b.step (0.01, 0);
    assert (b.level == 13 && b.score == 80 && b.left == 84 && b.phase == Breaker.Phase.READY);
    for (int i = 2; i >= 0; i--) {
        b.serve ();
        b.x = 25;
        b.y = 560;
        b.vx = 0;
        b.vy = 500;
        b.step (0.25, 0);
        assert (b.lives == i && b.score == 80);
    }
    b.serve ();
    assert (b.phase == Breaker.Phase.OVER);
    return 0;
}
