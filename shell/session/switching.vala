// SPDX-License-Identifier: GPL-3.0-or-later
// Alt+Tab and Task View's lists (the C# shell's WindowSwitcher.cs, TaskViewWindow.cs): which windows, in which
// order, where the switcher starts and how it steps. The windows themselves are drawn by the desktop (shell/src/).
namespace Session {

namespace Switching {
    /// Alt+Tab's windows: most recently used first, those on the desktop in use (or every desktop's, when asked).
    public Win[] alt_tab (Windows windows, Desktops desktops, bool all_desktops = false) {
        Win[] r = {};
        foreach (var w in windows.by_use ())
            if (all_desktops || desktops.on_current (w.id)) r += w;
        return r;
    }

    /// Snap Assist: the half left over when a window took this zone ("left", "right" or a corner), or null
    /// (maximised: nothing is left over).
    public string? snap_remaining (string zone) {
        switch (zone) {
            case "left": case "top-left": case "bottom-left": return "right";
            case "right": case "top-right": case "bottom-right": return "left";
            default: return null;
        }
    }

    /// The windows Snap Assist offers: the others on the desktop in use, most recently used first.
    public Win[] snap_offers (Windows windows, Desktops desktops, uint64 snapped) {
        Win[] r = {};
        foreach (var w in windows.by_use ())
            if (w.id != snapped && desktops.on_current (w.id) && w.title.strip () != "") r += w;
        return r;
    }

    /// Where the switcher starts: the window used before this one (Alt+Tab), or the one used longest ago
    /// (Alt+Shift+Tab); with one window, that one.
    public int start (int count, bool backwards) {
        if (count <= 1) return 0;
        return backwards ? count - 1 : 1;
    }

    /// One step on (or back), round the end.
    public int step (int at, int by, int count) {
        if (count <= 0) return 0;
        return ((at + by) % count + count) % count;
    }

    /// Task View's wall: how many columns make the windows' monitors largest when all n must fit in avail_w ×
    /// avail_h without scrolling. Each monitor is a 16:10 picture inside a bezel of pad on its sides, plus strip
    /// below it (its label); gap between monitors; no wider than max_w. card_w is a monitor's width, bezel
    /// included. Up to five columns; with nothing to show, one column of max_w.
    public int wall_columns (int n, int avail_w, int avail_h, int gap, int pad, int strip, int max_w, out int card_w) {
        card_w = max_w;
        if (n <= 0) return 1;
        int best = 1;
        double best_w = -1;
        for (int c = 1; c <= int.min (n, 5); c++) {
            int rows = (n + c - 1) / c;
            double w = (double) (avail_w - gap * (c - 1)) / c;
            double screen_h = (w - 2 * pad) * 10.0 / 16.0;
            double tall = rows * (screen_h + strip + pad) + gap * (rows - 1);
            if (tall > avail_h) {
                // the height decides: as tall as the rows allow, and as wide as that makes it
                screen_h = (double) (avail_h - gap * (rows - 1)) / rows - strip - pad;
                w = screen_h * 16.0 / 10.0 + 2 * pad;
            }
            w = double.min (w, max_w);
            if (w > best_w + 0.5) { best_w = w; best = c; }
        }
        card_w = int.max (120, (int) best_w);
        return best;
    }

    /// Alt+Tab's Stack style: the windows from the front of the stack to the back, the chosen one (at) first and
    /// then the ones after it, round the end, no more than depth of them.
    public int[] stack_order (int at, int count, int depth) {
        int[] r = {};
        if (count <= 0) return r;
        for (int i = 0; i < int.min (count, depth); i++) r += step (at, i, count);
        return r;
    }

    /// Alt+Tab's Stack style: the box each window's picture is fitted into (at its own shape), from the screen's size,
    /// so the front window takes up most of the screen: up to 58% of its width and 55% of its height, and never
    /// smaller than 600 × 400.
    public void stack_picture (int screen_w, int screen_h, out int w, out int h) {
        w = int.max (600, (int) (screen_w * 0.58));
        h = int.max (400, (int) (screen_h * 0.55));
    }

    /// Task View's windows for a desktop: in the taskbar's order (when they were opened), those shown on every
    /// desktop included.
    public Win[] on_desktop (Windows windows, Desktops desktops, int desk) {
        var list = new GenericArray<Win> ();
        foreach (var w in windows.all ()) if (desktops.is_on (w.id, desk)) list.add (w);
        list.sort ((a, b) => a.order - b.order);
        return list.data;
    }

    /// A desktop's own windows (not those on every desktop), for its little picture in Task View.
    public Win[] only_on (Windows windows, Desktops desktops, int desk) {
        Win[] r = {};
        foreach (var w in on_desktop (windows, desktops, desk)) if (desktops.desk_of (w.id) == desk) r += w;
        return r;
    }
}

}
