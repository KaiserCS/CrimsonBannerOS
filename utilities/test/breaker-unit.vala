// SPDX-License-Identifier: GPL-3.0-or-later
using Games;

int main () {
    test_bonuses ();
    test_layouts ();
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

// Place the ball below a brick for a repeatable hit without a frame clock.
void strike (Breaker game, int brick) {
    game.x = Breaker.bx (brick) + Breaker.BW / 2;
    game.y = Breaker.by (brick) + Breaker.BH + Breaker.RADIUS + 1;
    game.vx = 0;
    game.vy = -game.speed;
    game.step (0.005, 0);
}

void test_bonuses () {
    var game = new Breaker ();
    game.serve ();
    for (int i = 72; i < 75; i++) strike (game, i);
    assert (game.combo == 3 && game.score == 60 && game.drop == Breaker.Bonus.WIDE);
    double normal = game.half;
    game.move_to (game.drop_x);
    game.drop_y = Breaker.BAT_Y - 14;
    game.step (0.02, 0);
    assert (game.half > normal && game.drop == Breaker.Bonus.NONE);
    double remaining = game.wide;
    game.pause ();
    game.step (0.5, 0);
    assert (game.wide == remaining);
    game.pause ();
    game.wide = 0.01;
    game.step (0.02, 0);
    assert (game.half == normal);
    for (int i = 75; i < 80; i++) strike (game, i);
    assert (game.combo == 5 && game.score == 300 && game.drop == Breaker.Bonus.SHIELD);
    game.move_to (game.drop_x);
    game.drop_y = Breaker.BAT_Y;
    game.step (0.01, 0);
    assert (game.shield);
    game.x = 30;
    game.y = Breaker.BAT_Y - 20;
    game.vy = game.speed;
    game.step (0.23, 0);
    assert (!game.shield && game.vy < 0 && game.combo == 0 && game.lives == 3);
    game.drop = Breaker.Bonus.LIFE;
    game.drop_y = Breaker.BAT_Y;
    game.step (0.02, 0);
    assert (game.lives == 4 && game.drop == Breaker.Bonus.NONE);
    game.vy = game.speed;
    game.step (0.25, 0);
    assert (game.lives == 3 && game.phase == Breaker.Phase.READY);
}

void test_layouts () {
    var game = new Breaker ();
    int[] counts = { 84, 54, 64, 52, 84 };
    foreach (int expected in counts) {
        int count = 0;
        for (int i = 0; i < game.bricks.length; i++)
            if (game.bricks[i]) count++;
        assert (game.left == count && count == expected);
        game.serve ();
        game.left = 1;
        for (int i = 0; i < game.bricks.length; i++) game.bricks[i] = i == 77;
        strike (game, 77);
        assert (game.combo == 0 && game.phase == Breaker.Phase.READY);
    }
}
