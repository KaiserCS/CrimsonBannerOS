// SPDX-License-Identifier: GPL-3.0-or-later
// Shared by Models and the taskbar. The shell can be our own process, so always call it asynchronously.
namespace Models.Assistant {
    private const string SHELL_NAME = "org.redstaros.Shell";

    private async Variant shell_call (string method, Variant? args, string result, Cancellable cancel) throws Error {
        var bus = yield Bus.get (BusType.SESSION, cancel);
        return yield bus.call (SHELL_NAME, "/org/redstaros/Shell", SHELL_NAME, method, args,
            new VariantType (result), DBusCallFlags.NO_AUTO_START, 3000, cancel);
    }

    private async string setting (string key, string value, string reply, Cancellable cancel) throws Error {
        yield shell_call ("SetSetting", new Variant ("(ss)", key, value), "()", cancel);
        return reply;
    }

    /// Whether the desktop listens for the wake word, with Models closed too (shell/src/wake.vala); null when it can't.
    public async bool? desktop_listens () {
        try {
            var all = (yield shell_call ("GetSettings", null, "(a{ss})", new Cancellable ())).get_child_value (0);
            string value;
            if (all.lookup ("VoiceWakeWord", "s", out value)) return value == "true";
        } catch (Error e) { }
        return null;
    }

    public async bool set_desktop_listens (bool on) {
        try {
            yield shell_call ("SetSetting", new Variant ("(ss)", "VoiceWakeWord", on.to_string ()), "()", new Cancellable ());
            return true;
        } catch (Error e) { return false; }
    }

    private async string status_reply (string key, Cancellable cancel) throws Error {
        var state = (yield shell_call ("PanelState", null, "(a{ss})", cancel)).get_child_value (0);
        string value;
        if (!state.lookup (key, "s", out value) || value == "") {
            if (key == "battery") return "No battery level is available.";
            return "The desktop couldn’t report that status.";
        }
        switch (key) {
        case "battery":
            string charging;
            bool on_power = state.lookup ("charging", "s", out charging) && charging == "true";
            return "Battery at %s%%%s.".printf (value, on_power ? ", plugged in" : "");
        case "network": return value == "Not connected" ? "No network connection." : "Network connection: %s.".printf (value);
        case "unread": return value == "1" ? "One unread notification." : "%s unread notifications.".printf (value);
        case "dnd": return value == "true" ? "Do Not Disturb is on." : "Do Not Disturb is off.";
        default: return "Night Light is " + (value == "true" ? "on." : "off.");
        }
    }

