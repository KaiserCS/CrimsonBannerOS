// SPDX-License-Identifier: GPL-3.0-or-later
namespace Crimson.Core {

public errordomain SoundError {
    /// The tool that speaks to the sound server isn't installed.
    UNAVAILABLE,
    /// The sound server isn't running, or refused. The message is its own reason: for the person at the screen, never a log.
    FAILED,
    /// It answered something that can't be read.
    UNREADABLE
}

public enum SoundKind {
    OUTPUT,
    INPUT;

    internal string tool_name () { return this == OUTPUT ? "sink" : "source"; }
}

/// A socket or speaker of a device: a laptop's speakers and its headphone socket are two ports of one output.
public class SoundPort : Object {
    public string id = "";
    public string label = "";
    public string form = "";
    /// Known to have nothing plugged in.
    public bool unplugged;
}

public class SoundDevice : Object {
    public string id = "";
    public string label = "";
    /// The first channel's percentage, or -1 when the device has no volume.
    public int level = -1;
    public bool muted;
    /// How it's made and connected ("headphone", "bluetooth"), when the system knows.
    public string form = "";
    public string bus = "";
    public string active_port = "";
    public SoundPort[] ports = {};

    private static string text (Json.Object o, string name, string otherwise = "") {
        var node = o.get_member (name);
        return node != null && node.get_value_type () == typeof (string) ? node.get_string () : otherwise;
    }

    private static Json.Node? member (Json.Object o, string name, Json.NodeType type) {
        var node = o.get_member (name);
        return node != null && node.get_node_type () == type ? node : null;
    }

    /// The devices in `pactl --format=json list sinks` or `sources`, in its order. Left out: PulseAudio's stand-in for
    /// having no output, and the inputs that only repeat what an output plays.
    public static SoundDevice[] parse (string json, SoundKind kind) throws SoundError {
        var parser = new Json.Parser ();
        try { parser.load_from_data (json); }
        catch (Error e) { throw new SoundError.UNREADABLE ("The audio service returned an unreadable device list."); }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.ARRAY)
            throw new SoundError.UNREADABLE ("The audio service returned an unreadable device list.");
        SoundDevice[] found = {};
        foreach (var node in root.get_array ().get_elements ()) {
            if (node.get_node_type () != Json.NodeType.OBJECT) continue;
            var o = node.get_object ();
            var device = new SoundDevice ();
            device.id = text (o, "name");
            if (device.id == "" || device.id == "auto_null" || (kind == SoundKind.INPUT && device.id.has_suffix (".monitor"))) continue;
            device.label = text (o, "description", device.id);
            device.active_port = text (o, "active_port");
            var mute = o.get_member ("mute");
            device.muted = mute != null && mute.get_value_type () == typeof (bool) && mute.get_boolean ();
            var volume = member (o, "volume", Json.NodeType.OBJECT);
            var channels = volume != null ? volume.get_object ().get_members () : null;
            if (channels != null) {
                var channel = member (volume.get_object (), channels.data, Json.NodeType.OBJECT);
                if (channel != null) device.level = Sound.percent (text (channel.get_object (), "value_percent"));
            }
            var properties = member (o, "properties", Json.NodeType.OBJECT);
            if (properties != null) {
                device.form = text (properties.get_object (), "device.form_factor");
                device.bus = text (properties.get_object (), "device.bus");
            }
            SoundPort[] sockets = {};
            var ports = member (o, "ports", Json.NodeType.ARRAY);
            if (ports != null) foreach (var p in ports.get_array ().get_elements ()) {
                if (p.get_node_type () != Json.NodeType.OBJECT) continue;
                var port = new SoundPort ();
                port.id = text (p.get_object (), "name");
                if (port.id == "") continue;
                port.label = text (p.get_object (), "description", port.id);
                port.form = text (p.get_object (), "type");
                port.unplugged = text (p.get_object (), "availability") == "not available";
                sockets += port;
            }
            device.ports = sockets;
            found += device;
        }
        return found;
    }
}

/// How loud, and whether it's muted.
public class SoundLevel : Object {
    public int percent { get; internal set; }
    public bool muted { get; internal set; }
}

