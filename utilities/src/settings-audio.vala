// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

private class AudioDevice : Object {
    public string id;
    public string description;
    public int volume;
    public bool muted;
}

// pactl also speaks to PipeWire's PulseAudio service. Device identifiers are passed as
// individual arguments. Editing a level never collapses stereo balance unless the user changes it.
internal class AudioControls : Gtk.Box {
    private string kind;
    private string heading;
    private Gtk.Box controls = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    private Gtk.Label note = status_line ();
    private Gtk.Button refresh = new Gtk.Button.with_label ("Refresh");

    public AudioControls (bool output) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
        kind = output ? "sink" : "source";
        heading = output ? "Output" : "Microphone";
        append (controls);
        append (note);
        refresh.halign = Gtk.Align.START;
        refresh.clicked.connect (() => load_devices.begin ());
        append (refresh);
        load_devices.begin ();
    }

    private async string pactl (string[] args) throws Error {
        string[] argv = {"pactl"};
        foreach (var arg in args) argv += arg;
        var p = new Subprocess.newv (argv, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
        uint timeout = Timeout.add_seconds (5, () => { p.force_exit (); return Source.REMOVE; });
        string? output, error;
        try { yield p.communicate_utf8_async (null, null, out output, out error); }
        finally { if (MainContext.default ().find_source_by_id (timeout) != null) Source.remove (timeout); }
        if (!p.get_successful ()) throw new IOError.FAILED ((error ?? "").strip () != "" ? error.strip () : "The audio service did not respond.");
        return (output ?? "").strip ();
    }

    private async void load_devices () {
        sensitive = false;
        Gtk.Widget? child;
        while ((child = controls.get_first_child ()) != null) controls.remove (child);
        note.label = "Reading audio devices…";
        try {
            if (Environment.find_program_in_path ("pactl") == null)
                throw new IOError.NOT_FOUND ("Install pactl to manage audio devices.");
            var parser = new Json.Parser ();
            parser.load_from_data (yield pactl ({"--format=json", "list", kind + "s"}));
            var devices = new GenericArray<AudioDevice> ();
            string[] labels = {};
            if (parser.get_root ().get_node_type () != Json.NodeType.ARRAY)
                throw new IOError.INVALID_DATA ("The audio service returned an unreadable device list.");
            foreach (var node in parser.get_root ().get_array ().get_elements ()) {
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
                devices.add (device);
                labels += device.description;
            }
            if (devices.length == 0) {
                note.label = "No %s devices are available.".printf (heading.down ());
            } else {
                string current = yield pactl ({"get-default-" + kind});
                build_controls (devices, labels, current);
                note.label = "";
            }
        } catch (Error e) { note.label = e.message; }
        sensitive = true;
    }

    private void build_controls (GenericArray<AudioDevice> devices, string[] labels, string current) {
        var picker = choice (labels);
        picker.update_property (Gtk.AccessibleProperty.LABEL, heading + " device", -1);
        picker.selected = Gtk.INVALID_LIST_POSITION;
        for (int i = 0; i < devices.length; i++) if (devices[i].id == current) picker.selected = i;
        controls.append (picker);
        var level = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 150, 1);
        level.update_property (Gtk.AccessibleProperty.LABEL, heading + " volume", -1);
        level.hexpand = true;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.append (level);
        var percent_label = new Gtk.Label ("");
        percent_label.width_chars = 5;
        row.append (percent_label);
        controls.append (row);
        var mute = new Gtk.CheckButton.with_label (kind == "sink" ? "Mute output" : "Mute microphone");
        controls.append (mute);
        var apply = new Gtk.Button.with_label ("Apply");
        apply.halign = Gtk.Align.START;
        controls.append (apply);
        void update () {
            bool found = picker.selected < devices.length;
            level.sensitive = mute.sensitive = found;
            apply.sensitive = found && (devices[picker.selected].id != current ||
                (int)level.get_value () != devices[picker.selected].volume.clamp (0, 150) ||
                mute.active != devices[picker.selected].muted);
            percent_label.label = "%d%%".printf ((int)level.get_value ());
        }
        void select () {
            if (picker.selected < devices.length) {
                level.set_value (devices[picker.selected].volume);
                mute.active = devices[picker.selected].muted;
            }
            update ();
        }
        select ();
        picker.notify["selected"].connect (() => select ());
        level.value_changed.connect (() => update ());
        mute.toggled.connect (() => update ());
        apply.clicked.connect (() => save.begin (devices[picker.selected], current, (int)level.get_value (), mute.active));
    }

    private async void save (AudioDevice device, string current, int volume, bool muted) {
        sensitive = false;
        string? failure = null;
        try {
            if (volume != device.volume.clamp (0, 150))
                yield pactl ({"set-" + kind + "-volume", device.id, "%d%%".printf (volume)});
            if (muted != device.muted)
                yield pactl ({"set-" + kind + "-mute", device.id, muted ? "1" : "0"});
            if (device.id != current) yield pactl ({"set-default-" + kind, device.id});
        } catch (Error e) { failure = e.message; }
        yield load_devices ();
        if (failure != null) note.label = "Couldn’t apply all changes. " + failure;
    }
}
}
