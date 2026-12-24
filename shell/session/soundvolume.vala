// SPDX-License-Identifier: GPL-3.0-or-later
// The default output's volume, for the taskbar and the volume sign. `pactl subscribe` waits for the sound server to say
// that something changed, and only then is the volume read: asking every few seconds kept the processor and the sound
// server awake on an idle computer.
namespace Session {

public class SoundVolume : Object {
    // tried again when the sound server went: soon, then less and less often
    private const uint RETRY_FIRST = 2;
    private const uint RETRY_MOST = 64;
    private uint retry = RETRY_FIRST;
    private uint soon = 0;
    private bool watching = false;

    /// 0-100, or -1 when pactl can't say.
    public int level { get; private set; default = -1; }
    public bool muted { get; private set; default = false; }

    public signal void changed ();

    /// Whether a line of `pactl subscribe` may mean another volume: an output's, or another default output. (Reading
    /// the volume makes lines about clients, which must not count.)
    public static bool concerns (string line) {
        return line.contains (" on sink #") || line.contains (" on server #");
    }

    /// Follows it from now on.
    public void watch () {
        if (watching) return;
        watching = true;
        follow.begin ();
    }

    private async void follow () {
        try {
            var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            launcher.setenv ("LC_ALL", "C", true);       // its lines are translated
            // setpriv: it goes when the desktop does, also when that crashed
            var p = launcher.spawnv ({ "setpriv", "--pdeathsig", "TERM", "pactl", "subscribe" });
            var lines = new DataInputStream (p.get_stdout_pipe ());
            yield read ();
            string? line;
            while ((line = yield lines.read_line_async ()) != null) {
                retry = RETRY_FIRST;
                if (concerns (line)) later ();
            }
            yield p.wait_async ();
        } catch (Error e) { debug ("the volume isn't followed: %s", e.message); }
        yield read ();
        Timeout.add_seconds (retry, () => { follow.begin (); return Source.REMOVE; });
        retry = uint.min (retry * 2, RETRY_MOST);
    }

    // a slider dragged makes many lines
    private void later () {
        if (soon == 0) soon = Timeout.add (100, () => { soon = 0; read.begin (); return Source.REMOVE; });
    }

    private async string ask (string what) throws Error {
        var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        launcher.setenv ("LC_ALL", "C", true);
        string? text;
        yield launcher.spawnv ({ "pactl", what, "@DEFAULT_SINK@" }).communicate_utf8_async (null, null, out text, null);
        return text ?? "";
    }

    public async void read () {
        int now = -1;
        bool off = false;
        try {
            now = Status.parse_volume (yield ask ("get-sink-volume"));
            off = Status.parse_mute (yield ask ("get-sink-mute"));
        } catch (Error e) { now = -1; }
        if (now == level && off == muted) return;
        level = now;
        muted = off;
        changed ();
    }
}

}
