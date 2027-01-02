// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

private class AudioDevice : Object {
    public string id;
    public string description;
    public int volume;
    public bool muted;
}

// Where sound plays or records, how loud, and whether it's muted. pactl also speaks to PipeWire's PulseAudio service;
// device names are passed as separate arguments. Changes apply as they're made, and changes made elsewhere (the volume
// keys, headphones plugged in) show here as `pactl subscribe` reports them. A level is only sent when it's changed here,
// so opening the page never flattens a stereo balance.
internal class AudioControls : Gtk.Box {
    private string kind;
    private string heading;
    private bool sample;
    private Gtk.Box controls = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.Label note = status_line ();
    private AudioDevice[] devices = {};
    private string current = "";

    private Gtk.DropDown? picker = null;
    private Gtk.ToggleButton? mute = null;
    private Gtk.Scale? level = null;
    private Gtk.Label? percent = null;
    private bool showing = false;           // the controls are being set to what the system has

    private int wanted = -1;
    private bool sending = false;
    private uint send_later = 0;
    private uint read_later = 0;
    private Cancellable? reading;
    private int64 sent_at = 0;

    private Subprocess? watcher = null;
    private Subprocess? listener = null;
    private LevelPicture meter = new LevelPicture ();
    private Gtk.ToggleButton? listen = null;

    public AudioControls (bool output, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
        kind = output ? "sink" : "source";
        heading = output ? "Output" : "Microphone";
        this.sample = sample;
        append (controls);
        append (note);
        if (sample) {
            string[] names = output ? new string[] { "Built-in speakers", "USB headphones" } : new string[] { "Built-in microphone" };
            foreach (var name in names) devices += new AudioDevice () { id = name, description = name, volume = output ? 65 : 80 };
            current = names[0];
            build ();
            return;
        }
        map.connect (() => { read.begin (); watch.begin (); });
        unmap.connect (() => {
            stop (ref watcher);
            stop_listening ();
            if (read_later != 0) { Source.remove (read_later); read_later = 0; }
            if (reading != null) reading.cancel ();
        });
    }

    private static void stop (ref Subprocess? process) {
        if (process != null) process.force_exit ();
        process = null;
    }

    private async string pactl (string[] args, Cancellable? cancel = null) throws Error {
        string[] argv = { "pactl" };
        foreach (var arg in args) argv += arg;
        var result = yield Crimson.Core.run_command (argv, 5000, Crimson.Core.CommandFlags.NONE, cancel);
        if (result.exit_code != 0) {
            var reason = result.diagnostics.strip ();
            throw new IOError.FAILED ("%s", reason != "" ? reason : "The audio service did not respond (exit %d).".printf (result.exit_code));
        }
        return result.output.strip ();
    }

