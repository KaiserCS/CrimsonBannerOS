// SPDX-License-Identifier: GPL-3.0-or-later
// What has to be set before redstar-comp starts (the C# shell's Program.cs's ApplyEarlyAccessibility and
// Services/InputIsolation.cs's RunInRedStarComp): the scale, the pointer, the keyboard layouts, window shadows, fades,
// and how programs inside pick their display. `crimson-shell --session` sets these and becomes
// `redstar-comp -- crimson-shell`. And the keyboard's layouts (RegionSettings.cs): what XKB is told, at sign-in and
// at once when Settings changes them.
namespace Session {

namespace Keyboard {
    /// The XKB names of the chosen layouts ("de:nodeadkeys" → layout "de", variant "nodeadkeys"), comma-separated,
    /// and the options (switching between layouts, Compose, Caps Lock).
    public void xkb (Settings s, out string layouts, out string variants, out string options) {
        string[] codes = {}, vars = {}, opts = {};
        bool any_variant = false;
        foreach (var item in s.get_strv ("KeyboardLayouts")) {
            var i = item.index_of (":");
            var code = i < 0 ? item : item[0:i];
            var variant = i < 0 ? "" : item[i + 1:item.length];
            if (code == "") continue;
            codes += code;
            vars += variant;
            if (variant != "") any_variant = true;
        }
        var sw = s.get_string ("KeyboardSwitch");
        var compose = s.get_string ("KeyboardCompose");
        var caps = s.get_string ("KeyboardCapsLock");
        if (codes.length > 1 && sw != "") opts += sw;
        if (compose != "") opts += compose;
        if (caps != "") opts += caps;
        layouts = string.joinv (",", codes);
        variants = any_variant ? string.joinv (",", vars) : "";
        options = string.joinv (",", opts);
    }

    /// redstar-comp's line for them, or null when no layout is chosen (the system's own stays).
    public string? comp_line (Settings s) {
        string l, v, o;
        xkb (s, out l, out v, out o);
        if (l == "") return null;
        return "keymap\t%s\t%s\t%s".printf (l, v, o);
    }

    public class Layout : Object {
        public string code;
        public string name;
        public string[] variants = {};
        public string[] variant_names = {};
    }

    /// The layouts XKB offers, from its rules list (evdev.lst), sorted by name.
    public Layout[] layouts (string? lst = null) {
        string? path = lst;
        if (path == null) foreach (var p in new string[] { "/usr/share/X11/xkb/rules/evdev.lst", "/usr/share/X11/xkb/rules/base.lst" })
            if (path == null && FileUtils.test (p, FileTest.EXISTS)) path = p;
        var found = new GenericArray<Layout> ();
        if (path == null) return found.data;
        string text;
        try { FileUtils.get_contents (path, out text); } catch (Error e) { return found.data; }
        var by_code = new HashTable<string, Layout> (str_hash, str_equal);
        string section = "";
        foreach (var raw in text.split ("\n")) {
            var line = raw.strip ();
            if (line.has_prefix ("!")) { section = line.substring (1).strip (); continue; }
            if (line == "") continue;
            int sp = 0;
            while (sp < line.length && line[sp] != ' ' && line[sp] != '\t') sp++;
            if (sp >= line.length) continue;
            var key = line[0:sp];
            var rest = line.substring (sp).strip ();
            if (section == "layout") {
                var l = new Layout ();
                l.code = key;
                l.name = rest;
                by_code.insert (key, l);
                found.add (l);
            } else if (section == "variant") {
                var colon = rest.index_of (":");
                if (colon < 0) continue;
                var l = by_code.lookup (rest[0:colon].strip ());
                if (l == null) continue;
                var vs = l.variants; vs += key; l.variants = vs;
                var ns = l.variant_names; ns += rest.substring (colon + 1).strip (); l.variant_names = ns;
            }
        }
        found.sort ((a, b) => a.name.casefold ().collate (b.name.casefold ()));
        return found.data;
    }

    /// The layouts chosen in Settings, in order, each once: ones already chosen are kept even if XKB no longer lists
    /// them, a new one must be offered.
    public void set_layouts (Settings s, string[] values, Layout[] all) throws Error {
        var current = s.get_strv ("KeyboardLayouts");
        string[] list = {};
        foreach (var v in values) {
            if (v == "" || v in list) continue;
            if (!(v in current) && !offered (all, v)) throw new IOError.INVALID_ARGUMENT ("The selected keyboard layout is unavailable");
            list += v;
        }
        s.set_strv ("KeyboardLayouts", list);
    }

