// SPDX-License-Identifier: GPL-3.0-or-later
// A screen as the compositor describes it, and where the screens go when one of them changes: the others keep their
// places beside it. GLib only, so the tests can run it.

public class ScreenInfo : Object {
    public string name = "";
    public string description = "";
    public bool on;
    public bool primary;
    public bool nested;
    public int width;
    public int height;
    public int mhz;
    public double scale = 1;
    public int x;
    public int y;
    public int transform;                 // 0 normal, 1 = 90°, 2 = 180°, 3 = 270°
    public string[] modes = {};           // "WxH@mHz"
    public string preferred = "";

    public int logical_width () {
        int w = transform % 2 == 1 ? height : width;
        return (int) Math.round (w / double.max (0.5, scale));
    }

    public int logical_height () {
        int h = transform % 2 == 1 ? width : height;
        return (int) Math.round (h / double.max (0.5, scale));
    }

    public string mode () { return mhz > 0 ? "%dx%d@%d".printf (width, height, mhz) : "%dx%d".printf (width, height); }

    public bool same_as (ScreenInfo o) {
        return on == o.on && width == o.width && height == o.height && mhz == o.mhz && Math.fabs (scale - o.scale) < 0.001
               && x == o.x && y == o.y && transform == o.transform;
    }

    /// What the compositor is told about a screen, to change or to put back.
    public ScreenInfo placed () {
        var s = new ScreenInfo ();
        s.name = name;
        s.on = on;
        s.width = width;
        s.height = height;
        s.mhz = mhz;
        s.scale = scale;
        s.x = x;
        s.y = y;
        s.transform = transform;
        return s;
    }
}

namespace DisplayArrange {
    /// The side of the main screen another one is on.
    public string side (ScreenInfo screen, ScreenInfo main) {
        if (screen.x >= main.x + main.logical_width ()) return "right";
        if (screen.x + screen.logical_width () <= main.x) return "left";
        if (screen.y + screen.logical_height () <= main.y) return "above";
        return screen.y >= main.y + main.logical_height () ? "below" : "right";
    }

    /// The side of the main screen a screen is nearest to once it's been dragged this far.
    public string nearest_side (ScreenInfo screen, ScreenInfo main, int by_x, int by_y) {
        double w = (screen.logical_width () + main.logical_width ()) / 2.0, h = (screen.logical_height () + main.logical_height ()) / 2.0;
        double x = (screen.x + by_x + screen.logical_width () / 2.0 - main.x - main.logical_width () / 2.0) / w;
        double y = (screen.y + by_y + screen.logical_height () / 2.0 - main.y - main.logical_height () / 2.0) / h;
        if (Math.fabs (x) >= Math.fabs (y)) return x < 0 ? "left" : "right";
        return y < 0 ? "above" : "below";
    }

    private bool overlap (int a, int a_length, int b, int b_length) { return a < b + b_length && b < a + a_length; }

    /// The screens to set when `screen` becomes `next` (its mode, scale and rotation chosen), that one first. It keeps
    /// its place unless `where` names another side of the main screen, and the screens past an edge of it that moves
    /// move as far, so they don't end up on top of each other or apart.
    public ScreenInfo[] plan (ScreenInfo[] all, ScreenInfo screen, ScreenInfo main, ScreenInfo next, string where) {
        ScreenInfo[] changes = { next };
        next.x = screen.x;
        next.y = screen.y;
        if (!next.on) return changes;
        int w = screen.logical_width (), h = screen.logical_height ();
        if (screen != main) {
            bool stays = screen.on && where == side (screen, main);
            switch (where) {
            case "left":
                next.x = (stays ? screen.x + w : main.x) - next.logical_width ();
                if (!stays) next.y = main.y;
                break;
            case "above":
                next.y = (stays ? screen.y + h : main.y) - next.logical_height ();
                if (!stays) next.x = main.x;
                break;
            case "below":
                if (!stays) { next.x = main.x; next.y = main.y + main.logical_height (); }
                break;
            default:
                if (!stays) { next.x = main.x + main.logical_width (); next.y = main.y; }
                break;
            }
            if (!stays) return changes;
        }
        int left = next.x - screen.x, right = next.x + next.logical_width () - (screen.x + w);
        int top = next.y - screen.y, bottom = next.y + next.logical_height () - (screen.y + h);
        foreach (var other in all) {
            if (other == screen || other == main || !other.on) continue;
            var moved = other.placed ();
            if (overlap (other.y, other.logical_height (), screen.y, h)) {
                if (other.x >= screen.x + w) moved.x += right;
                else if (other.x + other.logical_width () <= screen.x) moved.x += left;
            } else if (overlap (other.x, other.logical_width (), screen.x, w)) {
                if (other.y >= screen.y + h) moved.y += bottom;
                else moved.y += top;
            }
            if (moved.x != other.x || moved.y != other.y) changes += moved;
        }
        return changes;
    }
}
