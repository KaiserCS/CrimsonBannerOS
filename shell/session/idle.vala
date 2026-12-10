// SPDX-License-Identifier: GPL-3.0-or-later
// What happens when nobody uses the computer (Settings → Power), as the C# shell's IdleManager did inside redstar-comp:
// the compositor counts the time without input ("idle-timeout", in seconds) and says "idle-start"; the screen locks if
// asked, turns off ("dpms off": back at the first input), and later the computer sleeps. Programs that play video keep
// it awake through Wayland's idle-inhibit, which redstar-comp honours itself. Not yet here: answering
// org.freedesktop.ScreenSaver for X11 programs.
namespace Session {

public class IdleTimer : Object {
    private Settings settings;
    private bool idle = false;
    private uint sleep_timer = 0;

    /// A line for redstar-comp.
    public signal void send (string line);
    public signal void lock_screen ();
    public signal void suspend ();

    public IdleTimer (Settings settings) { this.settings = settings; }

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
