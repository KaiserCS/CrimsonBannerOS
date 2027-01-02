// SPDX-License-Identifier: GPL-3.0-or-later
// The default output's volume, for the taskbar and the level sign: read when crimson-core says that something changed.
namespace Session {

public class SoundVolume : Object {
    private Crimson.Core.Sound sound;
    private Crimson.Core.SoundWatch? watcher;
    private Cancellable? reading;

    /// TOOL: the tests' stand-in.
    public SoundVolume (string tool = "pactl") {
        sound = new Crimson.Core.Sound (tool);
    }

    /// The level (100 is full), or -1 when the sound server can't say.
    public int level { get; private set; default = -1; }
    public bool muted { get; private set; default = false; }

    public signal void changed ();

    /// Follows it from now on.
    public void watch () {
        if (watcher != null) return;
        watcher = sound.watch (Crimson.Core.SoundKind.OUTPUT);
        watcher.changed.connect (() => read.begin ());
        watcher.start ();
    }

    /// Louder or quieter by DELTA, or 0 to mute or unmute, then read.
    public async void step (int delta) {
        try {
            if (delta == 0) yield sound.toggle_muted (); else yield sound.step (delta);
        } catch (Error e) { warning ("the volume couldn't be changed"); }
        yield read ();
    }

    public async void read () {
        // A newer device event supersedes the query for the previous output.
        if (reading != null) reading.cancel ();
        var current = new Cancellable ();
        reading = current;
        int now = -1;
        bool off = false;
        try {
            var found = yield sound.level (Crimson.Core.SoundKind.OUTPUT, "", current);
            now = found.percent;
            off = found.muted;
        } catch (Error e) { }        // -1 says so
        if (current.is_cancelled ()) return;
        reading = null;
        if (now == level && off == muted) return;
        level = now;
        muted = off;
        changed ();
    }
}

}
