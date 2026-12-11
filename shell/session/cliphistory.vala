// SPDX-License-Identifier: GPL-3.0-or-later
// The clipboard history (Super+V): the last texts copied anywhere, newest first, as the C# shell's
// ClipboardHistory. Kept in memory only, nothing written to disk; it can be paused, and pinned texts stay when it's
// cleared. redstar-comp reads what's copied (it leaves out password managers' secrets) and hands it over in
// "clip" lines; Comp puts the parts together, and "use" gives a text back to it as the clipboard.

namespace Session {

public class ClipHistory : Object {
    public const int MAX = 30;
    /// Longer texts are left out (redstar-comp sends at most 64 KiB).
    public const int LONGEST = 64 * 1024;

    private string[] items = {};
    private GenericSet<string> pinned = new GenericSet<string> (str_hash, str_equal);

    public bool paused { get; set; }

    /// The list or the pause changed.
    public signal void changed ();
    /// A text to make the clipboard again.
    public signal void put_back (string text);

    construct {
        notify["paused"].connect (() => changed ());
    }

    /// Newest first.
    public string[] texts { get { return items; } }

    public bool is_pinned (string text) { return pinned.contains (text); }

    /// Pinned first, then the rest, each newest first: what the panel shows.
    public string[] rows () {
        string[] list = {};
        foreach (var t in items) if (pinned.contains (t)) list += t;
        foreach (var t in items) if (!pinned.contains (t)) list += t;
        return list;
    }

    /// Something was copied.
    public void copied (string text) {
        if (paused) return;
        add (text);
    }

    private void add (string text) {
        if (text.strip () == "" || text.length > LONGEST || !text.validate ()) return;
        if (items.length > 0 && items[0] == text) return;
        string[] list = { text };
        foreach (var t in items) if (t != text) list += t;
        // too many: the oldest unpinned goes
        while (list.length > MAX) {
            int drop = -1;
            for (int i = list.length - 1; i >= 0 && drop < 0; i--) if (!pinned.contains (list[i])) drop = i;
            if (drop < 0) break;
            list = without (list, drop);
        }
        items = list;
        changed ();
    }

    private static string[] without (string[] list, int at) {
        string[] rest = {};
        for (int i = 0; i < list.length; i++) if (i != at) rest += list[i];
        return rest;
    }

    private int index (string text) {
        for (int i = 0; i < items.length; i++) if (items[i] == text) return i;
        return -1;
    }

    /// What the panel asked: use, pin (toggles), remove, clear, pause, resume.
    public void act (string op, string text) {
        switch (op) {
            case "use":
                if (index (text) < 0) return;
                add (text);              // to the top, even while paused
                put_back (text);
                break;
            case "pin":
                if (index (text) < 0) return;
                if (!pinned.remove (text)) pinned.add (text);
                changed ();
                break;
            case "remove":
                int i = index (text);
                if (i < 0) return;
                items = without (items, i);
                pinned.remove (text);
                changed ();
                break;
            case "clear":
                string[] kept = {};
                foreach (var t in items) if (pinned.contains (t)) kept += t;
                items = kept;
                changed ();
                break;
            case "pause": paused = true; break;
            case "resume": paused = false; break;
        }
    }
}

}