    /// Changes made anywhere, read again a moment after the last one.
    private async void watch () {
        if (watcher != null || Environment.find_program_in_path ("pactl") == null) return;
        try {
            var process = new Subprocess.newv ({ "pactl", "subscribe" }, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            watcher = process;
            var lines = new DataInputStream (process.get_stdout_pipe ());
            string? line;
            while ((line = yield lines.read_line_async ()) != null) {
                if (watcher != process) return;
                if (!line.contains (" on " + kind + " #") && !line.contains (" on server")) continue;
                if (read_later != 0) Source.remove (read_later);
                read_later = Timeout.add (250, () => { read_later = 0; read.begin (); return Source.REMOVE; });
            }
        } catch (Error e) { debug ("pactl subscribe: %s", e.message); }
    }

    private async void read () {
        // Only the latest device list belongs on screen. Never cancel a write.
        if (reading != null) reading.cancel ();
        var query = new Cancellable ();
        reading = query;
        try {
            if (Environment.find_program_in_path ("pactl") == null)
                throw new IOError.NOT_FOUND ("Install pactl to manage audio devices.");
            var parser = new Json.Parser ();
            parser.load_from_data (yield pactl ({ "--format=json", "list", kind + "s" }, query));
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.ARRAY)
                throw new IOError.INVALID_DATA ("The audio service returned an unreadable device list.");
            AudioDevice[] found = {};
            foreach (var node in root.get_array ().get_elements ()) {
                if (node.get_node_type () != Json.NodeType.OBJECT) continue;
                var obj = node.get_object ();
                var device = new AudioDevice ();
                device.id = obj.get_string_member_with_default ("name", "");
                if (device.id == "" || (kind == "source" && device.id.has_suffix (".monitor"))) continue;
                device.description = obj.get_string_member_with_default ("description", device.id);
                device.muted = obj.get_boolean_member_with_default ("mute", false);
                if (!obj.has_member ("volume")) continue;
                var channels = obj.get_object_member ("volume");
                var keys = channels.get_members ();
                if (keys == null) continue;
                device.volume = int.parse (channels.get_object_member (keys.data).get_string_member_with_default ("value_percent", "0%"));
                found += device;
            }
            string now = found.length > 0 ? yield pactl ({ "get-default-" + kind }, query) : "";
            if (query.is_cancelled ()) return;
            // the slider in someone's hand isn't moved under them
            if (wanted >= 0 || sending || GLib.get_monotonic_time () - sent_at < 300 * TimeSpan.MILLISECOND) return;
            bool same = picker != null && found.length == devices.length && now == current;
            for (int i = 0; same && i < found.length; i++) same = found[i].id == devices[i].id && found[i].description == devices[i].description;
            devices = found;
            current = now;
            if (!same) build ();
            else show_device ();
            note.label = found.length == 0 ? "No %s devices are available.".printf (heading.down ()) : "";
        } catch (Error e) {
            if (!query.is_cancelled ()) note.label = e.message;
        } finally {
            if (reading == query) reading = null;
        }
    }

    private AudioDevice? device () {
        foreach (var d in devices) if (d.id == current) return d;
        return null;
    }

    private void build () {
        stop_listening ();
        for (var child = controls.get_first_child (); child != null; child = controls.get_first_child ()) controls.remove (child);
        picker = null;
        if (devices.length == 0) return;
        string[] labels = {};
        foreach (var d in devices) labels += d.description;
        picker = choice (labels, 240);
        picker.selected = Gtk.INVALID_LIST_POSITION;
        for (int i = 0; i < devices.length; i++) if (devices[i].id == current) picker.selected = i;
        picker.update_property (Gtk.AccessibleProperty.LABEL, heading + " device", -1);
        picker.notify["selected"].connect (() => {
            if (picker == null || picker.selected >= devices.length || devices[picker.selected].id == current) return;
            current = devices[picker.selected].id;
            stop_listening ();
            show_device ();
            send.begin ({ "set-default-" + kind, current });
        });
        controls.append (settings_labelled_row (kind == "sink" ? "Play sound through" : "Record with", picker));

        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        mute = new Gtk.ToggleButton ();
        mute.add_css_class ("flat");
        mute.add_css_class ("settings-mute");
        mute.valign = Gtk.Align.CENTER;
        mute.update_property (Gtk.AccessibleProperty.LABEL, kind == "sink" ? "Mute output" : "Mute microphone", -1);
        mute.toggled.connect (() => {
            draw_level ();
            if (showing || device () == null) return;
            device ().muted = mute.active;
            send.begin ({ "set-" + kind + "-mute", current, mute.active ? "1" : "0" });
        });
        line.append (mute);
        level = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 150, 1);
        level.add_mark (100, Gtk.PositionType.BOTTOM, null);
        level.width_request = 220;
        level.update_property (Gtk.AccessibleProperty.LABEL, heading + " volume", -1);
        level.value_changed.connect (() => {
            draw_level ();
            if (showing || device () == null) return;
            wanted = (int) Math.round (level.get_value ());
            if (send_later == 0) send_later = Timeout.add (80, () => { send_later = 0; send_volume.begin (); return Source.REMOVE; });
        });
        line.append (level);
        percent = new Gtk.Label ("");
        percent.width_chars = 5;
        percent.xalign = 1;
        percent.add_css_class ("numeric");
        line.append (percent);
        controls.append (settings_labelled_row ("Volume", line));

