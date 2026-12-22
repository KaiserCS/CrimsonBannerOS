// SPDX-License-Identifier: GPL-3.0-or-later
// What a remote, a keyboard or a gamepad asks for, all as the same few actions; where a press of an arrow lands; and
// the on-screen keyboard's keys. Infrared and HDMI-CEC remotes come as keyboards. No GTK.
namespace Theater {

public enum Action { NONE, UP, DOWN, LEFT, RIGHT, OK, BACK, OPTIONS, HOME, PLAY, PREVIOUS, NEXT, SEARCH }

/// The gamepad's buttons and sticks, by the kernel's names for them (linux/input-event-codes.h), as its joystick
/// interface reports them. The direction pad and OK's neighbours are actions; the left stick is a pointer on web
/// pages and arrows elsewhere; the right stick scrolls.
public class Pad : Object {
    public const uint8 BUTTON = 1;
    public const uint8 AXIS = 2;
    public const uint8 FIRST = 0x80;            // the state a pad reports as it's opened, not a press

    private const int DEAD = 9000;              // of 32767: a resting stick drifts this far

    public double left_x;                       // -1 to 1, 0 inside the dead zone
    public double left_y;
    public double right_y;
    /// The direction held on the pad, for repeating it.
    public Action held = Action.NONE;

    public Action button (int code) {
        switch (code) {
        case 0x130: return Action.OK;           // A, or the cross
        case 0x131: return Action.BACK;         // B, the circle
        case 0x133: return Action.PLAY;         // X on Xbox pads, the triangle on others
        case 0x134: return Action.SEARCH;
        case 0x136: return Action.PREVIOUS;     // the shoulders
        case 0x137: return Action.NEXT;
        case 0x13a: return Action.SEARCH;       // View, Select
        case 0x13b: return Action.OPTIONS;      // Menu, Start
        case 0x13c: return Action.HOME;
        case 0x220: return Action.UP;
        case 0x221: return Action.DOWN;
        case 0x222: return Action.LEFT;
        case 0x223: return Action.RIGHT;
        default: return Action.NONE;
        }
    }

    private static double stick (int16 v) {
        int a = ((int) v).abs ();
        if (a < DEAD) return 0;
        double d = (a - DEAD) / (32767.0 - DEAD);
        return (v < 0 ? -1 : 1) * double.min (1, d * d);     // slow near the middle, for aiming
    }

    /// One report: its type, the code of its button or axis, and its value. The action it starts, if any.
    public Action report (uint8 type, int code, int16 value) {
        if ((type & BUTTON) != 0) {
            var a = button (code);
            bool arrow = a >= Action.UP && a <= Action.RIGHT;
            if (value == 0) { if (arrow && held == a) held = Action.NONE; return Action.NONE; }
            if ((type & FIRST) != 0) return Action.NONE;
            if (arrow) held = a;
            return a;
        }
        if ((type & AXIS) == 0) return Action.NONE;
        switch (code) {
        case 0: left_x = stick (value); break;
        case 1: left_y = stick (value); break;
        case 4: right_y = stick (value); break;
        case 16: case 17:                       // the direction pad, on most
            if (value == 0) { held = Action.NONE; break; }
            if ((type & FIRST) != 0) break;
            held = code == 16 ? (value < 0 ? Action.LEFT : Action.RIGHT) : (value < 0 ? Action.UP : Action.DOWN);
            return held;
        }
        return Action.NONE;
    }

    /// The left stick as an arrow, where there's no pointer for it to move.
    public Action leaning () {
        if (left_x.abs () < 0.2 && left_y.abs () < 0.2) return Action.NONE;
        if (left_x.abs () > left_y.abs ()) return left_x < 0 ? Action.LEFT : Action.RIGHT;
        return left_y < 0 ? Action.UP : Action.DOWN;
    }
}

/// Of the things in a row, each from starts[i] and widths[i] wide, the one whose middle is nearest x.
public int nearest (double[] starts, double[] widths, double x) {
    int best = -1;
    double least = double.MAX;
    for (int i = 0; i < starts.length; i++) {
        double d = (starts[i] + widths[i] / 2 - x).abs ();
        if (d < least - 0.01) { least = d; best = i; }
    }
    return best;
}

/// Where a row scrolls to so what's chosen shows with room on either side: as little as it can.
public double scrolled (double now, double page, double all, double start, double width, double room) {
    double to = now;
    if (start - room < to) to = start - room;
    if (start + width + room > to + page) to = start + width + room - page;
    return double.max (0, double.min (to, all - page));
}

/// The rows of the on-screen keyboard. A name longer than a letter is a key that does something.
public string[] keyboard_rows (bool symbols, bool shift, bool address) {
    if (symbols) return { "1 2 3 4 5 6 7 8 9 0", "@ # $ % & * ( ) - _", "! ? : ; ' \" / \\ + =", "abc [ ] { } < > | ~ delete", keyboard_foot (address) };
    var rows = new string[] { "1 2 3 4 5 6 7 8 9 0", "q w e r t y u i o p", "a s d f g h j k l -", "shift z x c v b n m . delete" };
    if (shift) { rows[1] = rows[1].up (); rows[2] = rows[2].up (); rows[3] = "shift Z X C V B N M . delete"; }
    rows += keyboard_foot (address);
    return rows;
}
private string keyboard_foot (bool address) { return address ? "symbols / space .com .org done" : "symbols , space ' done"; }

}
