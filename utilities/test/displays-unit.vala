// SPDX-License-Identifier: GPL-3.0-or-later
// Settings → Displays: where the screens go when one of them changes.

ScreenInfo screen (string name, int width, int height, int x, int y, double scale = 1) {
    var s = new ScreenInfo ();
    s.name = name;
    s.on = true;
    s.width = width;
    s.height = height;
    s.mhz = 60000;
    s.scale = scale;
    s.x = x;
    s.y = y;
    return s;
}

ScreenInfo scaled (ScreenInfo s, double scale) {
    var next = s.placed ();
    next.scale = scale;
    return next;
}

void at (ScreenInfo s, string name, int x, int y) {
    if (s.name != name || s.x != x || s.y != y) error ("%s at %d,%d, not %s at %d,%d", s.name, s.x, s.y, name, x, y);
}

void main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/displays/main-resized", () => {
        var a = screen ("a", 3840, 2160, 0, 0, 2);
        var b = screen ("b", 1920, 1080, 1920, 0);
        var c = screen ("c", 1920, 1080, 3840, 0);
        var below = screen ("d", 1920, 1080, 0, 1080);
        var plan = DisplayArrange.plan ({ a, b, c, below }, a, a, scaled (a, 1), "");
        assert (plan.length == 4);
        at (plan[0], "a", 0, 0);
        at (plan[1], "b", 3840, 0);
        at (plan[2], "c", 5760, 0);
        at (plan[3], "d", 0, 2160);
        assert (b.x == 1920);              // the old places are kept, for Go back
    });
    Test.add_func ("/displays/keeps-its-place", () => {
        var a = screen ("a", 1920, 1080, 0, 0);
        var b = screen ("b", 1920, 1080, 1920, 300);
        var c = screen ("c", 1920, 1080, 3840, 0);
        var next = b.placed ();
        next.mhz = 50000;
        var plan = DisplayArrange.plan ({ a, b, c }, c, a, scaled (c, 1.5), "right");
        assert (plan.length == 1);
        at (plan[0], "c", 3840, 0);        // not on top of b
        plan = DisplayArrange.plan ({ a, b, c }, b, a, next, "right");
        assert (plan.length == 1);
        at (plan[0], "b", 1920, 300);
    });
    Test.add_func ("/displays/left-and-above", () => {
        var a = screen ("a", 1920, 1080, 0, 0);
        var b = screen ("b", 3840, 2160, -1920, 0, 2);
        var c = screen ("c", 1280, 720, -3200, 0);
        var plan = DisplayArrange.plan ({ a, b, c }, b, a, scaled (b, 1), "left");
        assert (plan.length == 2);
        at (plan[0], "b", -3840, 0);
        at (plan[1], "c", -5120, 0);
        var up = screen ("up", 3840, 2160, 200, -1080, 2);
        var right = screen ("right", 1920, 1080, 1920, 0);
        plan = DisplayArrange.plan ({ a, up, right }, up, a, scaled (up, 1), "above");
        assert (plan.length == 1);         // the one beside the main screen isn't beside this one
        at (plan[0], "up", 200, -2160);
    });
    Test.add_func ("/displays/moved-and-turned-on", () => {
        var a = screen ("a", 1920, 1080, 0, 0);
        var b = screen ("b", 1280, 720, 1920, 0);
        at (DisplayArrange.plan ({ a, b }, b, a, b.placed (), "left")[0], "b", -1280, 0);
        at (DisplayArrange.plan ({ a, b }, b, a, b.placed (), "below")[0], "b", 0, 1080);
        var off = screen ("off", 1280, 720, 0, 0);
        off.on = false;
        var next = off.placed ();
        next.on = true;
        at (DisplayArrange.plan ({ a, off }, off, a, next, "right")[0], "off", 1920, 0);
        next = b.placed ();
        next.on = false;
        assert (DisplayArrange.plan ({ a, b }, b, a, next, "right").length == 1);
        var turned = b.placed ();
        turned.transform = 1;
        at (DisplayArrange.plan ({ a, b }, b, a, turned, "above")[0], "b", 0, -1280);
    });
    Test.add_func ("/displays/dragged", () => {
        var a = screen ("a", 1920, 1080, 0, 0);
        var b = screen ("b", 1280, 720, 1920, 0);
        assert (DisplayArrange.nearest_side (b, a, 0, 40) == "right");
        assert (DisplayArrange.nearest_side (b, a, -3300, 100) == "left");
        assert (DisplayArrange.nearest_side (b, a, -1600, -800) == "above");
        assert (DisplayArrange.nearest_side (b, a, -1600, 1100) == "below");
    });
    Test.run ();
}
