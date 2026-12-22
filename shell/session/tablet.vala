// SPDX-License-Identifier: GPL-3.0-or-later
// Tablet mode (Settings → Tablet mode): whether it's on, and what it does. Automatic follows the computer's own switch,
// which redstar-comp passes on ("tablet-hardware"): on while a keyboard is folded back or taken off. The sidebar's
// button turns it on or off until the computer is next folded or unfolded, without losing Automatic. Kept free of GTK,
// so the decision is tested on its own; the desktop (src/main.vala) does what follows from it.
namespace Session {

public class TabletMode : Object {
    /// What a finger swept in from an edge of the screen does: main.vala's names for them, "none" for nothing.
    public const string EDGE_ACTIONS = "none|start|task-view|sidebar|desktop|keyboard";
    private const string[] EDGES = { "left", "right", "top", "bottom" };

    private Settings settings;
    private int by_hand = -1;            // with Automatic: turned on (1) or off (0) in the sidebar; -1: it wasn't
    private string told = "";

    /// What the computer has: a touchscreen, a switch that has said whether it's folded (it says so only when it
    /// changes, so none may be known of yet), and whether it is now.
    public bool touchscreen { get; private set; default = false; }
    public bool reports { get; private set; default = false; }
    public bool folded { get; private set; default = false; }

    public bool on { get; private set; default = false; }

    /// It went on or off, or something it does or knows changed.
    public signal void changed ();

    public TabletMode (Settings settings) {
        this.settings = settings;
        on = decide ();
        told = signature ();
    }

    private string mode () { return settings.get_string ("TabletMode", "auto"); }

    private bool decide () {
        switch (mode ()) {
            case "on": return true;
            case "off": return false;
            default: return by_hand >= 0 ? by_hand == 1 : folded;
        }
    }

    /// redstar-comp's word on the computer.
    public void hardware (bool touchscreen, bool reports, bool folded) {
        if (folded != this.folded) by_hand = -1;         // folded or unfolded: Automatic decides again
        this.touchscreen = touchscreen;
        this.reports = reports;
        this.folded = folded;
        evaluate ();
    }

    /// The settings may have changed.
    public void evaluate () {
        if (mode () != "auto") by_hand = -1;
        on = decide ();
        var now = signature ();
        if (now == told) return;
        told = now;
        changed ();
    }

    /// The sidebar's button. True when the setting itself changed, for the caller to save.
    public bool toggle () {
        bool want = !on, saved = mode () != "auto";
        if (saved) settings.set_string ("TabletMode", want ? "on" : "off");
        else by_hand = want ? 1 : 0;
        evaluate ();
        return saved;
    }

    public bool fills { get { return on && settings.get_bool ("TabletFill", true); } }
    public bool large_controls { get { return on && settings.get_bool ("TabletControls", true); } }
    /// The on-screen keyboard comes by itself: always (Settings → Accessibility), or in tablet mode.
    public bool keyboard { get {
        return settings.get_bool ("OnScreenKeyboardAuto", false) || (on && settings.get_bool ("TabletKeyboard", true));
    } }

    /// What an edge does ("left", "right", "top", "bottom"); "none" outside tablet mode.
    public string action_for (string edge) {
        if (!on) return "none";
        switch (edge) {
            case "left": return settings.get_string ("TabletEdgeLeft", "task-view");
            case "right": return settings.get_string ("TabletEdgeRight", "sidebar");
            case "top": return settings.get_string ("TabletEdgeTop", "desktop");
            case "bottom": return settings.get_string ("TabletEdgeBottom", "start");
            default: return "none";
        }
    }

    /// redstar-comp's line: on or off, whether windows fill the screen, and the edges that do something.
    public string comp_line () {
        if (!on) return "tablet\toff";
        var edges = new StringBuilder ();
        foreach (var e in EDGES) if (action_for (e) != "none") edges.append_c (e[0]);
        return "tablet\ton\t%s\t%s".printf (fills ? "1" : "0", edges.str);
    }

    private string signature () {
        return string.joinv (" ", { comp_line (), large_controls ? "1" : "0", keyboard ? "1" : "0", touchscreen ? "1" : "0",
                                    reports ? "1" : "0", folded ? "1" : "0" });
    }
}

}
