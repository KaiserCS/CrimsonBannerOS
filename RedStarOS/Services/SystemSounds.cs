using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;

namespace RedStarOS.Services;

/// <summary>A freedesktop sound theme: its folder's name (the id GTK and GNOME use), the name it gives itself, and
/// where it is (null: only built into the shell).</summary>
public sealed record SoundTheme(string Id, string Name, string? Dir);

/// <summary>
/// Crimson Banner's system sounds: start-up, sign-in, notification, error and the screenshot camera, from a
/// freedesktop sound theme (the Sound Theme Specification), chosen in Settings → Sound. Two come with the system:
/// Modern Minimal UI (cadecomposer, CC BY-SA 4.0, the default; packaging/sounds/modern-minimal-ui) and Crimson
/// Banner's own chimes (tools/make-sounds.py). Both are built into the shell too, so they play before (or without)
/// the Arch package installing them in /usr/share/sounds; any other theme installed there or in
/// ~/.local/share/sounds can be chosen. Sounds play with paplay, pw-play, gst-play-1.0 or ffplay (aplay for WAV).
/// Off by default.
/// </summary>
public static class SystemSounds
{
    public const string DefaultTheme = "modern-minimal-ui";
    public const string ChimesTheme = "crimson-banner";

    /// <summary>Our events: their names in the shell, what Settings calls them, and the freedesktop names a theme
    /// may give their sound, best first.</summary>
    public static readonly (string Event, string Label, string[] Names)[] Events =
    {
        ("startup", "Start-up", new[] { "desktop-login", "service-login" }),
        ("login", "Sign-in", new[] { "service-login", "desktop-login" }),
        ("notify", "Notification", new[] { "message-new-instant", "dialog-information", "message", "bell" }),
        ("error", "Error", new[] { "dialog-error", "dialog-warning", "bell" }),
        ("camera", "Screenshot", new[] { "screen-capture", "camera-shutter" }),
    };

    public static readonly string[] Names = Events.Select(e => e.Event).ToArray();

    private static readonly string[] Extensions = { ".oga", ".ogg", ".wav" };

    /// <summary>The two themes built into the shell, with the files each has.</summary>
    private static readonly Dictionary<string, (string Name, Dictionary<string, string> Files)> BuiltIn = new()
    {
        [DefaultTheme] = ("Modern Minimal UI", new[]
        {
            "desktop-login", "service-login", "message-new-instant", "dialog-information", "bell", "dialog-error",
            "dialog-warning", "screen-capture", "camera-shutter",
        }.ToDictionary(n => n, n => $"modern-minimal-ui/{n}{(n is "screen-capture" or "camera-shutter" ? ".ogg" : ".oga")}")),
        [ChimesTheme] = ("Crimson Banner chimes", new Dictionary<string, string>
        {
            ["desktop-login"] = "startup.wav", ["service-login"] = "login.wav", ["message-new-instant"] = "notify.wav",
            ["dialog-information"] = "notify.wav", ["dialog-error"] = "error.wav", ["bell"] = "error.wav",
            ["screen-capture"] = "camera.wav", ["camera-shutter"] = "camera.wav",
        }),
    };

    public static bool Enabled
    {
        get => File.Exists(Path.Combine(AppPaths.ConfigDir, "sounds-on"));
        set
        {
            var f = Path.Combine(AppPaths.ConfigDir, "sounds-on");
            try { if (value) File.WriteAllText(f, "1"); else if (File.Exists(f)) File.Delete(f); } catch { }
            ApplyToOtherPrograms();
        }
    }

    /// <summary>The theme chosen in Settings (the default when it's gone).</summary>
    public static string Theme
    {
        get
        {
            var t = SettingsStore.Current.SoundTheme;
            return string.IsNullOrEmpty(t) ? DefaultTheme : t;
        }
        set
        {
            SettingsStore.Current.SoundTheme = value;
            SettingsStore.Save();
            ApplyToOtherPrograms();
        }
    }

    /// <summary>Plays one of our events (when sounds are on, unless <paramref name="force"/>), in the chosen theme
    /// or the one given.</summary>
    public static void Play(string name, bool force = false, string? theme = null)
    {
        if (!force && !Enabled) return;
        try
        {
            var file = FileFor(name, theme ?? Theme);
            if (file != null) PlayFile(file);
        }
        catch { }
    }

