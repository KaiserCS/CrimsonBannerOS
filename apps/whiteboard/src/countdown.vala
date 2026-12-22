// SPDX-License-Identifier: GPL-3.0-or-later
// The timer's sums, apart from the clock: each call says what the time is, in microseconds.
namespace Whiteboard {

public class Countdown : Object {
    public int minutes { get; private set; default = 5; }
    public bool running { get; private set; default = false; }
    private int64 left = 5 * 60 * 1000000LL;
    private int64 ends = 0;

    /// Sets it and stops it.
    public void set_to (int m) {
        minutes = m.clamp (1, 180);
        reset ();
    }

    public void reset () {
        running = false;
        left = minutes * 60 * 1000000LL;
    }

    public void start (int64 now) {
        if (running) return;
        if (left <= 0) left = minutes * 60 * 1000000LL;
        ends = now + left;
        running = true;
    }

    public void pause (int64 now) {
        if (!running) return;
        left = int64.max (0, ends - now);
        running = false;
    }

    /// Whole seconds left, rounded up: 0 only once the time is up.
    public int seconds (int64 now) {
        int64 l = running ? int64.max (0, ends - now) : left;
        return (int) ((l + 999999) / 1000000);
    }

    /// Stops it at the end; true the one time it does.
    public bool finish (int64 now) {
        if (!running || now < ends) return false;
        running = false;
        left = 0;
        return true;
    }

    public static string face (int seconds) { return "%d:%02d".printf (seconds / 60, seconds % 60); }
}

}
