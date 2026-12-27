// SPDX-License-Identifier: GPL-3.0-or-later
namespace Games {

// ── scores and choices ──

/// The games' scores and choices. The first time, they're taken from the shell's settings.json, where the games
/// kept them before they were programs of their own.
public class Scores : Object {
    private string file;
    private KeyFile kf = new KeyFile ();
    private const string G = "games";
    private const string[] KEYS = { "PongBest", "PongAiWins", "PongLevel", "BlocksBest", "GemsBest", "MahjonggWins" };

    public Scores (string? file = null, string? old_settings = null) {
        this.file = file ?? Path.build_filename (Utility.config_dir (), "games.ini");
        if (!reload ()) import (old_settings ?? Path.build_filename (Utility.config_dir (), "settings.json"));
    }

    private bool reload () {
        try { kf.load_from_file (file, KeyFileFlags.NONE); return true; }
        catch (Error e) { kf = new KeyFile (); return false; }
    }

    private void import (string settings) {
        try {
            var p = new Json.Parser ();
            p.load_from_file (settings);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
            var o = root.get_object ();
            foreach (var k in KEYS) if (o.has_member (k)) kf.set_integer (G, k, (int) o.get_int_member_with_default (k, 0));
            if (o.has_member ("MahjonggTheme")) kf.set_string (G, "MahjonggTheme", o.get_string_member_with_default ("MahjonggTheme", "Smooth"));
            if (o.has_member ("PongLevel")) kf.set_integer (G, "PongLevel", (int) o.get_int_member_with_default ("PongLevel", 1));
            save ();
        } catch (Error e) { }
    }

    private void save () {
        try { write (); }
        catch (Error e) { warning ("couldn't save the scores: %s", e.message); }
    }

    private void write () throws Error {
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        kf.save_to_file (file);
    }

    public int number (string key, int fallback = 0) {
        try { return kf.get_integer (G, key); } catch (Error e) { return fallback; }
    }

    public string text (string key, string fallback) {
        try { return kf.get_string (G, key); } catch (Error e) { return fallback; }
    }

    /// Saves one value, read afresh first: another game may have saved its own since.
    public void put (string key, int value) {
        reload ();
        kf.set_integer (G, key, value);
        save ();
    }

    public void put_text (string key, string value) {
        reload ();
        kf.set_string (G, key, value);
        save ();
    }

    public void increment (string key) {
        reload ();
        kf.set_integer (G, key, number (key) + 1);
        save ();
    }

    /// A new best is kept; true when it is one.
    public bool best (string key, int score) {
        reload ();
        if (score <= number (key)) return false;
        kf.set_integer (G, key, score);
        save ();
        return true;
    }

    public void reset_scores () throws Error {
        reload ();
        foreach (string key in new string[] { "PongBest", "PongAiWins", "BlocksBest", "BreakerBest", "GemsBest", "MahjonggWins" })
            kf.set_integer (G, key, 0);
        write ();
    }
}

/// "12,345": thousands grouped, the same everywhere.
public string grouped (int n) {
    var s = n.abs ().to_string ();
    var b = new StringBuilder ();
    for (int i = 0; i < s.length; i++) {
        if (i > 0 && (s.length - i) % 3 == 0) b.append_c (',');
        b.append_c (s[i]);
    }
    return (n < 0 ? "-" : "") + b.str;
}

}