    /// <summary>A sound file in a player that can read it; false when there's none.</summary>
    public static bool PlayFile(string file)
    {
        bool wav = file.EndsWith(".wav", StringComparison.OrdinalIgnoreCase);
        foreach (var (player, args) in new (string, string[])[]
                 {
                     ("paplay", new[] { file }), ("pw-play", new[] { file }), ("gst-play-1.0", new[] { "-q", "--no-interactive", file }),
                     ("ffplay", new[] { "-nodisp", "-autoexit", "-loglevel", "quiet", file }), ("aplay", new[] { "-q", file }),
                 })
        {
            if (player == "aplay" && !wav) continue;
            if (ProcessUtil.Which(player) is { } p) return ProcessUtil.StartDetached(p, args);
        }
        return false;
    }

    /// <summary>The file for one of our events in a theme, or null when the theme (and those it inherits) has none.</summary>
    public static string? FileFor(string eventName, string theme, IReadOnlyList<string>? dataDirs = null)
    {
        var ev = Events.FirstOrDefault(e => e.Event == eventName);
        if (ev.Names == null) return null;
        foreach (var n in ev.Names)
            if (Lookup(n, theme, dataDirs ?? DataDirs()) is { } f) return f;
        return null;
    }

    /// <summary>The folders sound themes are in: ~/.local/share/sounds first, then each of $XDG_DATA_DIRS.</summary>
    public static List<string> DataDirs()
    {
        var home = Environment.GetEnvironmentVariable("XDG_DATA_HOME") is { Length: > 0 } h ? h : Path.Combine(AppPaths.Home, ".local", "share");
        var dirs = new List<string> { Path.Combine(home, "sounds") };
        var sys = Environment.GetEnvironmentVariable("XDG_DATA_DIRS") is { Length: > 0 } x ? x : "/usr/local/share:/usr/share";
        dirs.AddRange(sys.Split(':', StringSplitOptions.RemoveEmptyEntries).Select(d => Path.Combine(d, "sounds")));
        return dirs.Distinct().ToList();
    }