/// Where sound plays and records. pactl does the work, for PipeWire and PulseAudio alike, and stays out of the interface.
/// An empty device means the default one.
public class Sound : Object {
    /// The loudest any program here sets. Above 100 the sound is amplified and may distort.
    public const int LOUDEST = 150;
    private const uint TIMEOUT = 5000;
    private string tool;
    private int steps = 0;
    private int steps_most = LOUDEST;
    private bool stepping = false;

    /// TOOL: the tests' stand-in.
    public Sound (string tool = "pactl") { this.tool = tool; }

    public bool available { get { return Environment.find_program_in_path (tool) != null; } }

    /// The first percentage in a text, or -1.
    internal static int percent (string text) {
        int end = text.index_of_char ('%'), start = end;
        while (start > 0 && text[start - 1].isdigit ()) start--;
        return end > 0 && start < end ? int.parse (text.substring (start, end - start)) : -1;
    }

    private static string name (SoundKind kind, string device) throws SoundError {
        if (device == "") return kind == SoundKind.OUTPUT ? "@DEFAULT_SINK@" : "@DEFAULT_SOURCE@";
        // never read as an option
        if (device.has_prefix ("-")) throw new SoundError.FAILED ("There's no such device.");
        return device;
    }

    private async string run (string[] args, Cancellable? cancellable) throws SoundError, IOError {
        string[] argv = { tool };
        foreach (var arg in args) argv += arg;
        CommandResult result;
        // its answers are translated otherwise
        try { result = yield run_command (argv, TIMEOUT, CommandFlags.C_LOCALE, cancellable); }
        catch (IOError.CANCELLED e) { throw e; }
        catch (IOError.TIMED_OUT e) { throw new SoundError.FAILED ("The audio service did not respond."); }
        catch (SpawnError e) { throw new SoundError.UNAVAILABLE ("Install pactl to manage audio devices."); }
        catch (Error e) { throw new SoundError.UNREADABLE ("The audio service returned an unreadable answer."); }
        if (result.exit_code != 0) {
            var reason = result.diagnostics.strip ();
            throw new SoundError.FAILED ("%s", reason != "" ? reason : "The audio service did not respond (exit %d).".printf (result.exit_code));
        }
        return result.output.strip ();
    }

    public async SoundLevel level (SoundKind kind = SoundKind.OUTPUT, string device = "", Cancellable? cancellable = null) throws SoundError, IOError {
        var now = new SoundLevel ();
        now.percent = percent (yield run ({ "get-" + kind.tool_name () + "-volume", name (kind, device) }, cancellable));
        if (now.percent < 0) throw new SoundError.UNREADABLE ("The audio service returned an unreadable volume.");
        now.muted = (yield run ({ "get-" + kind.tool_name () + "-mute", name (kind, device) }, cancellable)).has_suffix ("yes");
        return now;
    }

    /// Every channel at one level, from 0 to LOUDEST.
    public async void set_level (int percent, SoundKind kind = SoundKind.OUTPUT, string device = "", Cancellable? cancellable = null) throws SoundError, IOError {
        yield run ({ "set-" + kind.tool_name () + "-volume", name (kind, device), "%d%%".printf (percent.clamp (0, LOUDEST)) }, cancellable);
    }

    /// The default output louder or quieter, keeping the balance between its channels, and never louder than MOST. One
    /// already louder stays there, and comes down a step at a time. Quick presses add up.
    public async void step (int delta, int most = LOUDEST) throws SoundError, IOError {
        steps += delta;
        steps_most = most;
        if (stepping) return;
        stepping = true;
        try {
            while (steps != 0) {
                int change = steps;
                bool louder = change > 0;
                steps = 0;
                if (change > 0) change = int.min (change, steps_most - (yield level ()).percent);
                // nothing left to add: it's as loud as it goes, or louder already
                if (change == 0 || (change < 0 && louder)) continue;
                yield run ({ "set-sink-volume", "@DEFAULT_SINK@", "%+d%%".printf (change) }, null);
            }
        } finally {
            steps = 0;
            stepping = false;
        }
    }

