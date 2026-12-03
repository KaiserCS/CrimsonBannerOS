// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Media;
using Avalonia.Styling;

namespace RedStarOS.Services;

/// <summary>
/// System Settings → Appearance → fonts, pointer, icons and the look of other programs. The shell's own font is applied
/// at once; the pointer at once inside redstar-comp (otherwise for programs started from now on, and everything at next
/// sign-in); GTK programs read ~/.config/gtk-3.0 and gtk-4.0/settings.ini and GNOME's settings; Qt programs are told to
/// follow GTK (Qt's own gtk3 platform theme) or qt6ct. Writing other programs' settings only happens when "Style other
/// programs" is on: by default in a Red Star session, not when Red Star runs on top of another desktop, whose own
/// settings those are.
/// </summary>
public static class LookAndFeel
{
    public const double DefaultFontSize = 14;
    public const int DefaultCursorSize = 24;

    // ───────────── what's installed ─────────────

    private static IEnumerable<string> DataDirs()
    {
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        yield return Environment.GetEnvironmentVariable("XDG_DATA_HOME") is { Length: > 0 } dh ? dh : Path.Combine(home, ".local", "share");
        var dirs = Environment.GetEnvironmentVariable("XDG_DATA_DIRS");
        foreach (var d in (string.IsNullOrEmpty(dirs) ? "/usr/local/share:/usr/share" : dirs).Split(':', StringSplitOptions.RemoveEmptyEntries))
            yield return d;
    }

