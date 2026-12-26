// SPDX-License-Identifier: GPL-3.0-or-later
// Programs' long work, for their taskbar buttons (DESIGN.md, "Taskbar buttons"): what they say of it on the session bus
// as com.canonical.Unity.LauncherEntry (crimson-gtk/taskprogress.vala sends ours). Only heard, never asked for.
namespace Session {

public enum WorkState { UNDER_WAY, UNKNOWN, PAUSED, FAILED }

/// One program's work, as one of its processes tells it.
public class Work : Object {
    public string program;          // its .desktop file's name, without ".desktop"
    public string sender;
    public WorkState state = WorkState.UNDER_WAY;
    public double fraction = 0;
    public string said = "";
    public bool visible = false;
    public int64 since = 0;

    /// In words: its own, else how far it has got.
    public string words { owned get {
        if (said != "") return said;
        return state == WorkState.UNKNOWN ? "Working" : "%d%%".printf ((int) (fraction * 100));
    } }
}

public class TaskWork : Object {
    private const string INTERFACE = "com.canonical.Unity.LauncherEntry";
    /// How long work goes on before it shows, in milliseconds: what's over sooner would only flicker.
    public const int WAIT = 2000;
    /// The most told of at once, whatever is sent.
    private const int MOST = 64;
    private const int LONGEST = 120;
    private GenericArray<Work> all = new GenericArray<Work> ();
    private DBusConnection? bus;
    private uint later = 0;

    public signal void changed ();

    public async void watch () {
        if (bus != null) return;
        try { bus = yield Bus.get (BusType.SESSION); }
        catch (Error e) { return; }
        bus.signal_subscribe (null, INTERFACE, "Update", null, null, DBusSignalFlags.NONE, (c, sender, path, iface, name, args) => {
            if (sender == null || !args.is_of_type (new VariantType ("(sa{sv})"))) return;
            heard (sender, args.get_child_value (0).get_string (), args.get_child_value (1), get_monotonic_time ());
        });
        // a program that ended, or fell over, has no work left
        bus.signal_subscribe ("org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged", "/org/freedesktop/DBus", null,
                              DBusSignalFlags.NONE, (c, sender, path, iface, name, args) => {
            string who, before, after;
            args.get ("(sss)", out who, out before, out after);
            if (after == "") gone (who);
        });
    }

    /// One message. It carries only what changed, so the rest stays as it was.
    public void heard (string sender, string uri, Variant properties, int64 now) {
        if (!uri.has_prefix ("application://") || !uri.has_suffix (".desktop")) return;
        var program = uri.substring (14, uri.length - 14 - 8);
        Work? w = null;
        foreach (var x in all) if (x.sender == sender && x.program == program) w = x;
        bool visible = false;
        bool says = properties.lookup ("progress-visible", "b", out visible);
        if (w == null) {
            if (all.length >= MOST || !says && properties.lookup_value ("progress", VariantType.DOUBLE) == null) return;
            w = new Work ();
            w.sender = sender;
            w.program = program;
            all.add (w);
        }
        double fraction;
        if (properties.lookup ("progress", "d", out fraction) && fraction.is_finite ()) w.fraction = fraction.clamp (0, 1);
        string text;
        if (properties.lookup ("crimson-state", "s", out text))
            w.state = text == "paused" ? WorkState.PAUSED : text == "failed" ? WorkState.FAILED : text == "unknown" ? WorkState.UNKNOWN : WorkState.UNDER_WAY;
        if (properties.lookup ("crimson-words", "s", out text)) {
            text = text.replace ("\n", " ");
            w.said = text.char_count () > LONGEST ? text.substring (0, text.index_of_nth_char (LONGEST)) + "…" : text;
        }
        if (says) {
            if (visible && !w.visible) w.since = now;
            w.visible = visible;
            if (!visible) all.remove (w);
        }
        if (w.visible && now - w.since < WAIT * 1000 && later == 0)
            later = Timeout.add (WAIT + 20, () => { later = 0; changed (); return Source.REMOVE; });
        changed ();
    }

    public void gone (string sender) {
        bool any = false;
        for (int i = all.length - 1; i >= 0; i--) if (all[i].sender == sender) { all.remove_index (i); any = true; }
        if (any) changed ();
    }

    /// The person is looking at the program: a failure has been seen.
    public void looked_at (string program) {
        bool any = false;
        for (int i = all.length - 1; i >= 0; i--)
            if (all[i].program == program && all[i].state == WorkState.FAILED) { all.remove_index (i); any = true; }
        if (any) changed ();
    }

    /// What a program's button shows, or null: the one with the most left to do. One that waits for the person comes first.
    public Work? of (string program, int64 now) {
        Work? best = null;
        foreach (var w in all) {
            if (w.program != program || !w.visible) continue;
            if (w.state != WorkState.FAILED && now - w.since < WAIT * 1000) continue;
            if (best == null || rank (w) > rank (best) || rank (w) == rank (best) && w.fraction < best.fraction) best = w;
        }
        return best;
    }
    private static int rank (Work w) {
        switch (w.state) {
        case WorkState.FAILED: return 3;
        case WorkState.PAUSED: return 2;
        case WorkState.UNDER_WAY: return 1;
        default: return 0;
        }
    }
}

/// The strongest colour in an icon's picture, for the light under its button. `pixels` is premultiplied BGRA, as Cairo's
/// ARGB32 is on little-endian machines. False when it has none: greys, black and white don't count, nor does a speck.
public bool strongest_colour (uint8[] pixels, int width, int height, int stride, out double red, out double green, out double blue) {
    red = green = blue = 1;
    const int HUES = 24;
    double[] weight = new double[HUES];
    double[] r = new double[HUES], g = new double[HUES], b = new double[HUES];
    double solid = 0;
    for (int y = 0; y < height; y++)
        for (int x = 0; x < width; x++) {
            int i = y * stride + x * 4;
            double a = pixels[i + 3] / 255.0;
            if (a < 0.5) continue;
            solid += a;
            double pr = double.min (1, pixels[i + 2] / 255.0 / a), pg = double.min (1, pixels[i + 1] / 255.0 / a), pb = double.min (1, pixels[i] / 255.0 / a);
            double most = double.max (pr, double.max (pg, pb)), least = double.min (pr, double.min (pg, pb)), spread = most - least;
            if (most < 0.25 || spread / most < 0.35) continue;
            double hue = most == pr ? (pg - pb) / spread : most == pg ? 2 + (pb - pr) / spread : 4 + (pr - pg) / spread;
            int h = ((int) Math.floor ((hue + 6) * HUES / 6 + 0.5)) % HUES;
            double k = a * spread;
            weight[h] += k;
            r[h] += pr * k; g[h] += pg * k; b[h] += pb * k;
        }
    int top = 0;
    for (int h = 1; h < HUES; h++) if (weight[h] > weight[top]) top = h;
    if (solid == 0 || weight[top] < solid * 0.01) return false;
    red = r[top] / weight[top]; green = g[top] / weight[top]; blue = b[top] / weight[top];
    // as light: the same hue at full brightness
    double full = double.max (red, double.max (green, blue));
    red /= full; green /= full; blue /= full;
    return true;
}

}