        if (kind == "source" && (sample || Environment.find_program_in_path ("parec") != null)) {
            var test = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            meter.width_request = 200;
            if (meter.get_parent () != null) ((Gtk.Box) meter.get_parent ()).remove (meter);
            test.append (meter);
            listen = new Gtk.ToggleButton.with_label ("Listen");
            listen.add_css_class ("pill");
            listen.toggled.connect (() => { if (listen.active) hear.begin (); else stop_listening (); });
            test.append (listen);
            controls.append (settings_labelled_row ("Check the microphone", test, "The lamps follow your voice. Nothing is kept."));
        }
        show_device ();
    }

    private void show_device () {
        var d = device ();
        if (picker == null) return;
        level.sensitive = mute.sensitive = d != null;
        if (d == null) return;
        showing = true;
        level.set_value (d.volume.clamp (0, 150));
        mute.active = d.muted;
        showing = false;
        draw_level ();
    }

    private void draw_level () {
        int v = (int) Math.round (level.get_value ());
        percent.label = "%d%%".printf (v);
        string how = mute.active || v == 0 ? "muted" : v < 34 ? "low" : v < 67 ? "medium" : "high";
        mute.icon_name = (kind == "sink" ? "audio-volume-%s-symbolic" : "microphone-sensitivity-%s-symbolic").printf (how);
        mute.tooltip_text = mute.active ? "Turn the sound back on" : "Mute";
    }

    private async void send_volume () {
        if (sending) return;                // the one on its way sends the newest when it's done
        while (wanted >= 0) {
            int v = wanted;
            wanted = -1;
            var d = device ();
            if (d == null) return;
            d.volume = v;
            sending = true;
            yield send ({ "set-" + kind + "-volume", d.id, "%d%%".printf (v) });
            sending = false;
        }
    }

    private async void send (string[] args) {
        if (sample) return;
        sent_at = GLib.get_monotonic_time ();
        try {
            yield pactl (args);
            note.label = "";
        } catch (Error e) {
            sent_at = 0;
            wanted = -1;
            yield read ();
            note.label = "Couldn’t apply the change. " + e.message;
        }
        sent_at = GLib.get_monotonic_time ();
    }

    // ── the microphone's level: read while Listen is pressed in and the page is open, and let go at once ──

    private async void hear () {
        if (sample) { meter.show_level (0.55); return; }
        try {
            var process = new Subprocess.newv ({ "parec", "--device=" + current, "--format=s16le", "--rate=8000", "--channels=1",
                                                 "--latency-msec=40" }, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            listener = process;
            var stream = process.get_stdout_pipe ();
            var data = new uint8[640];                                   // 40 ms
            while (listener == process) {
                size_t got;
                yield stream.read_all_async (data, Priority.DEFAULT, null, out got);
                if (got < 2 || listener != process) break;
                int peak = 0;
                for (size_t i = 0; i + 1 < got; i += 2) peak = int.max (peak, ((int) (int16) (data[i] | (data[i + 1] << 8))).abs ());
                // the ear's scale: 60 dB from silence to full
                meter.show_level (peak == 0 ? 0 : 1 + 20 * Math.log10 (peak / 32768.0) / 60);
            }
            if (listener == process) {
                stop_listening ();
                note.label = "The microphone stopped answering.";
            }
        } catch (Error e) {
            stop_listening ();
            note.label = "Couldn’t listen to the microphone. " + e.message;
        }
    }

    private void stop_listening () {
        stop (ref listener);
        meter.clear ();
        if (listen != null && listen.active) listen.active = false;
    }
}
}