    public async void set_muted (bool muted, SoundKind kind = SoundKind.OUTPUT, string device = "", Cancellable? cancellable = null) throws SoundError, IOError {
        yield run ({ "set-" + kind.tool_name () + "-mute", name (kind, device), muted ? "1" : "0" }, cancellable);
    }

    public async void toggle_muted () throws SoundError, IOError {
        yield run ({ "set-sink-mute", "@DEFAULT_SINK@", "toggle" }, null);
    }

    /// What's there to play through or record with, and which of them is the default (empty for none).
    public async SoundDevice[] devices (SoundKind kind, Cancellable? cancellable, out string current) throws SoundError, IOError {
        current = "";
        var found = SoundDevice.parse (yield run ({ "--format=json", "list", kind.tool_name () + "s" }, cancellable), kind);
        if (found.length > 0) current = yield run ({ "get-default-" + kind.tool_name () }, cancellable);
        return found;
    }

    /// Makes a device the default, by one of its ports when it's named. Programs already playing move with it.
    public async void choose (SoundKind kind, string device, string port = "") throws SoundError, IOError {
        var id = name (kind, device);
        if (port != "") yield run ({ "set-" + kind.tool_name () + "-port", id, port }, null);
        yield run ({ "set-default-" + kind.tool_name (), id }, null);
    }

    /// Says when something changes, until it's stopped.
    public SoundWatch watch (SoundKind kind) { return new SoundWatch (tool, kind); }
}

/// The sound server saying that a device of one kind, or the default, may have changed. Waiting for that leaves an idle
/// computer asleep, which asking every few seconds doesn't.
public class SoundWatch : Object {
    // tried again when the sound server went: soon, then less and less often
    private const uint RETRY_FIRST = 2;
    private const uint RETRY_MOST = 64;
    private string tool;
    private SoundKind kind;
    private uint retry = RETRY_FIRST;
    private uint again = 0;
    private uint soon = 0;
    private Subprocess? process;
    private bool running = false;

    /// Something may be different: also at the start, and when the server goes or comes back.
    public signal void changed ();

    internal SoundWatch (string tool, SoundKind kind) {
        this.tool = tool;
        this.kind = kind;
    }

    /// Whether a line may mean another volume or device. Asking makes lines about clients, which must not count.
    public static bool concerns (string line, SoundKind kind) {
        return line.contains (" on " + kind.tool_name () + " #") || line.contains (" on server #");
    }

    public void start () {
        if (running) return;
        running = true;
        retry = RETRY_FIRST;
        follow.begin ();
    }

    public void stop () {
        running = false;
        if (again != 0) { Source.remove (again); again = 0; }
        if (soon != 0) { Source.remove (soon); soon = 0; }
        if (process != null) process.force_exit ();
        process = null;
    }

    private async void follow () {
        Subprocess? mine = null;
        try {
            var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            launcher.setenv ("LC_ALL", "C", true);
            // setpriv: it goes when the program does, also when that crashed
            string[] argv = {};
            if (Environment.find_program_in_path ("setpriv") != null) argv = { "setpriv", "--pdeathsig", "TERM" };
            argv += tool;
            argv += "subscribe";
            process = mine = launcher.spawnv (argv);
            var lines = new DataInputStream (mine.get_stdout_pipe ());
            changed ();
            string? line;
            while ((line = yield lines.read_line_async ()) != null) {
                if (process != mine) return;
                retry = RETRY_FIRST;
                if (concerns (line, kind)) later ();
            }
            yield mine.wait_async ();
        } catch (Error e) { debug ("the sound server isn't followed: %s", e.message); }
        // stopped, or started again since
        if (process != mine || !running) return;
        process = null;
        changed ();
        if (!running) return;
        again = Timeout.add_seconds (retry, () => { again = 0; follow.begin (); return Source.REMOVE; });
        retry = uint.min (retry * 2, RETRY_MOST);
    }

    // a slider dragged makes many lines
    private void later () {
        if (soon == 0) soon = Timeout.add (100, () => { soon = 0; changed (); return Source.REMOVE; });
    }
}

}
