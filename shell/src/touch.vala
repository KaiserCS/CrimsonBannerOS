// SPDX-License-Identifier: GPL-3.0-or-later
// A finger has no right button: held still on something, it opens what the right button would.
namespace Shell {

public delegate void Held (double x, double y);

/// Calls `act` when a finger rests on `w` (a mouse's button held down doesn't); the press isn't a click as well.
public void on_hold (Gtk.Widget w, owned Held act) {
    var hold = new Gtk.GestureLongPress ();
    hold.touch_only = true;
    bool held = false;
    hold.pressed.connect ((x, y) => {
        if (w.get_root () == null) return;               // taken away under the finger
        held = true;
        hold.set_state (Gtk.EventSequenceState.CLAIMED);
        act (x, y);
    });
    w.add_controller (hold);
    // A child that keeps the finger's lifting to itself would leave the hold counting, and a tap would open the menu:
    // it's heard here first, on its way down.
    var lifted = new Gtk.EventControllerLegacy ();
    lifted.propagation_phase = Gtk.PropagationPhase.CAPTURE;
    lifted.event.connect ((e) => {
        var kind = e.get_event_type ();
        if (kind == Gdk.EventType.TOUCH_BEGIN) held = false;
        else if ((kind == Gdk.EventType.TOUCH_END || kind == Gdk.EventType.TOUCH_CANCEL) && !held) hold.reset ();
        return false;
    });
    w.add_controller (lifted);
}

}