    /// Is "code" or "code:variant" one XKB offers?
    public bool offered (Layout[] all, string value) {
        var i = value.index_of (":");
        var code = i < 0 ? value : value[0:i];
        var variant = i < 0 ? "" : value[i + 1:value.length];
        foreach (var l in all) {
            if (l.code != code) continue;
            if (variant == "") return true;
            foreach (var v in l.variants) if (v == variant) return true;
        }
        return false;
    }
}

namespace SessionEnv {
    /// What redstar-comp and every program in the session start with (null: unset).
    public HashTable<string, string?> build (Settings s) {
        var env = new HashTable<string, string?> (str_hash, str_equal);
        env.insert ("XDG_CURRENT_DESKTOP", "RedStar");
        env.insert ("XDG_SESSION_DESKTOP", "crimson-banner");
        env.insert ("REDSTAR_SESSION", "1");
        env.insert ("REDSTAR_COMPOSITOR_RUNNING", "redstar-comp");
        // the scale (Settings → Display), for redstar-comp's screens and the programs that read it
        var scale = s.get_double ("UiScale", 1);
        if (scale > 1.01 && scale <= 3) env.insert ("REDSTAR_UI_SCALE", number (scale));
        // the pointer
        int size = s.get_int ("CursorSize", 24);
        if (size < 12 || size > 256) size = 24;
        if (s.get_bool ("LargeCursor", false)) size = int.max (48, size);
        env.insert ("XCURSOR_SIZE", size.to_string ());
        var theme = s.get_string ("CursorTheme");
        if (theme != "") env.insert ("XCURSOR_THEME", theme);
        // the keyboard
        string l, v, o;
        Keyboard.xkb (s, out l, out v, out o);
        if (l != "") {
            env.insert ("XKB_DEFAULT_LAYOUT", l);
            env.insert ("XKB_DEFAULT_VARIANT", v != "" ? v : null);
            env.insert ("XKB_DEFAULT_OPTIONS", o != "" ? o : null);
        }
        // window shadows, fades, pointer tracing (Diagnostics)
        env.insert ("REDSTAR_SHADOWS", s.get_bool ("WindowShadows", true) ? "1" : "0");
        env.insert ("REDSTAR_REDUCE_MOTION", s.get_bool ("ReduceMotion", false) ? "1" : "0");
        if (s.get_bool ("TracePointer", false)) env.insert ("REDSTAR_COMP_TRACE_POINTER", "1");
        // programs as Wayland programs (screen sharing needs it), or all through Xwayland
        if (s.get_bool ("WaylandApps", true)) {
            env.insert ("XDG_SESSION_TYPE", "wayland");
            env.insert ("GDK_BACKEND", null);
            env.insert ("QT_QPA_PLATFORM", null);
            env.insert ("SDL_VIDEODRIVER", null);
            env.insert ("ELECTRON_OZONE_PLATFORM_HINT", "auto");
        } else {
            env.insert ("GDK_BACKEND", "x11");
            env.insert ("QT_QPA_PLATFORM", "xcb");
            env.insert ("SDL_VIDEODRIVER", "x11");
            env.insert ("ELECTRON_OZONE_PLATFORM_HINT", "x11");
        }
        // Qt programs' look, when Crimson Banner styles other programs
        if (s.get_bool ("StyleOtherApps", true)) {
            var qt = s.get_string ("QtStyle");
            if (qt == "gtk") env.insert ("QT_QPA_PLATFORMTHEME", "gtk3");
            else if (qt == "qt6ct" && Environment.find_program_in_path ("qt6ct") != null) env.insert ("QT_QPA_PLATFORMTHEME", "qt6ct");
        }
        return env;
    }

    /// Running on another desktop (nested): not the session (no autostart, no idle sleep, Shut down closes only it),
    /// and what that desktop's display was, for redstar-comp's window and for Restart.
    public void nest (HashTable<string, string?> env, string? host_display, string? host_wayland) {
        env.insert ("REDSTAR_SESSION", null);
        env.remove ("XDG_SESSION_DESKTOP");
        env.insert ("REDSTAR_NESTED", "1");
        env.insert ("REDSTAR_NESTED_MODE", "redstar-comp");
        env.insert ("REDSTAR_HOST_DISPLAY", host_display);
        env.insert ("REDSTAR_HOST_WAYLAND_DISPLAY", host_wayland);
    }

    /// Started on another desktop (a display, but not redstar-comp's), with redstar-comp installed: run nested.
    public bool should_nest () {
        if (Environment.get_variable ("REDSTAR_COMP_SOCKET") != null) return false;
        if (Environment.get_variable ("DISPLAY") == null && Environment.get_variable ("WAYLAND_DISPLAY") == null) return false;
        return Environment.find_program_in_path ("redstar-comp") != null;
    }

    private string number (double d) {
        var t = "%.2f".printf (d).replace (",", ".");
        while (t.has_suffix ("0")) t = t[0:t.length - 1];
        if (t.has_suffix (".")) t = t[0:t.length - 1];
        return t;
    }

    /// Puts them in this process's environment (for redstar-comp and what it starts).
    public void apply (HashTable<string, string?> env) {
        env.foreach ((k, v) => {
            if (v == null) Environment.unset_variable (k);
            else Environment.set_variable (k, v, true);
        });
    }
}

}
