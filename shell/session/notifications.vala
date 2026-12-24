// SPDX-License-Identifier: GPL-3.0-or-later
// Other programs' notifications (notify-send, Thunderbird, browsers, our apps…), as the C# shell's NotificationServer
// and Notifier kept them: what arrives on org.freedesktop.Notifications (src/notify.vala serves it) is kept here,
// newest first, until the person opens it, dismisses it or clears them all in the sidebar. Without GTK, for the tests.
namespace Session {

public class Note : Object {
    public uint id;
    public int64 when;                    // Unix seconds
    public string app = "";               // the program's name, as it gave it
    public string entry = "";             // its .desktop file's name (the desktop-entry hint), if it said
    public string title = "";
    public string text = "";
    public string[] actions = {};         // key, label, key, label… as Notify sends them
    public uint8 urgency = 1;
    public bool transient;

    /// The key of its "default" action (clicking the notification itself), or null.
    public bool has_default () {
        for (int i = 0; i + 1 < actions.length; i += 2) if (actions[i] == "default") return true;
        return false;
    }

    /// Its buttons: label and key, "default" left out (the notification itself is that), at most three.
    public string[] buttons () {
        string[] b = {};
        for (int i = 0; i + 1 < actions.length && b.length < 6; i += 2)
            if (actions[i] != "default" && actions[i + 1] != "") { b += actions[i + 1]; b += actions[i]; }
        return b;
    }
}

public class Notes : Object {
    public const int MOST = 100;
    private GenericArray<Note> list = new GenericArray<Note> ();
    private uint next_id = 0;
    /// How many came since the person last looked (the clock's dot).
    public int unread { get; private set; }

    /// The list changed (the sidebar reads it again).
    public signal void changed ();

    public Note[] all () { return list.data; }
    public int count { get { return (int) list.length; } }

    /// A new id for Notify (or the one it replaces).
    public uint take_id (uint replaces) { return replaces != 0 ? replaces : ++next_id; }

    /// Keeps one: a replacement takes the old one's place, at the top.
    public void add (Note n) {
        remove_quietly (n.id);
        if (!n.transient) {
            list.insert (0, n);
            while (list.length > MOST) list.remove_index (list.length - 1);
        }
        unread++;
        changed ();
    }

    public Note? find (uint id) {
        foreach (var n in list.data) if (n.id == id) return n;
        return null;
    }

    /// The one the sidebar shows with this time and title (its rows carry no id).
    public Note? find_shown (int64 when, string row_title) {
        foreach (var n in list.data) if (n.when == when && row_title_of (n) == row_title) return n;
        return null;
    }

    private bool remove_quietly (uint id) {
        for (int i = 0; i < list.length; i++) if (list[i].id == id) { list.remove_index (i); return true; }
        return false;
    }

    public bool remove (uint id) {
        if (!remove_quietly (id)) return false;
        changed ();
        return true;
    }

    public void clear () {
        if (list.length == 0) return;
        list = new GenericArray<Note> ();
        changed ();
    }

    public void mark_read () { unread = 0; }

    /// The title the sidebar shows: "Program · Summary" (it groups by the part before the dot), the summary alone
    /// when the program has no name or the summary is its name.
    public static string row_title_of (Note n) {
        var name = n.app != "" ? n.app : n.entry;
        if (n.title == "") return name != "" ? name : "Notification";
        if (name == "" || name == n.title) return n.title;
        return name + " · " + n.title;
    }

    /// A body without markup: tags dropped (a line break kept), entities decoded.
    public static string plain (string body) {
        string s;
        try {
            s = new Regex ("<br\\s*/?>", RegexCompileFlags.CASELESS).replace (body, -1, 0, "\n");
            s = new Regex ("<[^>]+>").replace (s, -1, 0, "");
        } catch (RegexError e) { s = body; }
        s = s.replace ("&lt;", "<").replace ("&gt;", ">").replace ("&quot;", "\"").replace ("&apos;", "'")
             .replace ("&#39;", "'").replace ("&nbsp;", " ").replace ("&amp;", "&");
        return s.strip ();
    }

    /// The most lines of a body the pop-up starts; the sidebar has the rest.
    private const int BRIEF = 6;

    /// A body for the pop-up: its first lines, so that a long list doesn't push the pop-up off the screen.
    public static string brief (string text) {
        var lines = text.split ("\n");
        if (lines.length <= BRIEF) return text;
        return string.joinv ("\n", lines[0:BRIEF]).chomp () + "\n…";
    }
}

}
