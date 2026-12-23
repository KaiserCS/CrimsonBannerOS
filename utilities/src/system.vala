// SPDX-License-Identifier: GPL-3.0-or-later
// What Task Manager reads from the kernel (/proc): the running programs with their processor time and memory, the
// processor's time as a whole, the memory, the graphics card's memory (/sys) and how long the computer has been on, and how they're written.
namespace Utility {

/// One running program as /proc shows it.
public class Proc : Object {
    public int pid;
    public string name = "";
    public uint64 ticks;          // processor time so far (user + system), in clock ticks
    public int64 bytes;           // memory in use (resident)
    public int64 vram;            // graphics memory in use
    public double cpu;            // share of the whole processor since the last look, 0–100
}

/// Name and processor ticks from a /proc/PID/stat line: "PID (name) state ppid … utime stime …". The name is in
/// brackets and may hold spaces and brackets itself, so the fields are counted from the last ')'.
public bool parse_stat (string line, out string name, out uint64 ticks) {
    name = "";
    ticks = 0;
    int open = line.index_of ("("), close = line.last_index_of (")");
    if (open < 0 || close < open) return false;
    name = line.substring (open + 1, close - open - 1);
    var rest = line.substring (close + 1).strip ().split (" ");
    // rest[0] is the state (field 3); utime and stime are fields 14 and 15
    if (rest.length < 13) return false;
    ticks = uint64.parse (rest[11]) + uint64.parse (rest[12]);
    return true;
}

/// The processor as a whole from /proc/stat's first line: busy and total ticks.
public bool parse_cpu_line (string line, out uint64 busy, out uint64 total) {
    busy = 0;
    total = 0;
    if (!line.has_prefix ("cpu ")) return false;
    var f = line.substring (4).strip ().split (" ");
    int i = 0;
    foreach (var x in f) {
        if (x.length == 0) continue;
        uint64 v = uint64.parse (x);
        total += v;
        if (i != 3 && i != 4) busy += v;          // idle and iowait aren't busy
        i++;
    }
    return total > 0;
}

/// The memory in use and in all, in kilobytes, from /proc/meminfo's text.
public bool parse_meminfo (string text, out int64 used_kb, out int64 total_kb) {
    int64 total = 0, avail = 0;
    foreach (var line in text.split ("\n")) {
        if (line.has_prefix ("MemTotal:")) total = int64.parse (line.substring (9).strip ().split (" ")[0]);
        else if (line.has_prefix ("MemAvailable:")) avail = int64.parse (line.substring (13).strip ().split (" ")[0]);
    }
    used_kb = total - avail;
    total_kb = total;
    return total > 0;
}

/// "3.1 / 15.5 GB".
public string memory_text (int64 used_kb, int64 total_kb) {
    return "%s / %s GB".printf (one_place (used_kb / 1048576.0), one_place (total_kb / 1048576.0));
}

/// The graphics card's own memory in use and in all, in kilobytes: of several cards, the one with the most, so a
/// processor's built-in graphics never stand in for a card. False where no driver says (only amdgpu gives both).
public bool read_vram (out int64 used_kb, out int64 total_kb, string drm_dir = "/sys/class/drm") {
    used_kb = 0;
    total_kb = 0;
    try {
        var dir = Dir.open (drm_dir);
        string? name;
        while ((name = dir.read_name ()) != null) {
            if (!name.has_prefix ("card") || name.contains ("-")) continue;         // card1-DP-1 is a screen
            string used, total;
            try {
                FileUtils.get_contents (Path.build_filename (drm_dir, name, "device", "mem_info_vram_total"), out total);
                FileUtils.get_contents (Path.build_filename (drm_dir, name, "device", "mem_info_vram_used"), out used);
            } catch (Error e) { continue; }
            int64 kb = int64.parse (total.strip ()) >> 10;
            if (kb <= total_kb) continue;
            total_kb = kb;
            used_kb = int64.parse (used.strip ()) >> 10;
        }
    } catch (Error e) { }
    return total_kb > 0;
}

/// The graphics memory in one /proc/PID/fdinfo text, in bytes, and the client it belongs to: a program that opened
/// the card once and passed it round has the same client under several numbers. The kernel's drm-usage-stats names
/// these lines; drm-memory-vram is the older name.
public int64 parse_fdinfo (string text, out string client) {
    client = "";
    int64 resident = -1, memory = -1;
    foreach (var line in text.split ("\n")) {
        int colon = line.index_of (":");
        if (colon < 0) continue;
        var key = line.substring (0, colon);
        var value = line.substring (colon + 1).strip ();
        if (key == "drm-client-id" || key == "drm-pdev") { client += key + value + " "; continue; }
        bool newer = key.has_prefix ("drm-resident-vram");
        if (!newer && !key.has_prefix ("drm-memory-vram")) continue;
        int64 bytes = int64.parse (value);
        if (value.has_suffix ("KiB")) bytes <<= 10;
        else if (value.has_suffix ("MiB")) bytes <<= 20;
        if (newer) resident = int64.max (resident, 0) + bytes;
        else memory = int64.max (memory, 0) + bytes;
    }
    return resident >= 0 ? resident : int64.max (memory, 0);
}

/// The graphics memory a program holds, in bytes. 0 for another user's programs, which the kernel doesn't show.
public int64 process_vram (int pid, string proc_dir = "/proc") {
    var root = Path.build_filename (proc_dir, pid.to_string ());
    int64 sum = 0;
    string[] seen = {};
    try {
        var dir = Dir.open (Path.build_filename (root, "fd"));
        string? fd;
        while ((fd = dir.read_name ()) != null) {
            try {
                if (!FileUtils.read_link (Path.build_filename (root, "fd", fd)).has_prefix ("/dev/dri/")) continue;
                string text, client;
                FileUtils.get_contents (Path.build_filename (root, "fdinfo", fd), out text);
                int64 bytes = parse_fdinfo (text, out client);
                if (client in seen) continue;
                seen += client;
                sum += bytes;
            } catch (Error e) { }          // closed meanwhile
        }
    } catch (Error e) { }
    return sum;
}

/// "2d 4h", or "3h 12m" under a day.
public string uptime_text (double seconds) {
    int64 s = (int64) seconds;
    int64 days = s / 86400, hours = s % 86400 / 3600, minutes = s % 3600 / 60;
    return days >= 1 ? "%lldd %lldh".printf (days, hours) : "%lldh %lldm".printf (hours, minutes);
}

/// "512 MB", "1.5 GB".
public string process_memory (int64 bytes) {
    if (bytes >= (1 << 30)) return "%s GB".printf (one_place (bytes / 1073741824.0));
    return "%lld MB".printf (bytes >> 20);
}

/// "3.5 %".
public string percent (double v) { return "%s %%".printf ("%.1f".printf (v).replace (",", ".")); }

/// The desktop and its compositor: ending them ends the session, so Task Manager won't.
public bool is_desktop (string name) {
    return name == "crimson-shell" || name == "redstar-comp" || name.has_prefix ("crimson-banner");
}

/// Reads the running programs. Pages are 4 KB on every machine Crimson Banner runs on.
public GenericArray<Proc> read_processes (string proc_dir = "/proc") {
    var list = new GenericArray<Proc> ();
    try {
        var d = Dir.open (proc_dir);
        string? n;
        while ((n = d.read_name ()) != null) {
            if (n.length == 0 || !n[0].isdigit ()) continue;
            string stat, statm;
            try {
                FileUtils.get_contents (Path.build_filename (proc_dir, n, "stat"), out stat);
                FileUtils.get_contents (Path.build_filename (proc_dir, n, "statm"), out statm);
            } catch (Error e) { continue; }      // ended meanwhile, or not ours to read
            var p = new Proc ();
            p.pid = int.parse (n);
            string name;
            uint64 ticks;
            if (!parse_stat (stat.strip (), out name, out ticks)) continue;
            p.name = name;
            p.ticks = ticks;
            var pages = statm.strip ().split (" ");
            if (pages.length > 1) p.bytes = int64.parse (pages[1]) * 4096;
            list.add (p);
        }
    } catch (Error e) { }
    return list;
}

}
