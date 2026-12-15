// SPDX-License-Identifier: GPL-3.0-or-later
// What the person chose, checked as they type, and what is handed to crimson-install-system (the root half) on its
// standard input: KEY=VALUE lines, so the password is never on a command line. No GTK here: test/unit.vala checks it.
namespace Installer {

public enum FileSystem { BTRFS, EXT4, XFS;
    public string id () { return this == BTRFS ? "btrfs" : this == EXT4 ? "ext4" : "xfs"; }
    public string label () { return this == BTRFS ? "Btrfs" : this == EXT4 ? "ext4" : "XFS"; }
    public static string label_of (string id) { return id == "btrfs" ? "Btrfs" : id == "xfs" ? "XFS" : id; }
}

public class Plan : Object {
    public const string[] SWAP = {"auto", "none", "small", "file"};
    public bool encrypt;
    public string passphrase = "";
    public string confirm = "";

    public bool encryption_ready () {
        return !encrypt || (passphrase != "" && passphrase == confirm && swap != "small");
    }

    public string swap = "auto";
    public string layout = "erase";
    public string esp_id = "";
    public string root_id = "";
    public string mounts = "";
    public string mount_review = "";

    public string? add_mount (Choice part, string path, string action) {
        if (layout != "manual" || part.id == root_id || part.id == esp_id ||
            !Uuid.string_is_valid (part.id) || mounts.contains (part.id + ":"))
            return "Each partition can have only one role.";
        if (!Regex.match_simple ("^/(home|srv|data|mnt/[A-Za-z0-9_-][A-Za-z0-9_.-]{0,62})\\z", path))
            return "Choose /home, /srv, /data or a folder such as /mnt/projects.";
        if (mounts.contains (":" + path + ":")) return "Each mount point must be unique.";
        if (!(action in new string[] {"keep", "ext4", "xfs", "btrfs"})) return "Choose a file system.";
        if (action == "keep" && path == "/home") return "Choose a format for a new /home or leave it unused.";
        mounts += (mounts == "" ? "" : ",") + part.id + ":" + path + ":" + action;
        mount_review += "\n" + part.label + " → " + path + (action == "keep" ? " (keep files)" : " (erase and format as " + action + ")");
        return null;
    }
    public string disk = "";
    public uint64 sequence = 0;
    public string disk_label = "";
    public FileSystem fs = FileSystem.BTRFS;
    public string full_name = "";
    public string user = "";
    public string password = "";
    public string password_again = "";
    public bool separate_root;
    public string root_password = "";
    public string root_again = "";
    public string hostname = "";
    public bool autologin = false;
    public string keyboard = "us";
    public string keyboard_label = "English (US)";
    public string timezone = "UTC";
    public string locale = "en_US.UTF-8";

    static Regex? user_re;
    static Regex? host_re;
    const string[] TAKEN = { "root", "liveuser", "greeter", "bin", "daemon", "mail", "ftp", "http", "nobody", "dbus",
                             "systemd-network", "polkitd", "avahi", "colord", "cups", "rtkit", "git", "sddm" };

    static construct {
        try {
            user_re = new Regex ("^[a-z_][a-z0-9_-]{0,31}$");
            host_re = new Regex ("^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$");
        } catch (RegexError e) { error ("%s", e.message); }
    }

    /// A login name from a full name: "Alex Rivera" → "alex"; "Zoë" → "zoe"; nothing usable → "".
    public static string suggest_user (string full_name) {
        var words = full_name.strip ().split (" ");
        string first = words.length > 0 ? words[0] : "";
        var plain = first.normalize (-1, NormalizeMode.NFKD) ?? first;
        var sb = new StringBuilder ();
        for (unowned string p = plain; p.get_char () != 0; p = p.next_char ()) {
            var c = p.get_char ().tolower ();
            if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-') sb.append_unichar (c);
        }
        var s = sb.str;
        while (s.length > 0 && !(s[0] >= 'a' && s[0] <= 'z') && s[0] != '_') s = s.substring (1);
        if (s.length > 32) s = s.substring (0, 32);
        return s;
    }

