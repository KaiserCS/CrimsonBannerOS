// SPDX-License-Identifier: GPL-3.0-or-later
// Alt+Tab and Task View's lists (RedStarOS/Views/WindowSwitcher.cs, TaskViewWindow.cs): which windows, in which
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
