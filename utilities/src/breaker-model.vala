// SPDX-License-Identifier: GPL-3.0-or-later
namespace Games {

// Physics and drawing share a 960 × 640 field, independent of display scale.
public class Breaker : Object {
    public const int COLS = 12;
    public const int ROWS = 7;
    public const int WIDTH = 960;
    public const int HEIGHT = 640;
    public const int BAT_Y = 584;
    public const int RADIUS = 10;
    public const int BW = 72;
    public const int BH = 36;
    public enum Phase { READY, PLAYING, PAUSED, OVER }
    public Phase phase = Phase.READY;
    public bool[] bricks = new bool[COLS * ROWS];
    public int left;
    public int level = 1;
    public int lives = 3;
    public int score;
    public double bat = WIDTH / 2;
    public double half { get { return int.max (64, 104 - 4 * (level - 1)); } }
    public double speed { get { return int.min (760, 410 + 35 * (level - 1)); } }
    public double x;
    public double y;
    public double vx;
    public double vy;
    public int last_hit = -1;
    public double flash;

    public Breaker () {
        rack ();
    }

    public static int bx (int i) { return 26 + (i % COLS) * 76; }
    public static int by (int i) { return 36 + (i / COLS) * 42; }

    private void rack () {
        left = bricks.length;
        for (int i = 0; i < left; i++) bricks[i] = true;
        ready ();
    }

    private void ready () {
        phase = Phase.READY;
        flash = 0;
        move_to (WIDTH / 2);
    }

    public void move_to (double pos) {
        if (phase == Phase.PAUSED || phase == Phase.OVER) return;
        bat = pos.clamp (half, WIDTH - half);
        if (phase == Phase.READY) {
            x = bat;
            y = BAT_Y - RADIUS - 1;
        }
    }

    public void serve () {
        if (phase != Phase.READY) return;
        phase = Phase.PLAYING;
        vx = (bat > WIDTH / 2 ? -0.6 : 0.6) * speed;
        vy = -0.8 * speed;
    }

    public void pause () {
        if (phase == Phase.PLAYING) phase = Phase.PAUSED;
        else if (phase == Phase.PAUSED) phase = Phase.PLAYING;
    }

    public void step (double dt, int direction) {
        // Limit travel to two units per step, even on the fastest level.
        int steps = int.max (1, (int) Math.ceil (dt * speed / 2));
        double t = dt / steps;
        for (int n = 0; n < steps; n++) {
            if (direction != 0) move_to (bat + direction * 740 * t);
            if (phase != Phase.PLAYING) continue;
            flash = double.max (0, flash - t);
            x += vx * t;
            y += vy * t;
            if ((x <= RADIUS && vx < 0) || (x >= WIDTH - RADIUS && vx > 0)) {
                x = x.clamp (RADIUS, WIDTH - RADIUS);
                vx = -vx;
            }
            if (y <= RADIUS && vy < 0) {
                y = RADIUS;
                vy = -vy;
            }
            if (vy > 0 && y + RADIUS >= BAT_Y && y + RADIUS - vy * t < BAT_Y &&
                (x - bat).abs () <= half + RADIUS / 2) {
                // Strike near an end to send the ball across the field.
                double offset = ((x - bat) / half).clamp (-1, 1);
                if (offset.abs () < 0.14) offset = vx < 0 ? -0.14 : 0.14;
                vx = speed * offset * 0.88;
                vy = -Math.sqrt (speed * speed - vx * vx);
                y = BAT_Y - RADIUS;
            }
            if (y > HEIGHT + RADIUS) {
                if (--lives == 0) phase = Phase.OVER;
                else ready ();
                return;
            }
            if (y < by (bricks.length - 1) + BH + RADIUS) collide ();
        }
    }

    private void collide () {
        for (int i = 0; i < bricks.length; i++) {
            if (!bricks[i]) continue;
            double dx = x - x.clamp (bx (i), bx (i) + BW);
            double dy = y - y.clamp (by (i), by (i) + BH);
            double d2 = dx * dx + dy * dy;
            double dot = dx * vx + dy * vy;
            if (d2 > RADIUS * RADIUS || dot >= 0) continue;
            // Reflect about the closest point, including glancing corner hits.
            vx -= 2 * dot * dx / d2;
            vy -= 2 * dot * dy / d2;
            if (vy.abs () < speed * 0.28) {
                vy = (vy < 0 ? -0.28 : 0.28) * speed;
                vx = (vx < 0 ? -0.96 : 0.96) * speed;
            }
            bricks[i] = false;
            score += (ROWS - i / COLS) * 10;
            last_hit = i;
            flash = 0.24;
            if (--left == 0) {
                level++;
                rack ();
            }
            return;
        }
    }
}
}
