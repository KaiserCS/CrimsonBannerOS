// SPDX-License-Identifier: GPL-3.0-or-later
// Virtual desktops, as on Windows (RedStarOS/Services/VirtualDesktops.cs): the compositor keeps them, this is the
// desktop's view of them and the one place that asks for changes. Their names, and how many there are from one
// session to the next, are the settings' (DesktopNames, DesktopCount).
namespace Session {

public class Desktops : Object {
    public const int MAX = 20;

    public int count { get; private set; default = 1; }
    public int current { get; private set; default = 0; }

    /// The desktop each window is on, by its id (as text); -1: every desktop.
    private HashTable<string, int> desks = new HashTable<string, int> (str_hash, str_equal);
    private Settings? settings;
    private bool restored = false;

    /// The count, the shown desktop, a window's desktop or a name changed.
    public signal void changed ();
    /// Another desktop is shown.
    public signal void switched (int desktop);
    /// A line for the compositor ("desktops\tN", "desktop\tN", "to-desktop\tN\tID").
    public signal void request (string line);

    public Desktops (Settings? settings = null) {
        this.settings = settings;
        if (settings == null) restored = true;
    }

    // ── what the compositor says ──

    /// One of redstar-comp's lines about desktops; false when it's about something else.
    public bool handle (string line) {
        var f = line.split ("\t");
        if (f[0] == "desktops" && f.length >= 3) { from_compositor (int.parse (f[1]), int.parse (f[2])); return true; }
        if (f[0] == "on-desktop" && f.length >= 3) { put (f[1], int.parse (f[2])); return true; }
        return false;
    }

    /// The count and the shown desktop (-1: unchanged).
    public void from_compositor (int n, int shown) {
        bool was_changed = false;
        int was = current;
        if (n > 0 && n != count) {
            count = n.clamp (1, MAX);
            if (current >= count) current = count - 1;
            was_changed = true;
        }
        if (shown >= 0 && shown != current) { current = shown.clamp (0, count - 1); was_changed = true; }
        if (n > 0) restore ();
        if (!was_changed) return;
        if (n > 0 && restored && settings != null && settings.desktop_count != count) {
            settings.set_int ("DesktopCount", count);
            try { settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        }
        changed ();
        if (current != was) switched (current);
    }

    private void put (string id, int desk) {
        if (desks.contains (id) && desks.lookup (id) == desk) return;
        desks.insert (id, desk);
        changed ();
    }

    /// The first time the compositor is heard from: as many desktops as last time.
    private void restore () {
        if (restored) return;
        restored = true;
        int want = settings.desktop_count.clamp (1, MAX);
        if (want > 1 && want != count) ask_count (want);
    }

    // ── names ──

    public string name (int i) {
        return settings != null ? settings.desktop_name (i) : "Desktop %d".printf (i + 1);
    }

    public void rename (int i, string to) {
        if (settings == null || i < 0 || i >= MAX) return;
        var names = settings.get_strv ("DesktopNames");
        while (names.length <= i) names += "";
        var t = to.strip ();
        names[i] = t == "Desktop %d".printf (i + 1) ? "" : t;
        settings.set_strv ("DesktopNames", names);
        try { settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        changed ();
    }

    // ── windows ──

    /// The desktop a window is on (-1: all); one the compositor hasn't placed yet is on the shown one.
    public int desk_of (uint64 id) {
        var k = id.to_string ();
        return desks.contains (k) ? desks.lookup (k) : current;
    }

    public bool is_on (uint64 id, int desk) { int d = desk_of (id); return d < 0 || d == desk; }
    public bool on_current (uint64 id) { return is_on (id, current); }

    // ── changes ──

    public void switch_to (int d) {
        if (d < 0 || d >= count || d == current) return;
        request ("desktop\t%d".printf (d));
        from_compositor (-1, d);           // shown at once; the compositor confirms
    }

    public void next () { switch_to (current + 1); }
    public void previous () { switch_to (current - 1); }

    public void move (uint64 id, int d) {
        if (id == 0) return;
        request ("to-desktop\t%d\t%s".printf (d, id.to_string ()));
        put (id.to_string (), d);
    }

    /// Adds a desktop at the end; its number, or -1 when there are as many as there can be.
    public int add () {
        if (count >= MAX) return -1;
        ask_count (count + 1);
        return count - 1;
    }

    private void ask_count (int n) {
        n = n.clamp (1, MAX);
        request ("desktops\t%d".printf (n));
        from_compositor (n, int.min (current, n - 1));
    }

    /// Where each window goes when desktop d closes: its windows join the desktop on its left (the first desktop's
    /// go to the next one, which becomes the first), and every desktop after it moves down one. Only windows that move.
    public static HashTable<string, int> close_plan (HashTable<string, int> desks, int d) {
        var plan = new HashTable<string, int> (str_hash, str_equal);
        desks.foreach ((id, desk) => {
            if (desk < 0 || desk < d) return;
            int to = desk == d ? int.max (0, d - 1) : desk - 1;
            if (to != desk) plan.insert (id, to);
        });
        return plan;
    }

    /// The desktop shown after desktop d closes, when <shown> was.
    public static int current_after_close (int shown, int d) { return shown < d ? shown : int.max (0, shown - 1); }

    /// Closes desktop d, as Windows does: its windows aren't closed, they move to the desktop on its left.
    public void close (int d) {
        if (count <= 1 || d < 0 || d >= count) return;
        close_plan (desks, d).foreach ((id, to) => move (uint64.parse (id), to));
        int after = current_after_close (current, d);
        if (settings != null) {
            var names = settings.get_strv ("DesktopNames");
            if (d < names.length) {
                string[] kept = {};
                for (int i = 0; i < names.length; i++) if (i != d) kept += names[i];
                settings.set_strv ("DesktopNames", kept);
                try { settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
            }
        }
        if (after != current) { request ("desktop\t%d".printf (after)); from_compositor (-1, after); }
        ask_count (count - 1);
    }

    /// For the tests: the window→desktop table.
    public HashTable<string, int> table () { return desks; }
}

}
