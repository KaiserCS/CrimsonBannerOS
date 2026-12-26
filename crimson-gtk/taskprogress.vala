// SPDX-License-Identifier: GPL-3.0-or-later
// How far a program's long work has got, for its button on the taskbar (DESIGN.md, "Taskbar buttons"). It's sent on the
// session bus as com.canonical.Unity.LauncherEntry, which other desktops' taskbars read too; the state and the words are
// Crimson Banner's own additions, which they pass over. The words say what kind of work it is, never a file's name:
// anything in the session can read the bus.
namespace Crimson {

public class TaskProgress : Object {
    public const string PATH = "/com/canonical/unity/launcherentry/crimson";
    public const string INTERFACE = "com.canonical.Unity.LauncherEntry";
    /// The least time between two messages about the same work, in microseconds.
    private const int64 PAUSE = 250000;

    /// The program's .desktop file, without ".desktop".
    public string desktop_id { get; construct; }
    private bool shown = false;
    private string last_state = "";
    private string last_words = "";
    private int64 last_sent = 0;

    public TaskProgress (string desktop_id) { Object (desktop_id: desktop_id); }

    /// Under way: `fraction` of 1, or below 0 when nobody knows how long it will take.
    public void under_way (double fraction, string words) { send ("under-way", fraction, words); }
    /// Stopped until the person goes on with it.
    public void paused (double fraction, string words) { send ("paused", fraction, words); }
    /// Failed. The taskbar shows it until the person looks at the program.
    public void failed (double fraction, string words) { send ("failed", fraction, words); }

    /// The work ended.
    public void clear () {
        if (!shown) return;
        shown = false;
        last_state = last_words = "";
        var b = new VariantBuilder (new VariantType ("a{sv}"));
        b.add ("{sv}", "progress-visible", new Variant.boolean (false));
        emit (b.end ());
    }

    private void send (string state, double fraction, string words) {
        var now = get_monotonic_time ();
        if (shown && state == last_state && (words == last_words || now - last_sent < PAUSE)) return;
        shown = true;
        last_state = state;
        last_words = words;
        last_sent = now;
        emit (message (state, fraction, words));
    }

    /// What a message carries. Other taskbars show 0 for work of unknown length.
    public static Variant message (string state, double fraction, string words) {
        var b = new VariantBuilder (new VariantType ("a{sv}"));
        b.add ("{sv}", "progress", new Variant.double (fraction.clamp (0, 1)));
        b.add ("{sv}", "progress-visible", new Variant.boolean (true));
        b.add ("{sv}", "crimson-state", new Variant.string (fraction < 0 && state == "under-way" ? "unknown" : state));
        b.add ("{sv}", "crimson-words", new Variant.string (words));
        return b.end ();
    }

    private void emit (Variant properties) {
        var app = GLib.Application.get_default ();
        var bus = app != null ? app.get_dbus_connection () : null;
        if (bus == null) return;
        try {
            bus.emit_signal (null, PATH, INTERFACE, "Update",
                             new Variant ("(s@a{sv})", "application://" + desktop_id + ".desktop", properties));
        } catch (Error e) { debug ("the taskbar wasn't told: %s", e.message); }
    }
}

}
