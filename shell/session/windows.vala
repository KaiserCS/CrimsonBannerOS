// SPDX-License-Identifier: GPL-3.0-or-later
// The open windows, as redstar-comp reports them (RedStarOS/Services/CompIpc.cs, WindowManager.cs): every window the
// taskbar lists, native Wayland and X11 alike ("hello\tall"), which one is active, and the order they were last used
// in (Alt+Tab's). The taskbar keeps the order they were opened in.
namespace Session {

public class Win : Object {
    /// redstar-comp's id: an X11 window id, or 2^32 and up for a native Wayland window.
    public uint64 id { get; construct; }
    /// The Wayland app id or the X11 class (what finds the window's program).
    public string app_id { get; set; default = ""; }
    public string title { get; set; default = ""; }
    public int pid { get; set; }
    public bool minimized { get; set; }
    public bool maximized { get; set; }
    public bool fullscreen { get; set; }
    /// The screen it's on (its output's name, a Gdk.Monitor's connector); "" until redstar-comp says.
    public string screen { get; set; default = ""; }
    /// When it was first seen (the taskbar's order).
    public int order { get; set; }

    public Win (uint64 id) { Object (id: id); }

    public const uint64 NATIVE_BASE = (uint64) 1 << 32;
    public bool native { get { return id >= NATIVE_BASE; } }
}

public class Windows : Object {
    private GenericArray<Win> list = new GenericArray<Win> ();
    private int next_order = 0;
    // screens told before the window itself
    private HashTable<string, string> early_screens = new HashTable<string, string> (str_hash, str_equal);

    /// The active window's id, or 0.
    public uint64 active { get; private set; }
    /// The windows, most recently used first.
    public uint64[] stack = {};

    /// The windows, their titles or states, the active one or the order changed.
    public signal void changed ();

    /// Every window, in the order it was opened.
    public Win[] all () { return list.data; }

    public Win? get_by_id (uint64 id) {
        foreach (var w in list.data) if (w.id == id) return w;
        return null;
    }

    /// The windows most recently used first (Alt+Tab), any the stack doesn't name yet at the end.
    public Win[] by_use () {
        Win[] r = {};
        foreach (var id in stack) { var w = get_by_id (id); if (w != null) r += w; }
        foreach (var w in list.data) {
            bool listed = false;
            foreach (var id in stack) if (id == w.id) listed = true;
            if (!listed) r += w;
        }
        return r;
    }

    /// One of redstar-comp's lines about windows; false when it's about something else.
    public bool handle (string line) {
        var f = line.split ("\t");
        switch (f[0]) {
            case "window":
                // window ID FLAGS PID APP TITLE (the title may hold anything but a tab or a line break)
                if (f.length < 6) return true;
                var id = uint64.parse (f[1]);
                if (id == 0) return true;
                var w = get_by_id (id);
                if (w == null) {
                    w = new Win (id);
                    w.order = next_order++;
                    string? early = early_screens.lookup (f[1]);
                    if (early != null) { w.screen = early; early_screens.remove (f[1]); }
                    list.add (w);
                }
                w.minimized = f[2].contains ("m");
                w.maximized = f[2].contains ("M");
                w.fullscreen = f[2].contains ("f");
                w.pid = int.parse (f[3]);
                w.app_id = f[4];
                w.title = string.joinv ("\t", f[5:f.length]);
                changed ();
                return true;
            case "screen":
                // screen ID NAME: the screen a window is on
                if (f.length < 3) return true;
                var on = get_by_id (uint64.parse (f[1]));
                if (on == null) { early_screens.insert (f[1], f[2]); return true; }
                if (on.screen != f[2]) { on.screen = f[2]; changed (); }
                return true;
            case "gone":
                if (f.length < 2) return true;
                early_screens.remove (f[1]);
                var gone = get_by_id (uint64.parse (f[1]));
                if (gone != null) { list.remove (gone); changed (); }
                return true;
            case "active":
                if (f.length < 2) return true;
                active = uint64.parse (f[1]);
                changed ();
                return true;
            case "stack":
                uint64[] s = {};
                for (int i = 1; i < f.length; i++) { var v = uint64.parse (f[i]); if (v != 0) s += v; }
                stack = s;
                changed ();
                return true;
        }
        return false;
    }

    /// The connection ended: no windows are known.
    public void clear () {
        list = new GenericArray<Win> ();
        early_screens.remove_all ();
        active = 0;
        stack = {};
        changed ();
    }
}

}