    private static IEnumerable<string> IconRoots()
    {
        yield return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".icons");
        foreach (var d in DataDirs()) yield return Path.Combine(d, "icons");
        yield return "/usr/share/pixmaps";
    }

    private static IEnumerable<string> SafeDirs(string root)
    {
        try { return Directory.Exists(root) ? Directory.GetDirectories(root) : Array.Empty<string>(); }
        catch { return Array.Empty<string>(); }
    }

    /// <summary>Pointer themes: folders with a cursors/ directory.</summary>
    public static List<string> CursorThemes() =>
        IconRoots().SelectMany(SafeDirs).Where(d => Directory.Exists(Path.Combine(d, "cursors")))
            .Select(Path.GetFileName).OfType<string>().Distinct().OrderBy(n => n, StringComparer.OrdinalIgnoreCase).ToList();

    /// <summary>Crimson Banner's own icon theme (icons/CrimsonBanner, branding/icon-theme.py).</summary>
    public const string OurIconTheme = "CrimsonBanner";

    /// <summary>The installed system copy of an icon theme (not the one in your home folder), or null.</summary>
    public static string? SystemThemeDir(string name)
    {
        foreach (var root in IconRoots().Skip(2))      // ~/.icons and ~/.local/share/icons come first
        {
            var d = Path.Combine(root, name);
            if (File.Exists(Path.Combine(d, "index.theme"))) return d;
        }
        return null;
    }

    /// <summary>
    /// The icon theme in use: the one chosen in Settings, else Crimson Banner's own when it's installed (it is with
    /// the system), else none (the programs' own choice).
    /// </summary>
    public static string? EffectiveIconTheme(Settings s) =>
        !string.IsNullOrEmpty(s.IconTheme) ? s.IconTheme : (_ourThemeInstalled ??= SystemThemeDir(OurIconTheme) != null) ? OurIconTheme : null;
    private static bool? _ourThemeInstalled;

    /// <summary>Crimson Banner's own GTK theme for other programs (crimson-gtk/, written by crimson-gtk-theme).</summary>
    public const string OurGtkTheme = "CrimsonBanner";

    /// <summary>The system's copy of a GTK theme (share/themes/NAME, not a person's own), or null.</summary>
    public static string? SystemGtkThemeDir(string name) =>
        DataDirs().Skip(1).Select(d => Path.Combine(d, "themes", name)).FirstOrDefault(d => Directory.Exists(Path.Combine(d, "gtk-4.0")) || Directory.Exists(Path.Combine(d, "gtk-3.0")));

    /// <summary>
    /// The GTK theme in use: the one chosen in Settings, else Crimson Banner's own when it's installed (it is with the
    /// system), else none (GTK's own Adwaita).
    /// </summary>
    public static string? EffectiveGtkTheme(Settings s) =>
        !string.IsNullOrEmpty(s.GtkTheme) ? s.GtkTheme : (_ourGtkInstalled ??= SystemGtkThemeDir(OurGtkTheme) != null) ? OurGtkTheme : null;
    private static bool? _ourGtkInstalled;

    /// <summary>A person's own copy of Crimson Banner's GTK theme, in their accent (it comes before the system's).</summary>
    public static string UserGtkThemeDir => Path.Combine(DataDirs().First(), "themes", OurGtkTheme);

    /// <summary>
    /// What the person's own copy should be for an accent: none for crimson (the system's copy is crimson), else one
    /// in that accent; and whether the folder there is ours to replace or remove (crimson-gtk-theme marks its
    /// index.theme with the accent). Public for the tests.
    /// </summary>
    public static (bool Want, bool Ours, bool Current) UserGtkThemePlan(string accent, string? indexText)
    {
        bool ours = indexText != null && indexText.Contains("GtkTheme=CrimsonBanner") && indexText.Contains("# accent: ");
        bool current = ours && indexText!.Contains("# accent: " + accent, StringComparison.OrdinalIgnoreCase);
        bool want = !accent.Equals("#C8102E", StringComparison.OrdinalIgnoreCase);
        return (want, ours, current);
    }

    /// <summary>The person's own copy of the theme, in their accent, made or removed to match (in the background).</summary>
    private static void UpdateUserGtkTheme(Settings s)
    {
        if (EffectiveGtkTheme(s) != OurGtkTheme || SystemGtkThemeDir(OurGtkTheme) == null) return;
        var dir = UserGtkThemeDir;
        var index = Path.Combine(dir, "index.theme");
        string? text = null;
        try { if (File.Exists(index)) text = File.ReadAllText(index); } catch (IOException) { }
        var accent = ThemeService.AccentHex;
        var (want, ours, current) = UserGtkThemePlan(accent, text);
        // made before the system's copy was last updated: made again, so a fix to the theme reaches it too
        if (current && SystemGtkThemeDir(OurGtkTheme) is { } system)
            try { if (File.GetLastWriteTimeUtc(Path.Combine(system, "index.theme")) > File.GetLastWriteTimeUtc(index)) current = false; }
            catch (IOException) { }
        if (!want)
        {
            if (ours) try { Directory.Delete(dir, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            return;
        }
        if (current || (text != null && !ours)) return;     // up to date, or a folder of the person's own: left alone
        if (ProcessUtil.Which("crimson-gtk-theme") is { } tool)
            _ = ProcessUtil.RunAsync(tool, new[] { dir, accent }, 10000);
    }

    /// <summary>Icon themes: an index.theme that lists icon directories (pointer-only themes have none), not hidden.</summary>
    public static List<string> IconThemes()
    {
        var list = new List<string>();
        foreach (var d in IconRoots().SelectMany(SafeDirs))
        {
            var index = Path.Combine(d, "index.theme");
            if (!File.Exists(index)) continue;
            try
            {
                var text = File.ReadAllText(index);
                if (!text.Contains("Directories=") || text.Contains("Hidden=true", StringComparison.OrdinalIgnoreCase)) continue;
                if (Path.GetFileName(d) is { } n && n != "default") list.Add(n);
            }
            catch { }
        }
        return list.Distinct().OrderBy(n => n, StringComparer.OrdinalIgnoreCase).ToList();
    }

    /// <summary>GTK themes: Adwaita (built into GTK) and any theme folder with a gtk-3.0 or gtk-4.0 directory.</summary>
    public static List<string> GtkThemes()
    {
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var roots = new[] { Path.Combine(home, ".themes") }.Concat(DataDirs().Select(d => Path.Combine(d, "themes")));
        var list = new List<string> { "Adwaita", "HighContrast" };
        foreach (var d in roots.SelectMany(SafeDirs))
            if (Directory.Exists(Path.Combine(d, "gtk-3.0")) || Directory.Exists(Path.Combine(d, "gtk-4.0")))
                if (Path.GetFileName(d) is { } n) list.Add(n);
        return list.Distinct().OrderBy(n => n, StringComparer.OrdinalIgnoreCase).ToList();
    }

    public static List<string> Fonts()
    {
        try { return FontManager.Current.SystemFonts.Select(f => f.Name).Distinct().OrderBy(n => n, StringComparer.OrdinalIgnoreCase).ToList(); }
        catch { return new List<string>(); }
    }

    public static bool Qt6ctInstalled => ProcessUtil.Which("qt6ct") != null;

    // ───────────── effective values ─────────────

    /// <summary>The pointer size: the chosen one, at least 48 with Accessibility → Large mouse pointer.</summary>
    public static int CursorSize()
    {
        var s = SettingsStore.Current;
        var size = s.CursorSize is >= 12 and <= 256 ? s.CursorSize : DefaultCursorSize;
        return s.LargeCursor ? Math.Max(48, size) : size;
    }

    /// <summary>Whether Red Star writes GTK's and Qt's settings: the user's choice, else only in a Red Star session.</summary>
    public static bool StylesOtherPrograms =>
        SettingsStore.Current.StyleOtherApps ?? (Environment.GetEnvironmentVariable("REDSTAR_SESSION") == "1" || InputIsolation.InRedStarComp && !InputIsolation.IsNested);

    /// <summary>For programs started from now on: pointer theme and size, and how Qt programs pick their look.</summary>
    public static void ApplyEnvironment()
    {
        var s = SettingsStore.Current;
        if (!string.IsNullOrEmpty(s.CursorTheme)) Environment.SetEnvironmentVariable("XCURSOR_THEME", s.CursorTheme);
        Environment.SetEnvironmentVariable("XCURSOR_SIZE", CursorSize().ToString(CultureInfo.InvariantCulture));
        if (!StylesOtherPrograms) return;
        switch (s.QtStyle)
        {
            case "gtk": Environment.SetEnvironmentVariable("QT_QPA_PLATFORMTHEME", "gtk3"); break;
            case "qt6ct" when Qt6ctInstalled: Environment.SetEnvironmentVariable("QT_QPA_PLATFORMTHEME", "qt6ct"); break;
        }
    }

    // ───────────── applying ─────────────

    private static Style? _fontStyle;

    /// <summary>The shell's own font and text size, at once in every window.</summary>
    public static void ApplyShellFont()
    {
        var app = Application.Current;
        if (app == null) return;
        var s = SettingsStore.Current;
        if (_fontStyle != null) app.Styles.Remove(_fontStyle);
        _fontStyle = null;
        var size = s.UiFontSize is >= 9 and <= 28 ? s.UiFontSize : DefaultFontSize;
        if (string.IsNullOrEmpty(s.UiFont)) app.Resources.Remove("ContentControlThemeFontFamily");
        else app.Resources["ContentControlThemeFontFamily"] = new FontFamily(s.UiFont);
        app.Resources["ControlContentThemeFontSize"] = size;
        if (string.IsNullOrEmpty(s.UiFont) && Math.Abs(size - DefaultFontSize) < 0.01) return;
        var style = new Style(x => x.Is<TopLevel>());
        if (!string.IsNullOrEmpty(s.UiFont)) style.Setters.Add(new Setter(TemplatedControl.FontFamilyProperty, new FontFamily(s.UiFont)));
        style.Setters.Add(new Setter(TemplatedControl.FontSizeProperty, size));
        _fontStyle = style;
        app.Styles.Add(style);
    }

    /// <summary>The pointer: redstar-comp redraws it at once; X programs and new programs follow.</summary>
    public static void ApplyPointer()
    {
        var s = SettingsStore.Current;
        var size = CursorSize();
        ApplyEnvironment();
        if (InputIsolation.InRedStarComp) CompIpc.Send($"cursor\t{s.CursorTheme ?? ""}\t{size}");
        var xrdb = ProcessUtil.Which("xrdb");
        if (xrdb != null && Environment.GetEnvironmentVariable("DISPLAY") != null)
        {
            try
            {
                var tmp = Path.Combine(Path.GetTempPath(), "redstar-xcursor.ad");
                var text = $"Xcursor.size: {size}\n" + (string.IsNullOrEmpty(s.CursorTheme) ? "" : $"Xcursor.theme: {s.CursorTheme}\n");
                File.WriteAllText(tmp, text);
                _ = ProcessUtil.RunAsync(xrdb, new[] { "-merge", tmp }, 5000);
            }
            catch { }
        }
        ApplyOtherPrograms();
    }

    /// <summary>Everything at once (System Settings and sign-in).</summary>
    public static void ApplyAll()
    {
        ApplyShellFont();
        ApplyPointer();
    }

    /// <summary>GTK's settings.ini (3 and 4), GNOME's interface settings and qt6ct's file, when Red Star styles other
    /// programs.</summary>
    public static void ApplyOtherPrograms()
    {
        if (!StylesOtherPrograms) return;
        var s = SettingsStore.Current;
        var dark = ThemeService.IsDark;
        UpdateUserGtkTheme(s);
        var keys = GtkKeys(s, dark);
        var cfg = Environment.GetEnvironmentVariable("XDG_CONFIG_HOME") is { Length: > 0 } c ? c
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config");
        foreach (var v in new[] { "gtk-3.0", "gtk-4.0" })
        {
            var gtk4 = v == "gtk-4.0";
            // GTK 4 has no gtk-application-prefer-dark-theme for libadwaita apps, but plain GTK 4 still reads it
            try { MergeIni(Path.Combine(cfg, v, "settings.ini"), "Settings", keys.Where(k => !(gtk4 && k.Key == "gtk-theme-name" && k.Value == "HighContrast") && (gtk4 || k.Key != "gtk-interface-color-scheme"))); }
            catch (Exception ex) { Console.Error.WriteLine($"appearance: {v}: {ex.Message}"); }
        }
        if (ProcessUtil.Which("gsettings") is { } gs)
        {
            void Set(string key, string value) => _ = ProcessUtil.RunAsync(gs, new[] { "set", "org.gnome.desktop.interface", key, value }, 5000);
            Set("color-scheme", dark ? "prefer-dark" : "default");
            // GNOME 47's accent (libadwaita programs, and the settings portal other toolkits ask): the nearest of its
            // named colours to ours, so they don't fall back to blue. Older GNOME hasn't the key: gsettings says so.
            Set("accent-color", GnomeAccent(ThemeService.AccentHex));
            if (EffectiveGtkTheme(s) is { } gtk) Set("gtk-theme", gtk);
            if (EffectiveIconTheme(s) is { } icons) Set("icon-theme", icons);
            if (!string.IsNullOrEmpty(s.CursorTheme)) Set("cursor-theme", s.CursorTheme);
            Set("cursor-size", CursorSize().ToString(CultureInfo.InvariantCulture));
            if (!string.IsNullOrEmpty(s.UiFont)) Set("font-name", GtkFont(s));
        }
        if (s.QtStyle == "qt6ct" && Qt6ctInstalled)
        {
            var qt = new List<KeyValuePair<string, string>>();
            if (EffectiveIconTheme(s) is { } icons) qt.Add(new("icon_theme", icons));
            qt.Add(new("style", "Fusion"));
            // Fusion's own palette highlights in blue: ours instead, in the accent, light or dark
            try
            {
                var scheme = Path.Combine(cfg, "qt6ct", "colors", "CrimsonBanner.conf");
                Directory.CreateDirectory(Path.GetDirectoryName(scheme)!);
                File.WriteAllText(scheme, QtPalette(ThemeService.AccentHex, dark));
                qt.Add(new("custom_palette", "true"));
                qt.Add(new("color_scheme_path", scheme));
            }
            catch (Exception ex) { Console.Error.WriteLine("appearance: qt6ct colours: " + ex.Message); }
            try { MergeIni(Path.Combine(cfg, "qt6ct", "qt6ct.conf"), "Appearance", qt); } catch { }
        }
    }

    /// <summary>GNOME's named accents (org.gnome.desktop.interface accent-color) and the colours they stand for.</summary>
    private static readonly (string Name, Color Colour)[] GnomeAccents =
    {
        ("blue", Color.Parse("#3584E4")), ("teal", Color.Parse("#2190A4")), ("green", Color.Parse("#3A944A")),
        ("yellow", Color.Parse("#C88800")), ("orange", Color.Parse("#ED5B00")), ("red", Color.Parse("#E62D42")),
        ("pink", Color.Parse("#D56199")), ("purple", Color.Parse("#9141AC")), ("slate", Color.Parse("#6F8396")),
    };

    /// <summary>The GNOME accent nearest an accent colour (crimson: red). Public for the tests.</summary>
    public static string GnomeAccent(string hex)
    {
        if (!Color.TryParse(hex, out var c)) return "red";
        static (double H, double S, double V) Hsv(Color x)
        {
            double r = x.R / 255.0, g = x.G / 255.0, b = x.B / 255.0, max = Math.Max(r, Math.Max(g, b)), min = Math.Min(r, Math.Min(g, b)), d = max - min;
            double h = d == 0 ? 0 : max == r ? 60 * (((g - b) / d % 6 + 6) % 6) : max == g ? 60 * ((b - r) / d + 2) : 60 * ((r - g) / d + 4);
            return (h, max == 0 ? 0 : d / max, max);
        }
        var (h, sat, _) = Hsv(c);
        if (sat < 0.25) return "slate";                   // greys and near-greys
        string best = "red";
        double bestD = double.MaxValue;
        foreach (var (name, colour) in GnomeAccents)
        {
            if (name == "slate") continue;
            var (gh, _, _) = Hsv(colour);
            double dh = Math.Abs(h - gh);
            dh = Math.Min(dh, 360 - dh);
            if (dh < bestD) { bestD = dh; best = name; }
        }
        return best;
    }

    /// <summary>A qt6ct colour scheme in Crimson Banner's colours, the accent highlighting (QPalette's roles in order:
    /// WindowText, Button, Light, Midlight, Dark, Mid, Text, BrightText, ButtonText, Base, Window, Shadow, Highlight,
    /// HighlightedText, Link, LinkVisited, AlternateBase, NoRole, ToolTipBase, ToolTipText, PlaceholderText, Accent).
    /// Public for the tests.</summary>
    public static string QtPalette(string accent, bool dark)
    {
        if (!Color.TryParse(accent, out var a)) a = Color.Parse("#C8102E");
        string A(Color x) => $"#ff{x.R:x2}{x.G:x2}{x.B:x2}";
        var link = dark ? Color.FromRgb((byte)(a.R * 0.55 + 255 * 0.45), (byte)(a.G * 0.55 + 255 * 0.45), (byte)(a.B * 0.55 + 255 * 0.45)) : a;
        string[] active = dark
            ? new[] { "#ffffffff", "#ff2a2a30", "#ff3a3a42", "#ff323238", "#ff121215", "#ff26262c", "#ffffffff", "#ffffffff", "#ffffffff",
                      "#ff141418", "#ff1c1c1f", "#ff000000", A(a), "#ffffffff", A(link), A(link), "#ff1f1f24", "#ff000000", "#ff26262c", "#ffffffff", "#ff969aa0", A(a) }
            : new[] { "#ff1a1a1e", "#ffffffff", "#ffffffff", "#fff2f2f5", "#ffc8c8cf", "#ffdcdce2", "#ff1a1a1e", "#ffffffff", "#ff1a1a1e",
                      "#ffffffff", "#fff6f6f8", "#ff9a9aa2", A(a), "#ffffffff", A(link), A(link), "#fff3f3f6", "#ff000000", "#ffffffff", "#ff1a1a1e", "#ff686b71", A(a) };
        var disabled = (string[])active.Clone();
        foreach (var i in new[] { 0, 6, 8 }) disabled[i] = dark ? "#ff6e6e76" : "#ffa0a0a8";
        disabled[12] = dark ? "#ff3a3a42" : "#ffdcdce2";
        return "[ColorScheme]\nactive_colors=" + string.Join(", ", active) + "\ndisabled_colors=" + string.Join(", ", disabled)
             + "\ninactive_colors=" + string.Join(", ", active) + "\n";
    }

    /// <summary>"Family 10.5": GTK's font names are in points, Red Star's sizes in pixels at 96 dpi.</summary>
    public static string GtkFont(Settings s)
    {
        var px = s.UiFontSize is >= 9 and <= 28 ? s.UiFontSize : DefaultFontSize;
        var pt = Math.Round(px * 0.75 * 2) / 2;
        return $"{(string.IsNullOrEmpty(s.UiFont) ? "Sans" : s.UiFont)} {pt.ToString("0.#", CultureInfo.InvariantCulture)}";
    }

    public static List<KeyValuePair<string, string>> GtkKeys(Settings s, bool dark)
    {
        var k = new List<KeyValuePair<string, string>> { new("gtk-application-prefer-dark-theme", dark ? "1" : "0") };
        // GTK 4.20 and later choose a theme's dark sheet from this instead (written for GTK 4 only)
        k.Add(new("gtk-interface-color-scheme", dark ? "dark" : "light"));
        if (EffectiveGtkTheme(s) is { } gtk) k.Add(new("gtk-theme-name", gtk));
        if (EffectiveIconTheme(s) is { } icons) k.Add(new("gtk-icon-theme-name", icons));
        if (!string.IsNullOrEmpty(s.CursorTheme)) k.Add(new("gtk-cursor-theme-name", s.CursorTheme));
        k.Add(new("gtk-cursor-theme-size", CursorSize().ToString(CultureInfo.InvariantCulture)));
        if (!string.IsNullOrEmpty(s.UiFont)) k.Add(new("gtk-font-name", GtkFont(s)));
        return k;
    }

    /// <summary>Sets keys in one [section] of an ini file, keeping every other line as it was.</summary>
    public static void MergeIni(string path, string section, IEnumerable<KeyValuePair<string, string>> values)
    {
        var want = values.ToDictionary(v => v.Key, v => v.Value);
        var lines = File.Exists(path) ? File.ReadAllLines(path).ToList() : new List<string>();
        int start = lines.FindIndex(l => l.Trim().Equals($"[{section}]", StringComparison.OrdinalIgnoreCase));
        if (start < 0)
        {
            if (lines.Count > 0 && lines[^1].Trim().Length > 0) lines.Add("");
            lines.Add($"[{section}]");
            start = lines.Count - 1;
        }
        int end = start + 1;
        while (end < lines.Count && !lines[end].TrimStart().StartsWith('[')) end++;
        var done = new HashSet<string>();
        for (int i = start + 1; i < end; i++)
        {
            var eq = lines[i].IndexOf('=');
            if (eq <= 0 || lines[i].TrimStart().StartsWith('#') || lines[i].TrimStart().StartsWith(';')) continue;
            var key = lines[i][..eq].Trim();
            if (want.TryGetValue(key, out var v)) { lines[i] = $"{key}={v}"; done.Add(key); }
        }
        // new keys go after the section's last setting, before any blank lines that separate it from the next section
        int at = end;
        while (at > start + 1 && lines[at - 1].Trim().Length == 0) at--;
        lines.InsertRange(at, want.Where(w => !done.Contains(w.Key)).Select(w => $"{w.Key}={w.Value}"));
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path, string.Join('\n', lines) + "\n", new UTF8Encoding(false));
    }
}