    // Pass only fixed actions and validated percentages to the desktop's audio tool.
    private async string pactl (string action, string? value, Cancellable cancel) throws Error {
        cancel.set_error_if_cancelled ();
        string[] argv = { "pactl", action, "@DEFAULT_SINK@" };
        if (value != null) argv += value;
        var child = new Subprocess.newv (argv, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        uint timer = 0;
        timer = Timeout.add_seconds (3, () => {
            timer = 0;
            child.force_exit ();
            return Source.REMOVE;
        });
        try {
            string output;
            yield child.communicate_utf8_async (null, cancel, out output, null);
            if (!child.get_successful ()) throw new IOError.FAILED ("Audio request failed.");
            return output;
        } catch (Error e) {
            if (cancel.is_cancelled ()) child.force_exit ();
            throw e;
        } finally {
            if (timer != 0) Source.remove (timer);
        }
    }

    private async string sound (string action, Cancellable cancel, int level = 0) {
        if (Environment.find_program_in_path ("pactl") == null) return "Install libpulse to control sound with pactl.";
        try {
            if (action == "mute" || action == "unmute") {
                yield pactl ("set-sink-mute", action == "mute" ? "1" : "0", cancel);
                return action == "mute" ? "Sound muted." : "Sound unmuted.";
            }
            if (action != "set") {
                var output = yield pactl ("get-sink-volume", null, cancel);
                MatchInfo match;
                if (!/([0-9]+)%/.match (output, 0, out match)) return "Couldn’t read the current volume.";
                level = int.parse (match.fetch (1));
                if (action == "read") return "Volume is %d%%.".printf (level);
                if (action == "up" && level >= 100) return "Volume is already at or above 100%.";
                // a level already above 100% comes down a step at a time too
                level = action == "up" ? int.min (100, level + 5) : int.max (0, level - 5);
            }
            yield pactl ("set-sink-volume", "%d%%".printf (level), cancel);
            return "Volume set to %d%%.".printf (level);
        } catch (Error e) { return "Couldn’t access the volume. Check your sound output in Settings."; }
    }

    private string? settings_page (string text) {
        switch (text) {
        case "open sound settings": case "open audio settings": return "Sound";
        case "open display settings": case "open displays settings": return "Displays";
        case "open network settings": case "open wi-fi settings": case "open wifi settings": return "Wi-Fi & Network";
        case "open bluetooth settings": return "Bluetooth";
        case "open accessibility settings": return "Accessibility";
        case "open appearance settings": return "Appearance";
        case "open power settings": case "open battery settings": return "Power & battery";
        case "open keyboard settings": return "Region & keyboard";
        case "open mouse settings": return "Mouse";
        case "open update settings": return "Software Updates";
        default: return null;
        }
    }

    // The same request however it's phrased: "Turn the Night Light on" is "turn on night light". Words are only dropped or
    // moved, never guessed, and the whole request still has to match.
    private string canonical (string words) {
        string[] kept = {};
        foreach (var word in command_text (words).split (" ")) if (!(word in new string[] { "", "the", "my" })) kept += word;
        if (kept.length > 2 && kept[0] == "turn" && (kept[kept.length - 1] in new string[] { "on", "off", "up", "down" })) {
            var way = kept[kept.length - 1];
            return "turn " + way + " " + string.joinv (" ", kept[1:kept.length - 1]);
        }
        return string.joinv (" ", kept);
    }

    // Only match a complete request. Never pass a transcript to a shell, a D-Bus method name or a setting key.
    public async string? system_reply (string words, Cancellable cancel) {
        var text = canonical (words);
        var page = settings_page (text);
        if (page != null) {
            try {
                new Subprocess.newv ({ "crimson-settings", "crimson-settings:" + Uri.escape_string (page, null, true) },
                    SubprocessFlags.NONE);
                return "Opening Settings for %s.".printf (page);
            } catch (Error e) { return "Couldn’t open System Settings. Check that it’s installed."; }
        }
        if (text.has_prefix ("set volume to ") || text.has_prefix ("set volume at ")) {
            MatchInfo match;
            if (!/^set volume (to|at) (100|[0-9]{1,2})( ?%| percent)?$/.match (text, 0, out match))
                return "Use a volume from 0 to 100 percent, like “Set volume to 40 percent”.";
            return yield sound ("set", cancel, int.parse (match.fetch (2)));
        }
        try {
            switch (text) {
            case "what can you control": case "show system commands": case "what can you do":
                return "Try “Read the headlines” or “Any weather alerts?”. Ask about battery level, network status or unread notifications. Try “Set volume to 40 percent”, "
                    + "“Volume up”, “Mute sound”, “Unmute sound”, “Open display settings”, “Switch to dark mode”, “Turn on Night Light”, "
                    + "“Turn off Do Not Disturb”, “Show Task View” or “Lock my screen”.";
            case "volume up": case "turn up volume": case "increase volume":
                return yield sound ("up", cancel);
            case "volume down": case "turn down volume": case "decrease volume":
                return yield sound ("down", cancel);
            case "volume level": case "what's volume": case "what is volume":
                return yield sound ("read", cancel);
            case "mute": case "mute sound": case "mute audio": case "mute volume":
                return yield sound ("mute", cancel);
            case "unmute": case "unmute sound": case "unmute audio": case "unmute volume":
                return yield sound ("unmute", cancel);
            case "battery level": case "battery status": case "what's battery level": case "what is battery level":
            case "how much battery do i have left": case "how much battery is left":
                return yield status_reply ("battery", cancel);
            case "what is network status": case "network status": case "what's network status": case "am i connected to wi-fi": case "am i connected":
                return yield status_reply ("network", cancel);
            case "how many notifications do i have": case "how many unread notifications do i have": case "unread notifications": case "do i have any notifications":
                return yield status_reply ("unread", cancel);
            case "is do not disturb on": return yield status_reply ("dnd", cancel);
            case "is night light on": return yield status_reply ("nightlight", cancel);
            case "switch to dark mode": case "enable dark mode": case "turn on dark mode":
                return yield setting ("Theme", "Dark", "Switched to dark mode.", cancel);
            case "switch to light mode": case "enable light mode": case "turn off dark mode":
                return yield setting ("Theme", "Light", "Switched to light mode.", cancel);
            case "turn on night light": case "enable night light":
                return yield setting ("NightLight", "true", "Night Light enabled.", cancel);
            case "turn off night light": case "disable night light":
                return yield setting ("NightLight", "false", "Night Light disabled.", cancel);
            case "turn on do not disturb": case "enable do not disturb":
                return yield setting ("DoNotDisturb", "true", "Do Not Disturb is on.", cancel);
            case "turn off do not disturb": case "disable do not disturb":
                return yield setting ("DoNotDisturb", "false", "Do Not Disturb is off.", cancel);
            case "show task view": case "open task view":
                yield shell_call ("ShowTaskView", null, "()", cancel);
                return "Task View requested.";
            case "lock screen": case "lock computer":
                yield shell_call ("LockScreen", null, "()", cancel);
                return "Screen lock requested.";
            default: return null;
            }
        } catch (Error e) {
            return "Couldn’t complete that request. Check that the Crimson Banner OS desktop is running.";
        }
    }
}
