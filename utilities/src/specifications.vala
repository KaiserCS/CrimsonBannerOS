// SPDX-License-Identifier: GPL-3.0-or-later
// Task Manager's Specifications: what the computer is made of, read from /proc and /sys. Nothing that singles a
// computer out is read: no serial numbers, no network addresses, no computer name.
namespace Utility {

/// One line of the specifications, under its section.
public class Spec {
    public string section;
    public string name;
    public string value;
    public Spec (string section, string name, string value) {
        this.section = section;
        this.name = name;
        this.value = value;
    }
}

private string first_line (string root, string path) {
    try {
        string text;
        FileUtils.get_contents (Path.build_filename (root, path), out text);
        // firmware writes some of these, not always as UTF-8
        var lines = text.make_valid ().strip ().split ("\n");
        return lines.length > 0 ? lines[0].strip () : "";
    } catch (Error e) { return ""; }
}

/// The processor from /proc/cpuinfo: its name, its cores and its threads. Cores are 0 where the kernel doesn't say.
public void parse_cpuinfo (string text, out string name, out int cores, out int threads) {
    name = "";
    threads = 0;
    string package = "";
    string[] seen = {};
    foreach (var line in text.split ("\n")) {
        int colon = line.index_of (":");
        if (colon < 0) continue;
        var key = line.substring (0, colon).strip ();
        var value = line.substring (colon + 1).strip ();
        if (key == "processor") threads++;
        else if (key == "model name" && name == "") name = value.replace ("(R)", "").replace ("(TM)", "").replace ("(tm)", "");
        else if (key == "physical id") package = value;
        else if (key == "core id" && !((package + "/" + value) in seen)) seen += package + "/" + value;
    }
    cores = seen.length;
}

/// A card's name as it's sold, from libdrm's list of AMD cards: "7480,	CF,	AMD Radeon RX 7600". "" when not there.
public string amdgpu_name (string ids, string device, string revision) {
    foreach (var line in ids.split ("\n")) {
        var parts = line.split (",", 3);
        if (parts.length == 3 && parts[0].strip ().ascii_casecmp (device) == 0 && parts[1].strip ().ascii_casecmp (revision) == 0)
            return parts[2].strip ();
    }
    return "";
}

/// A card's name from hwdata's pci.ids, by its four-figure vendor and device: the name it's sold under, where the
/// list has it in brackets. "" when not there.
public string pci_name (string ids, string vendor, string device) {
    bool ours = false;
    string maker = "";
    foreach (var line in ids.split ("\n")) {
        if (line.length == 0 || line[0] == '#') continue;
        if (line[0] != '\t') {
            if (ours) break;
            ours = line.has_prefix (vendor + "  ");
            if (ours) maker = line.substring (6);
        } else if (ours && line.has_prefix ("\t" + device + "  ")) {
            var name = line.substring (7);
            int open = name.index_of ("["), close = name.last_index_of ("]");
            if (open >= 0 && close > open) name = name.substring (open + 1, close - open - 1);
            if (vendor == "1002") maker = "AMD";
            else if (vendor == "10de") maker = "NVIDIA";
            else if (vendor == "8086") maker = "Intel";
            return name.has_prefix (maker) ? name : maker + " " + name;
        }
    }
    return "";
}

private string[] sorted_names (string path) {
    var names = new GenericArray<string> ();
    try {
        var dir = Dir.open (path);
        string? name;
        while ((name = dir.read_name ()) != null) names.add (name);
    } catch (Error e) { }
    names.sort (strcmp);
    string[] all = {};
    foreach (var n in names) all += n;
    return all;
}

private string graphics_text (string root, string card) {
    var at = "sys/class/drm/" + card + "/device/";
    // "0x1002" as the lists write it
    var vendor = first_line (root, at + "vendor").replace ("0x", "");
    var device = first_line (root, at + "device").replace ("0x", "");
    string name = "", ids;
    try {
        if (vendor == "1002") {
            FileUtils.get_contents (Path.build_filename (root, "usr/share/libdrm/amdgpu.ids"), out ids);
            name = amdgpu_name (ids, device, first_line (root, at + "revision").replace ("0x", ""));
        }
    } catch (Error e) { }
    try {
        if (name == "" && vendor != "") {
            FileUtils.get_contents (Path.build_filename (root, "usr/share/hwdata/pci.ids"), out ids);
            name = pci_name (ids, vendor, device);
        }
    } catch (Error e) { }
    if (name == "") name = vendor != "" ? "Unknown card (%s:%s)".printf (vendor, device) : "Built-in graphics";
    int64 vram = int64.parse (first_line (root, at + "mem_info_vram_total"));
    if (vram > 0) name += " · %s GB".printf (one_place (vram / 1073741824.0));
    try {
        name += " · " + Path.get_basename (FileUtils.read_link (Path.build_filename (root, at + "driver"))) + " driver";
    } catch (Error e) { }
    return name;
}

/// The computer's parts and its system. What the kernel doesn't say is left out. root: where /proc, /sys and /usr are.
public GenericArray<Spec> read_specifications (string root = "/") {
    var all = new GenericArray<Spec> ();
    // makers who left these unset leave words like "To Be Filled By O.E.M."
    string[] unset = { "", "To Be Filled By O.E.M.", "To be filled by O.E.M.", "System Product Name", "System manufacturer", "Default string", "Not Specified", "O.E.M." };
    string[,] boards = { { "Computer", "sys_vendor", "product_name" }, { "Motherboard", "board_vendor", "board_name" } };
    for (int i = 0; i < boards.length[0]; i++) {
        var maker = first_line (root, "sys/class/dmi/id/" + boards[i, 1]);
        var model = first_line (root, "sys/class/dmi/id/" + boards[i, 2]);
        if (model in unset) continue;
        all.add (new Spec ("Computer", boards[i, 0] == "Computer" ? "Model" : boards[i, 0], maker in unset || model.has_prefix (maker) ? model : maker + " " + model));
    }
    var firmware = first_line (root, "sys/class/dmi/id/bios_version");
    if (!(firmware in unset)) {
        var date = first_line (root, "sys/class/dmi/id/bios_date");
        all.add (new Spec ("Computer", "Firmware", date != "" ? "%s (%s)".printf (firmware, date) : firmware));
    }

    string text;
    try {
        string name;
        int cores, threads;
        FileUtils.get_contents (Path.build_filename (root, "proc/cpuinfo"), out text);
        parse_cpuinfo (text, out name, out cores, out threads);
        if (name != "") all.add (new Spec ("Processor", "Model", name));
        var count = "%d %s".printf (threads, threads == 1 ? "thread" : "threads");
        if (cores > 0) count = "%d %s, %s".printf (cores, cores == 1 ? "core" : "cores", count);
        if (threads > 0) all.add (new Spec ("Processor", "Cores", count));
        int64 khz = int64.parse (first_line (root, "sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq"));
        if (khz > 0) all.add (new Spec ("Processor", "Top speed", "%s GHz".printf (one_place (khz / 1000000.0))));
    } catch (Error e) { }

    try {
        FileUtils.get_contents (Path.build_filename (root, "proc/meminfo"), out text);
        int64 used, total;
        // a little less than what's fitted: the firmware and built-in graphics keep some
        if (parse_meminfo (text, out used, out total)) all.add (new Spec ("Memory", "Usable", "%s GB".printf (one_place (total / 1048576.0))));
        foreach (var line in text.split ("\n")) {
            if (!line.has_prefix ("SwapTotal:")) continue;
            int64 swap = int64.parse (line.substring (10).strip ());
            all.add (new Spec ("Memory", "Swap", swap > 0 ? "%s GB".printf (one_place (swap / 1048576.0)) : "None"));
        }
    } catch (Error e) { }

    int n = 0;
    foreach (var card in sorted_names (Path.build_filename (root, "sys/class/drm"))) {
        if (!card.has_prefix ("card") || card.contains ("-")) continue;                 // card1-DP-1 is a screen
        n++;
        all.add (new Spec ("Graphics", n == 1 ? "Card" : "Card %d".printf (n), graphics_text (root, card)));
    }

    n = 0;
    foreach (var drive in sorted_names (Path.build_filename (root, "sys/block"))) {
        var at = "sys/block/" + drive + "/";
        // only real drives have a device behind them; sr0 is a disc drive
        if (drive.has_prefix ("sr") || !FileUtils.test (Path.build_filename (root, at, "device"), FileTest.EXISTS)) continue;
        uint64 size = uint64.parse (first_line (root, at + "size")) * 512;
        if (size == 0) continue;                                                        // a card reader with no card
        var model = first_line (root, at + "device/model");
        string kind = first_line (root, at + "removable") == "1" ? "removable"
                      : first_line (root, at + "queue/rotational") == "1" ? "hard disk"
                      : drive.has_prefix ("nvme") ? "NVMe solid-state" : "solid-state";
        if (drive.has_prefix ("vd")) kind = "virtual";
        n++;
        all.add (new Spec ("Storage", n == 1 ? "Drive" : "Drive %d".printf (n), "%s%s · %s".printf (model != "" ? model + " · " : "", drive_size (size), kind)));
    }

    var os = "";
    foreach (var path in new string[] { "etc/os-release", "usr/lib/os-release" }) {
        try {
            FileUtils.get_contents (Path.build_filename (root, path), out text);
            foreach (var line in text.split ("\n")) if (line.has_prefix ("PRETTY_NAME=")) os = line.substring (12).replace ("\"", "").strip ();
        } catch (Error e) { }
        if (os != "") break;
    }
    if (os != "") all.add (new Spec ("System", "Version", os));
    var kernel = first_line (root, "proc/sys/kernel/osrelease");
    if (kernel != "") all.add (new Spec ("System", "Kernel", "Linux " + kernel));
    return all;
}

/// The specifications as plain text, a section at a time.
public string specifications_text (GenericArray<Spec> all) {
    var text = new StringBuilder ();
    string section = "";
    foreach (var s in all) {
        if (s.section != section) {
            if (section != "") text.append ("\n");
            text.append (s.section + "\n");
            section = s.section;
        }
        text.append ("  %s: %s\n".printf (s.name, s.value));
    }
    return text.str;
}
}
