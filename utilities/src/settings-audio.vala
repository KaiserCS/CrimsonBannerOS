// SPDX-License-Identifier: GPL-3.0-or-later
// Sound device controls for PulseAudio and PipeWire's PulseAudio service.
private class AudioDevice : Object {
    public string name;
    public string description;
    public int volume;
    public bool muted;

    public AudioDevice (string name, string description, int volume, bool muted) {
        this.name = name;
        this.description = description;
        this.volume = volume;
        this.muted = muted;
    }
}

private class AudioControls : Gtk.Box {
    private Gtk.DropDown device = new Gtk.DropDown (null, null);
    private Gtk.Scale volume = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 150, 1);
    private Gtk.Label percentage = new Gtk.Label ("");
    private Gtk.Switch mute = new Gtk.Switch ();
    private Gtk.Box adjustments = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.Label status = Utility.status_line ();
    private AudioDevice[] devices = {};
    private AudioDevice? active;
    private string kind;
    private string? pactl;
    private bool sample;
    private bool loading = true;
    private uint pending_volume;

    public AudioControls (bool input, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        kind = input ? "source" : "sink";
        pactl = Environment.find_program_in_path ("pactl");

        device.update_property (Gtk.AccessibleProperty.LABEL, input ? "Input device" : "Output device", -1);
        device.hexpand = true;
        append (row ("Device", device));
        volume.draw_value = false;
        volume.hexpand = true;
        volume.update_property (Gtk.AccessibleProperty.LABEL, input ? "Input volume" : "Output volume", -1);
        percentage.width_chars = 5;
        percentage.xalign = 1;
        var level = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        level.hexpand = true;
        level.append (volume);
        level.append (percentage);
        adjustments.append (row ("Volume", level));
        mute.update_property (Gtk.AccessibleProperty.LABEL, input ? "Mute microphone" : "Mute output", -1);
        mute.valign = Gtk.Align.CENTER;
        adjustments.append (row (input ? "Mute microphone" : "Mute output", mute));
        append (adjustments);
        append (status);
        device.sensitive = false;
        adjustments.sensitive = false;

        device.notify["selected"].connect (() => {
            if (loading || device.selected >= devices.length) return;
            change.begin ("set-default-" + kind, devices[device.selected].name);
        });
        mute.notify["active"].connect (() => {
            if (loading || active == null) return;
            change.begin ("set-" + kind + "-mute", active.name, mute.active ? "1" : "0");
        });
        volume.value_changed.connect (() => {
            percentage.label = "%d%%".printf ((int) volume.get_value ());
            if (loading || active == null) return;
            if (pending_volume != 0) Source.remove (pending_volume);
            pending_volume = Timeout.add (160, () => {
                pending_volume = 0;
                var selected = active;
                if (get_root () != null && selected != null) {
                    change.begin ("set-" + kind + "-volume", selected.name,
                        "%d%%".printf ((int) volume.get_value ()));
                }
                return Source.REMOVE;
            });
        });
        unmap.connect (() => {
            if (pending_volume != 0) {
                Source.remove (pending_volume);
                pending_volume = 0;
            }
        });
        if (sample) {
            var example = new AudioDevice ("sample", input ? "Built-in microphone" : "Built-in speakers",
                input ? 70 : 56, false);
            devices = { example };
            show_devices (example.name);
            loading = false;
        } else if (pactl == null) {
            message ("Install pactl to manage audio devices.");
        } else {
            message ("Reading audio devices…");
            load.begin ();
        }
    }

    private Gtk.Box row (string title, Gtk.Widget control) {
        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var label = new Gtk.Label (title);
        label.xalign = 0;
        label.width_request = 135;
        label.hexpand = true;
        label.wrap = true;
        line.append (label);
        line.append (control);
        return line;
    }

    private void message (string detail) {
        status.label = detail;
        status.visible = detail != "";
    }

    private async string command (string[] args) throws Error {
        string[] argv = { pactl };
        foreach (string arg in args) argv += arg;
        var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        launcher.setenv ("LC_ALL", "C", true);
        var process = launcher.spawnv (argv);
        uint timeout = 0;
        timeout = Timeout.add_seconds (5, () => {
            timeout = 0;
            process.force_exit ();
            return Source.REMOVE;
        });
        string? output, errors;
        try {
            yield process.communicate_utf8_async (null, null, out output, out errors);
        } finally {
            if (timeout != 0) Source.remove (timeout);
        }
        if (!process.get_successful ()) throw new IOError.FAILED ("Audio command failed.");
        return output ?? "";
    }

    private async void load (string failure = "") {
        try {
            var listing = yield command ({ "--format=json", "list", kind + "s" });
            var parser = new Json.Parser ();
            parser.load_from_data (listing);
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.ARRAY)
                throw new IOError.INVALID_DATA ("Invalid audio device list.");
            AudioDevice[] found = {};
            foreach (unowned Json.Node entry in root.get_array ().get_elements ()) {
                if (entry.get_node_type () != Json.NodeType.OBJECT) continue;
                var info = entry.get_object ();
                var name = info.get_string_member_with_default ("name", "");
                if (name == "" || (kind == "source" && name.has_suffix (".monitor"))) continue;
                int level = 0;
                if (info.has_member ("volume")) {
                    var channels = info.get_object_member ("volume");
                    foreach (unowned string channel in channels.get_members ()) {
                        var value = channels.get_object_member (channel).get_int_member_with_default ("value", 0);
                        level = int.max (level, (int) Math.round (value * 100.0 / 65536));
                    }
                }
                found += new AudioDevice (name, info.get_string_member_with_default ("description", name),
                    level, info.get_boolean_member_with_default ("mute", false));
            }
            var current = found.length > 0 ? yield command ({ "get-default-" + kind }) : "";
            devices = found;
            show_devices (current.strip ());
            if (failure != "") message (failure);
        } catch (Error error) {
            devices = {};
            show_devices ("");
            message ("Could not read audio devices. Check that the sound service is running, then refresh.");
        }
        loading = false;
    }

    private void show_devices (string current) {
        active = null;
        uint selected = Gtk.INVALID_LIST_POSITION;
        var names = new Gtk.StringList (null);
        for (int i = 0; i < devices.length; i++) {
            names.append (devices[i].description);
            if (devices[i].name == current) {
                selected = (uint) i;
                active = devices[i];
            }
        }
        device.model = names;
        device.selected = selected;
        device.sensitive = devices.length > 0;
        adjustments.sensitive = active != null;
        if (active != null) {
            volume.set_value (active.volume);
            percentage.label = "%d%%".printf (active.volume);
            mute.active = active.muted;
            message ("");
        } else {
            volume.set_value (0);
            percentage.label = "";
            mute.active = false;
            message (devices.length == 0 ? "No devices found." : "Choose a device.");
        }
    }

    private async void change (string verb, string name, string? value = null) {
        string[] pending = {};
        if (pending_volume != 0) {
            Source.remove (pending_volume);
            pending_volume = 0;
            if (active != null)
                pending = { "set-" + kind + "-volume", active.name, "%d%%".printf ((int) volume.get_value ()) };
        }
        loading = true;
        if (sample) {
            if (verb == "set-default-" + kind) show_devices (name);
            loading = false;
            return;
        }
        device.sensitive = false;
        adjustments.sensitive = false;
        string[] args = { verb, name };
        if (value != null) args += value;
        string failure = "";
        try {
            if (pending.length > 0) yield command (pending);
        } catch (Error error) {
            failure = "Could not change the volume. Check the device and try again.";
        }
        try { yield command (args); }
        catch (Error error) { failure = "Could not change the audio setting. Check the device and try again."; }
        yield load (failure);
    }
}
