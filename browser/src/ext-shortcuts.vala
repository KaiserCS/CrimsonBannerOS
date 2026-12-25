// SPDX-License-Identifier: GPL-3.0-or-later
// Keys for what an extension can do: how manifests write them ("Ctrl+Shift+Y"), and which it may have. No GTK here, so it's
// tested by itself (test/ext-test.vala).
namespace Online.Ext {

/// One thing an extension does by a key.
public class Command : Object {
    public string name;
    public string description = "";
    /// What its maker suggests; "" for none.
    public string key = "";
    /// Opens it, as its button does.
    public bool opens { get { return name.has_prefix ("_execute_"); } }
}

namespace Shortcuts {
    private const string[,] NAMED = { { "Comma", "comma" }, { "Period", "period" }, { "Home", "Home" }, { "End", "End" }, { "PageUp", "Page_Up" }, { "PageDown", "Page_Down" },
        { "Space", "space" }, { "Insert", "Insert" }, { "Delete", "Delete" }, { "Up", "Up" }, { "Down", "Down" }, { "Left", "Left" }, { "Right", "Right" } };
    /// Pages and everything one types in use these.
    private const string[] TYPING = { "Ctrl+A", "Ctrl+C", "Ctrl+V", "Ctrl+X", "Ctrl+Y", "Ctrl+Z", "Ctrl+Shift+V", "Ctrl+Shift+Z", "Ctrl+Insert", "Ctrl+Home", "Ctrl+End", "Ctrl+Left", "Ctrl+Right",
        "Ctrl+Up", "Ctrl+Down", "Ctrl+Delete", "Ctrl+Shift+Left", "Ctrl+Shift+Right", "Ctrl+Shift+Home", "Ctrl+Shift+End", "Ctrl+Space" };

    /// The key as it's always written here, or null when it can't be one: it needs Ctrl or Alt, or to be one of F1 to F12.
    public string? read (string text) {
        bool ctrl = false, alt = false, shift = false;
        string? key = null;
        foreach (var part in text.split ("+")) {
            var p = part.strip ();
            if (key != null) return null;               // something after the key itself
            switch (p.down ()) {
            case "ctrl": case "command": if (ctrl) return null; ctrl = true; break;
            case "alt": if (alt) return null; alt = true; break;
            case "shift": if (shift) return null; shift = true; break;
            default:
                key = key_name (p);
                if (key == null) return null;
                break;
            }
        }
        if (key == null || !ctrl && !alt && !is_f (key)) return null;
        var said = (ctrl ? "Ctrl+" : "") + (alt ? "Alt+" : "") + (shift ? "Shift+" : "") + key;
        return said in TYPING ? null : said;
    }

    private bool is_f (string key) { return key[0] == 'F' && key.length > 1; }

    private string? key_name (string p) {
        if (p.length == 1 && p[0].isalnum ()) return p.up ();
        if (p.length > 1 && (p[0] == 'F' || p[0] == 'f')) { int n = int.parse (p.substring (1)); if (n >= 1 && n <= 12 && p.substring (1) == n.to_string ()) return "F%d".printf (n); }
        for (int i = 0; i < NAMED.length[0]; i++) if (NAMED[i, 0].down () == p.down ()) return NAMED[i, 0];
        return null;
    }

    /// As GTK writes it ("<Control><Shift>y"), of one that `read` gave.
    public string accelerator (string key) {
        var said = new StringBuilder ();
        foreach (var p in key.split ("+")) {
            if (p == "Ctrl") { said.append ("<Control>"); continue; }
            if (p == "Alt" || p == "Shift") { said.append_printf ("<%s>", p); continue; }
            var name = p.length == 1 ? p.down () : p;
            for (int i = 0; i < NAMED.length[0]; i++) if (NAMED[i, 0] == p) name = NAMED[i, 1];
            said.append (name);
        }
        return said.str;
    }

    /// The other way round, for a key that was just pressed: `name` as GDK has it. Null as for `read`.
    public string? pressed (string name, bool ctrl, bool alt, bool shift) {
        var key = name;
        for (int i = 0; i < NAMED.length[0]; i++) if (NAMED[i, 1] == name) key = NAMED[i, 0];
        return read ((ctrl ? "Ctrl+" : "") + (alt ? "Alt+" : "") + (shift ? "Shift+" : "") + key);
    }

    /// The manifest's "commands".
    internal GenericArray<Command> from_manifest (Json.Object? o) {
        var list = new GenericArray<Command> ();
        if (o == null) return list;
        foreach (unowned string name in o.get_members ()) {
            var it = Manifest.as_object (o.get_member (name));
            if (it == null || name == "_execute_sidebar_action") continue;         // there's no sidebar
            var c = new Command ();
            c.name = name;
            c.description = Manifest.member_text (it, "description") ?? "";
            var keys = it.has_member ("suggested_key") ? Manifest.as_object (it.get_member ("suggested_key")) : null;
            if (keys != null) c.key = read (Manifest.member_text (keys, "linux") ?? Manifest.member_text (keys, "default") ?? "") ?? "";
            list.add (c);
        }
        return list;
    }
}

}
