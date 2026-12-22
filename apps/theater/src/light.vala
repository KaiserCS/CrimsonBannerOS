// SPDX-License-Identifier: GPL-3.0-or-later
// The light a picture throws on the room, as pixels alone: the picture far out of focus, no brighter anywhere than
// white words can be read on. No GTK here, so the tests can measure it.
namespace Theater {

/// The brightest the room's wall gets, as a share of white's luminance: white on it is 7:1, the quieter words 4.5:1.
public const double WALL_LIGHT = 0.095;

/// The size a picture is read at for this, and the size its light is made.
public const int LAMP_W = 64;
public const int LAMP_H = 36;
public const int WALL_W = 480;
public const int WALL_H = 270;

public double linear (double v) { return v <= 0.04045 ? v / 12.92 : Math.pow ((v + 0.055) / 1.055, 2.4); }
private double coded (double v) { return v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow (v, 1 / 2.4) - 0.055; }
private double luminance (double r, double g, double b) { return 0.2126 * r + 0.7152 * g + 0.0722 * b; }

/// Each pixel the mean of those within r, three times over, which is as good as a lens. Three numbers to a pixel.
public void soften (float[] p, int w, int h, int r) {
    var line = new float[int.max (w, h) * 3];
    for (int pass = 0; pass < 3; pass++) {
        for (int y = 0; y < h; y++) soften_line (p, y * w * 3, 3, w, r, line);
        for (int x = 0; x < w; x++) soften_line (p, x * 3, w * 3, h, r, line);
    }
}
private void soften_line (float[] p, int from, int step, int n, int r, float[] line) {
    for (int c = 0; c < 3; c++) {
        double sum = 0;
        for (int i = -r; i <= r; i++) sum += p[from + i.clamp (0, n - 1) * step + c];
        for (int i = 0; i < n; i++) {
            line[i] = (float) (sum / (2 * r + 1));
            sum += p[from + int.min (i + r + 1, n - 1) * step + c] - p[from + int.max (i - r, 0) * step + c];
        }
        for (int i = 0; i < n; i++) p[from + i * step + c] = line[i];
    }
}

/// The wall, WALL_W by WALL_H in RGB, lit by a picture LAMP_W by LAMP_H.
public uint8[] wall_lit_by (uint8[] picture) {
    var small = new float[LAMP_W * LAMP_H * 3];
    for (int i = 0; i < small.length; i++) small[i] = (float) linear (picture[i] / 255.0);
    soften (small, LAMP_W, LAMP_H, 3);
    var wall = new float[WALL_W * WALL_H * 3];
    for (int y = 0; y < WALL_H; y++) for (int x = 0; x < WALL_W; x++) {
        double sx = ((x + 0.5) * LAMP_W / WALL_W - 0.5).clamp (0, LAMP_W - 1.001), sy = ((y + 0.5) * LAMP_H / WALL_H - 0.5).clamp (0, LAMP_H - 1.001);
        int ix = (int) sx, iy = (int) sy, at = (iy * LAMP_W + ix) * 3;
        double fx = sx - ix, fy = sy - iy;
        for (int c = 0; c < 3; c++)
            wall[(y * WALL_W + x) * 3 + c] = (float) ((small[at + c] * (1 - fx) + small[at + 3 + c] * fx) * (1 - fy)
                + (small[at + LAMP_W * 3 + c] * (1 - fx) + small[at + LAMP_W * 3 + 3 + c] * fx) * fy);
    }
    soften (wall, WALL_W, WALL_H, 4);
    var lit = new uint8[wall.length];
    var grain = new Rand.with_seed (7);
    for (int y = 0; y < WALL_H; y++) {
        // darker to the floor, where the keys are named
        double fall = 1 - 0.62 * Math.pow (y / (double) WALL_H, 1.4);
        for (int x = 0; x < WALL_W; x++) {
            int at = (y * WALL_W + x) * 3;
            double r = wall[at], g = wall[at + 1], b = wall[at + 2], l = luminance (r, g, b);
            // richer than the picture, since it's so much darker
            r = double.max (0, l + (r - l) * 1.12); g = double.max (0, l + (g - l) * 1.12); b = double.max (0, l + (b - l) * 1.12);
            l = double.max (luminance (r, g, b), 0.0001);
            double to = WALL_LIGHT * (1 - Math.exp (-l * 3.2 / WALL_LIGHT * 0.45)) * fall / l;
            // (a grain too fine to see, or so dark a slope shows its steps)
            double n = grain.next_double () - 0.5;
            lit[at] = (uint8) (coded (double.min (1, r * to)) * 255 + n).clamp (0, 255);
            lit[at + 1] = (uint8) (coded (double.min (1, g * to)) * 255 + n).clamp (0, 255);
            lit[at + 2] = (uint8) (coded (double.min (1, b * to)) * 255 + n).clamp (0, 255);
        }
    }
    return lit;
}

/// A picture for something that has only a colour: a lamp of it at the upper left of a grey room, a quieter light than
/// a picture's, which has more than one colour in it.
public uint8[] pool_of (double r, double g, double b) {
    var p = new uint8[LAMP_W * LAMP_H * 3];
    for (int y = 0; y < LAMP_H; y++) for (int x = 0; x < LAMP_W; x++) {
        double dx = (x - LAMP_W * 0.24) / (LAMP_W * 0.62), dy = (y - LAMP_H * 0.10) / (LAMP_H * 0.95);
        double k = Math.exp (-(dx * dx + dy * dy) * 1.1);
        int at = (y * LAMP_W + x) * 3;
        p[at] = (uint8) (255 * (0.12 + 0.44 * r * k));
        p[at + 1] = (uint8) (255 * (0.12 + 0.44 * g * k));
        p[at + 2] = (uint8) (255 * (0.13 + 0.44 * b * k));
    }
    return p;
}

}