    /// <summary>A freedesktop sound by name: in the theme's folders, the themes it inherits, then "freedesktop"
    /// (the spec's fallback); a built-in theme that isn't installed is read from the shell.</summary>
    public static string? Lookup(string name, string theme, IReadOnlyList<string> dataDirs)
    {
        var seen = new HashSet<string>();
        var queue = new Queue<string>();
        queue.Enqueue(theme);
        while (queue.Count > 0)
        {
            var t = queue.Dequeue();
            if (!seen.Add(t)) continue;
            var dir = ThemeDir(t, dataDirs);
            if (dir != null)
            {
                var index = ReadIndex(Path.Combine(dir, "index.theme"));
                var subdirs = index.TryGetValue("Directories", out var d) ? d.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).ToList() : new List<string>();
                subdirs.Add(".");
                foreach (var sub in subdirs)
                    foreach (var ext in Extensions)
                    {
                        var f = Path.GetFullPath(Path.Combine(dir, sub, name + ext));
                        if (File.Exists(f)) return f;
                    }
                if (index.TryGetValue("Inherits", out var inh))
                    foreach (var i in inh.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)) queue.Enqueue(i);
            }
            else if (BuiltIn.TryGetValue(t, out var b) && b.Files.TryGetValue(name, out var asset))
                return Extract(t, asset);
            if (queue.Count == 0 && !seen.Contains("freedesktop")) queue.Enqueue("freedesktop");
        }
        return null;
    }

    private static string? ThemeDir(string theme, IReadOnlyList<string> dataDirs)
    {
        if (theme.Length == 0 || theme.Contains('/') || theme.Contains("..")) return null;
        foreach (var d in dataDirs)
        {
            var dir = Path.Combine(d, theme);
            if (File.Exists(Path.Combine(dir, "index.theme"))) return dir;
        }
        return null;
    }

    /// <summary>The keys of an index.theme's [Sound Theme] group.</summary>
    public static Dictionary<string, string> ReadIndex(string file)
    {
        var keys = new Dictionary<string, string>();
        try
        {
            bool inGroup = false;
            foreach (var raw in File.ReadLines(file))
            {
                var line = raw.Trim();
                if (line.StartsWith('[')) { inGroup = line == "[Sound Theme]"; continue; }
                if (!inGroup || line.StartsWith('#')) continue;
                var eq = line.IndexOf('=');
                if (eq > 0) keys.TryAdd(line[..eq].Trim(), line[(eq + 1)..].Trim());
            }
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
        return keys;
    }

    /// <summary>Every sound theme there is to choose: the two built in, and each one installed (by the name it gives
    /// itself, in the language's own words when it has them).</summary>
    public static List<SoundTheme> Themes(IReadOnlyList<string>? dataDirs = null)
    {
        var list = new Dictionary<string, SoundTheme>();
        foreach (var (id, b) in BuiltIn) list[id] = new SoundTheme(id, b.Name, null);
        foreach (var d in dataDirs ?? DataDirs())
        {
            string[] dirs;
            try { dirs = Directory.GetDirectories(d); } catch { continue; }
            foreach (var dir in dirs.OrderBy(x => x, StringComparer.Ordinal))
            {
                var id = Path.GetFileName(dir);
                if (list.TryGetValue(id, out var have) && have.Dir != null) continue;   // the first folder wins, as in lookup
                var index = Path.Combine(dir, "index.theme");
                if (!File.Exists(index)) continue;
                var keys = ReadIndex(index);
                if (keys.TryGetValue("Hidden", out var hidden) && hidden.Equals("true", StringComparison.OrdinalIgnoreCase)) continue;
                var name = keys.TryGetValue("Name", out var n) && n.Length > 0 ? n : id;
                if (BuiltIn.TryGetValue(id, out var b)) name = b.Name;
                else if (id == "freedesktop") name = "freedesktop.org (the plain default)";
                list[id] = new SoundTheme(id, name, dir);
            }
        }
        return list.Values.OrderBy(t => t.Id == DefaultTheme ? 0 : t.Id == ChimesTheme ? 1 : 2)
                          .ThenBy(t => t.Name, StringComparer.Create(CultureInfo.InvariantCulture, true)).ToList();
    }

    /// <summary>Where a built-in theme came from, for Settings to credit.</summary>
    public static string? Credit(string theme) => theme switch
    {
        DefaultTheme => "Modern Minimal UI is by cadecomposer (github.com/cadecomposer/modern-minimal-ui-sounds), shared under CC BY-SA 4.0.",
        ChimesTheme => "Crimson Banner's own chimes, made by tools/make-sounds.py.",
        _ => null,
    };

    /// <summary>GTK's and GNOME's settings follow the theme and the switch, so other programs' sounds (through
    /// libcanberra) match the shell's (at sign-in, and when either changes).</summary>
    public static void ApplyToOtherPrograms()
    {
        if (!LookAndFeel.StylesOtherPrograms) return;    // inside another desktop, its settings are its own
        var theme = Theme;
        var on = Enabled ? "1" : "0";
        var cfg = Environment.GetEnvironmentVariable("XDG_CONFIG_HOME") is { Length: > 0 } c ? c : Path.Combine(AppPaths.Home, ".config");
        foreach (var v in new[] { "gtk-3.0", "gtk-4.0" })
        {
            try
            {
                LookAndFeel.MergeIni(Path.Combine(cfg, v, "settings.ini"), "Settings", new[]
                {
                    new KeyValuePair<string, string>("gtk-sound-theme-name", theme),
                    new KeyValuePair<string, string>("gtk-enable-event-sounds", on),
                });
            }
            catch (Exception ex) { Console.Error.WriteLine($"sounds: {v}: {ex.Message}"); }
        }
        if (ProcessUtil.Which("gsettings") is { } gs)
        {
            _ = ProcessUtil.RunAsync(gs, new[] { "set", "org.gnome.desktop.sound", "theme-name", theme }, 5000);
            _ = ProcessUtil.RunAsync(gs, new[] { "set", "org.gnome.desktop.sound", "event-sounds", Enabled ? "true" : "false" }, 5000);
        }
    }

    /// <summary>A built-in sound as a file a player can open, copied out when it's new or has changed.</summary>
    private static string? Extract(string theme, string asset)
    {
        try
        {
            using var src = Avalonia.Platform.AssetLoader.Open(new Uri($"avares://RedStarOS/Assets/Sounds/{asset}"));
            using var ms = new MemoryStream();
            src.CopyTo(ms);
            var bytes = ms.ToArray();
            var dir = Path.Combine(AppPaths.ConfigDir, "sounds", theme);
            Directory.CreateDirectory(dir);
            var file = Path.Combine(dir, Path.GetFileName(asset));
            if (!File.Exists(file) || new FileInfo(file).Length != bytes.Length || !File.ReadAllBytes(file).AsSpan().SequenceEqual(bytes))
                File.WriteAllBytes(file, bytes);
            return file;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or InvalidOperationException or FileNotFoundException) { return null; }
    }
}
