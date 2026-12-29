// SPDX-License-Identifier: GPL-3.0-or-later
// What happens when nobody uses the computer (Settings → Power), as the C# shell's IdleManager did inside redstar-comp:
// the compositor counts the time without input ("idle-timeout", in seconds) and says "idle-start"; the screen locks if
// asked, turns off ("dpms off": back at the first input), and later the computer sleeps. Programs that play video keep
// it awake through Wayland's idle-inhibit, which redstar-comp honours itself. Other players use org.freedesktop.ScreenSaver.
namespace Session {

// Watch each requesting connection so a crashed player cannot leave the screen awake.
[DBus (name = "org.freedesktop.ScreenSaver")]
internal class ScreenSaver : Object {
    private IdleTimer timer;
    private DBusConnection bus;
    private HashTable<uint, string> holds = new HashTable<uint, string> (direct_hash, direct_equal);

    internal ScreenSaver (IdleTimer timer, DBusConnection bus) {
        this.timer = timer;
        this.bus = bus;
    }

    public uint inhibit (string application, string reason, BusName sender) throws DBusError, IOError {
        uint cookie = 0;
        cookie = Bus.watch_name_on_connection (bus, sender, BusNameWatcherFlags.NONE, null,
            () => release (cookie));
        holds.insert (cookie, sender);
        if (holds.size () == 1) timer.send ("inhibit\t1");
        return cookie;
    }

    [DBus (name = "UnInhibit")]
    public void uninhibit (uint cookie, BusName sender) throws DBusError, IOError {
        if (holds.lookup (cookie) != sender) throw new DBusError.INVALID_ARGS ("Unknown inhibitor");
        release (cookie);
    }

    private void release (uint cookie) {
        if (!holds.remove (cookie)) return;
        Bus.unwatch_name (cookie);
        if (holds.size () == 0) timer.send ("inhibit\t0");
    }

    public void lock () throws DBusError, IOError { timer.lock_screen (); }
}

public class IdleTimer : Object {
    private Settings settings;
    private bool idle = false;
    private uint sleep_timer = 0;

    /// A line for redstar-comp.
    public signal void send (string line);
    public signal void lock_screen ();
    public signal void suspend ();

    public IdleTimer (Settings settings) { this.settings = settings; }

    public void serve_players (DBusConnection bus) {
        var service = new ScreenSaver (this, bus);
        try {
            bus.register_object ("/org/freedesktop/ScreenSaver", service);
            bus.register_object ("/ScreenSaver", service);
            Bus.own_name_on_connection (bus, "org.freedesktop.ScreenSaver", BusNameOwnerFlags.NONE, null, null);
        } catch (IOError e) { warning ("ScreenSaver: %s", e.message); }
    }

    /// Seconds without input before the first step (screen off, or sleep when the screen stays on); 0: never.
    public static int first_step_seconds (int screen_off, int sleep) {
        int m = 0;
        foreach (var x in new int[] { screen_off, sleep }) if (x > 0 && (m == 0 || x < m)) m = x;
        return m * 60;
    }

    /// After a change in Settings (and at the start).
    public void apply () {
        send ("idle-timeout\t%d".printf (first_step_seconds (settings.get_int ("ScreenOffMinutes", 10),
                                                              settings.get_int ("SleepMinutes", 0))));
    }

    public void changed (bool now_idle) {
        if (!now_idle) {
            idle = false;
            if (sleep_timer != 0) { Source.remove (sleep_timer); sleep_timer = 0; }
            return;
        }
        if (idle) return;
        idle = true;
        int off = settings.get_int ("ScreenOffMinutes", 10), sleep = settings.get_int ("SleepMinutes", 0);
        if (off > 0 && (sleep == 0 || off <= sleep)) {
            if (settings.get_bool ("LockOnScreenOff", true)) lock_screen ();
            send ("dpms\toff");
            if (sleep > off) {
                if (sleep_timer != 0) Source.remove (sleep_timer);
                sleep_timer = Timeout.add_seconds ((uint) (sleep - off) * 60, () => {
                    sleep_timer = 0;
                    if (idle) suspend ();
                    return Source.REMOVE;
                });
            }
        } else if (sleep > 0) suspend ();
    }
}

}
