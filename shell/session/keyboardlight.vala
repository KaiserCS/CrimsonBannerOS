// SPDX-License-Identifier: GPL-3.0-or-later
// The keyboard's own light, stepped by its keys through UPower on the system bus. Settings → Power & battery has the
// slider (utilities/src/settings-power.vala).
namespace Session {

public class KeyboardLight : Object {
    public const string SERVICE = "org.freedesktop.UPower";
    public const string PATH = "/org/freedesktop/UPower/KbdBacklight";
    public const string IFACE = "org.freedesktop.UPower.KbdBacklight";
    private DBusConnection? bus;
    private int wanted = 0;
    private bool busy = false;

    /// The light's new level after a key, in percent.
    public signal void changed (int percent);

    /// bus: the system bus when null (a test gives its own).
    public KeyboardLight (DBusConnection? bus = null) { this.bus = bus; }

    /// A tenth of the range at a time, or one level where the keyboard has fewer than ten.
    public static int next_level (int level, int limit, int steps) {
        return (level + steps * int.max (1, (limit + 5) / 10)).clamp (0, limit);
    }

    /// Brighter (positive) or dimmer. Keys pressed while UPower answers add up, so none is lost.
    public void step (int steps) {
        wanted += steps;
        if (!busy) apply.begin ();
    }

    private async int read (string method) throws Error {
        var result = yield bus.call (SERVICE, PATH, IFACE, method, null, new VariantType ("(i)"), DBusCallFlags.NONE, 2000);
        return result.get_child_value (0).get_int32 ();
    }

    private async void apply () {
        busy = true;
        try {
            if (bus == null) bus = yield Bus.get (BusType.SYSTEM);
            while (wanted != 0) {
                int limit = yield read ("GetMaxBrightness");
                if (limit <= 0) break;
                int level = yield read ("GetBrightness");
                int steps = wanted;
                wanted = 0;
                int next = next_level (level, limit, steps);
                if (next != level)
                    yield bus.call (SERVICE, PATH, IFACE, "SetBrightness", new Variant ("(i)", next), null, DBusCallFlags.NONE, 2000);
                changed ((int) (100.0 * next / limit + 0.5));
            }
        } catch (Error e) { message ("keyboard light: %s", e.message); }
        wanted = 0;
        busy = false;
    }
}

}
