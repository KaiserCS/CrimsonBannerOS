// SPDX-License-Identifier: GPL-3.0-or-later
// The board to try Whiteboard with (--example, and the tests). Nothing done with it is saved.
namespace Whiteboard {

public Board example () {
    var b = new Board ("How a motion is decided");
    b.dots = true;
    var m = b.page.marks;
    m.add (new Mark (Kind.TEXT, "ink", 34, { 60, 40 }, "How a motion is decided"));
    string[] steps = { "Moved", "Discussed", "Voted on" };
    for (int i = 0; i < 3; i++) {
        double x = 60 + i * 250;
        m.add (new Mark (i == 1 ? Kind.OVAL : Kind.BOX, "ink", 4, { x, 140, x + 170, 220 }));
        m.add (new Mark (Kind.TEXT, "ink", 24, { x + 28, 164 }, steps[i]));
        if (i < 2) m.add (new Mark (Kind.ARROW, "red", 4, { x + 182, 180, x + 238, 180 }));
    }
    double[] wave = {};
    for (int i = 0; i <= 40; i++) { wave += 310 + i * 4.25; wave += 246 + 7 * Math.sin (i * 0.7); }
    m.add (new Mark (Kind.PEN, "blue", 4, wave));
    m.add (new Mark (Kind.TEXT, "blue", 24, { 300, 276 }, "Who hasn't\nspoken yet?"));
    m.add (new Mark (Kind.LINE, "green", 4, { 560, 300, 730, 300 }));
    m.add (new Mark (Kind.TEXT, "green", 24, { 560, 312 }, "Write it down"));
    b.pages.add (new Page ());
    b.pages[1].marks.add (new Mark (Kind.TEXT, "ink", 34, { 60, 40 }, "Try it: one motion, in fours"));
    return b;
}

}