    /// The computer's name from the login name and the kind of computer: "alex-laptop", "alex-desktop".
    public static string suggest_hostname (string user, bool laptop) {
        var u = user.replace ("_", "-");
        while (u.has_prefix ("-")) u = u.substring (1);
        if (u == "") return "";
        return (u.length > 50 ? u.substring (0, 50) : u) + (laptop ? "-laptop" : "-desktop");
    }

    /// Why the login name won't do, or null.
    public string? user_problem () {
        if (user == "") return "Choose a user name.";
        if (!user_re.match (user)) return "Use lower case letters, digits, - and _, starting with a letter.";
        if (user in TAKEN) return "That name is taken by the system: choose another.";
        return null;
    }

    public string? password_problem () {
        if (password == "") return "Choose a password.";
        if (separate_root && (root_password == "" || root_password != root_again))
            return "Enter the same root password twice.";
        if (password != password_again) return "The two passwords don't match.";
        return null;
    }

    public string? hostname_problem () {
        if (hostname.down () == "localhost") return "Choose a name other than localhost.";
        if (hostname == "") return "Name this computer.";
        if (!host_re.match (hostname)) return "Use letters, digits and -, not starting or ending with -.";
        return null;
    }

    public bool account_ready () {
        return full_name.strip () != "" && user_problem () == null && password_problem () == null && hostname_problem () == null;
    }

    /// How strong the password looks: 0 (none) to 4, from its length and the kinds of character in it.
    public static int strength (string pw) {
        if (pw == "") return 0;
        int kinds = 0;
        bool lower = false, upper = false, digit = false, other = false;
        for (unowned string p = pw; p.get_char () != 0; p = p.next_char ()) {
            var c = p.get_char ();
            if (c.islower ()) lower = true;
            else if (c.isupper ()) upper = true;
            else if (c.isdigit ()) digit = true;
            else other = true;
        }
        kinds = (lower ? 1 : 0) + (upper ? 1 : 0) + (digit ? 1 : 0) + (other ? 1 : 0);
        int n = pw.char_count ();
        if (n < 6) return 1;
        if (n >= 16 || (n >= 12 && kinds >= 2) || (n >= 10 && kinds >= 3)) return 4;
        if (n >= 10 || (n >= 8 && kinds >= 2)) return 3;
        return 2;
    }

    public static string strength_text (int s) {
        switch (s) {
            case 1: return "A weak password: anyone near the computer could guess it.";
            case 2: return "A fair password. Longer is stronger.";
            case 3: return "A good password.";
            case 4: return "A strong password.";
            default: return "";
        }
    }

    /// What crimson-install-system reads. A value can't hold a line break; the window never lets one in.
    public string to_input () {
        var sb = new StringBuilder ();
        string[,] kv = {
            { "sequence", sequence.to_string () }, { "layout", layout }, { "fs", fs.id () }, { "swap", swap }, { "fullname", full_name.strip () }, { "user", user },
            { "password", password }, { "hostname", hostname }, { "autologin", autologin ? "1" : "0" },
            { "keyboard", keyboard }, { "timezone", timezone }, { "locale", locale }
        };
        for (int i = 0; i < kv.length[0]; i++) {
            sb.append_printf ("%s=%s\n", kv[i, 0], kv[i, 1].replace ("\n", " ").replace ("\r", " "));
        }
        if (layout != "erase") sb.append_printf ("espid=%s\nrootid=%s\n", esp_id, root_id);
        if (layout == "manual" && mounts != "") sb.append_printf ("mounts=%s\n", mounts);
        if (encrypt) sb.append_printf ("encrypt=1\npassphrase=%s\n", passphrase.replace ("\r", " ").replace ("\n", " "));
        if (separate_root) sb.append_printf ("rootpassword=%s\n", root_password.replace ("\n", " ").replace ("\r", " "));
        sb.append_printf ("disk=%s\n", disk);
        return sb.str;
    }
}

}
