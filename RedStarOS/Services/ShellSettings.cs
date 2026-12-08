// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace RedStarOS.Services;

/// <summary>
/// The shell's settings that its programs outside it (Settings, Welcome and Wallpapers) may read and change over the
/// session bus (ShellService: GetSettings, SetSetting). Only the keys listed here, each value checked, and each change
/// applied as the shell's own Settings applies it.
/// </summary>
public static class ShellSettings
{
    private sealed record Key(Func<string> Get, Func<string, bool> Valid, Action<string> Set);

    private static bool Bool(string v) => v is "true" or "false";
    private static string B(bool b) => b ? "true" : "false";
    private static readonly double[] Scales = { 1.0, 1.25, 1.5, 1.75, 2.0 };

    private static Key Toggle(Func<bool> get, Action<bool> set) =>
        new(() => B(get()), Bool, value => set(value == "true"));

    private static Key IdleTimeout(Func<int> get, Action<int> set, params int[] choices) =>
        new(() => get().ToString(CultureInfo.InvariantCulture),
            value => int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out var minutes) && choices.Contains(minutes),
            value => { set(int.Parse(value, CultureInfo.InvariantCulture)); IdleManager.Apply(); });

    private static readonly Dictionary<string, Func<List<string>>> AppearanceLists = new()
    {
        ["UiFont"] = LookAndFeel.Fonts, ["CursorTheme"] = LookAndFeel.CursorThemes,
        ["GtkTheme"] = LookAndFeel.GtkThemes, ["IconTheme"] = LookAndFeel.IconThemes,
    };

    internal static string[] AppearanceOptions() => AppearanceLists.SelectMany(pair =>
        pair.Value().Select(name => pair.Key + "\t" + name)).Concat(SystemSounds.Themes().Select(t => "SoundTheme\t" + t.Id + "\t" + t.Name)).ToArray();

    private static Key InstalledName(string key, Func<string?> get, Action<string?> set) =>
        new(() => get() ?? "", v => v == "" || v == get() || AppearanceLists[key]().Contains(v),
            v => set(v == "" ? null : v));

    private static void ApplyFont()
    {
        LookAndFeel.ApplyShellFont();
        LookAndFeel.ApplyOtherPrograms();
    }

    private static readonly Dictionary<string, Key> Keys = new()
    {
        ["UiFont"] = InstalledName("UiFont", () => SettingsStore.Current.UiFont, v => { SettingsStore.Current.UiFont = v; ApplyFont(); }),
        ["UiFontSize"] = new(() => SettingsStore.Current.UiFontSize.ToString(CultureInfo.InvariantCulture),
            v => v is "11" or "12" or "13" or "14" or "15" or "16" or "18" or "20",
            v => { SettingsStore.Current.UiFontSize = int.Parse(v, CultureInfo.InvariantCulture); ApplyFont(); }),
        ["CursorTheme"] = InstalledName("CursorTheme", () => SettingsStore.Current.CursorTheme,
            v => { SettingsStore.Current.CursorTheme = v; LookAndFeel.ApplyPointer(); }),
        ["CursorSize"] = new(() => SettingsStore.Current.CursorSize.ToString(CultureInfo.InvariantCulture),
            v => v is "24" or "32" or "40" or "48" or "64" or "96",
            v => { SettingsStore.Current.CursorSize = int.Parse(v, CultureInfo.InvariantCulture); LookAndFeel.ApplyPointer(); }),
        ["StyleOtherApps"] = Toggle(() => LookAndFeel.StylesOtherPrograms,
            v => { SettingsStore.Current.StyleOtherApps = v; LookAndFeel.ApplyEnvironment(); LookAndFeel.ApplyOtherPrograms(); }),
        ["GtkTheme"] = InstalledName("GtkTheme", () => SettingsStore.Current.GtkTheme,
            v => { SettingsStore.Current.GtkTheme = v; LookAndFeel.ApplyOtherPrograms(); }),
        ["IconTheme"] = InstalledName("IconTheme", () => SettingsStore.Current.IconTheme, v =>
        {
            SettingsStore.Current.IconTheme = v;
            LookAndFeel.ApplyOtherPrograms();
            DesktopEntries.Reload();
            AdaptiveIcons.RefreshSoon();
        }),
        ["QtStyle"] = new(() => SettingsStore.Current.QtStyle, v => v is "gtk" or "qt6ct" or "off",
            v => { SettingsStore.Current.QtStyle = v; LookAndFeel.ApplyEnvironment(); LookAndFeel.ApplyOtherPrograms(); }),
        ["Fullscreen"] = Toggle(() => SettingsStore.Current.Fullscreen, v =>
        {
            SettingsStore.Current.Fullscreen = v;
            if (WindowManager.Desktop != null)
                WindowManager.Desktop.WindowState = v ? Avalonia.Controls.WindowState.FullScreen : Avalonia.Controls.WindowState.Maximized;
        }),
        ["DoNotDisturb"] = Toggle(() => Notifier.DoNotDisturb, Notifier.SetDoNotDisturb),
        ["LargeCursor"] = Toggle(() => SettingsStore.Current.LargeCursor, v =>
            { SettingsStore.Current.LargeCursor = v; AccessibleNames.ApplyPointerSize(); }),
        ["ScreenReaderOn"] = new(() => B(SettingsStore.Current.ScreenReaderOn), v => Bool(v) && (v == "false" || ScreenReader.Installed),
            v => { SettingsStore.Current.ScreenReaderOn = v == "true"; if (v == "true") ScreenReader.Start(); else _ = ScreenReader.StopAsync(); }),
        ["StartBanner"] = Toggle(() => SettingsStore.Current.StartBanner, v => SettingsStore.Current.StartBanner = v),
        ["AltTabAllDesktops"] = Toggle(() => SettingsStore.Current.AltTabAllDesktops, v => SettingsStore.Current.AltTabAllDesktops = v),
        ["PeekDesktop"] = Toggle(() => SettingsStore.Current.PeekDesktop, v => SettingsStore.Current.PeekDesktop = v),
        ["WindowShadows"] = Toggle(() => SettingsStore.Current.WindowShadows, v => SettingsStore.Current.WindowShadows = v),
        ["IsolateInput"] = Toggle(() => SettingsStore.Current.IsolateInput, v => SettingsStore.Current.IsolateInput = v),
        ["WaylandCompositor"] = Toggle(() => SettingsStore.Current.WaylandCompositor, v => SettingsStore.Current.WaylandCompositor = v),
        ["WaylandApps"] = Toggle(() => SettingsStore.Current.WaylandApps, v => SettingsStore.Current.WaylandApps = v),
        ["NativeWaylandShell"] = Toggle(() => SettingsStore.Current.NativeWaylandShell, v => SettingsStore.Current.NativeWaylandShell = v),
        ["TaskbarLabels"] = Toggle(() => SettingsStore.Current.TaskbarLabels, value => SettingsStore.Current.TaskbarLabels = value),
        ["TaskbarPreviews"] = Toggle(() => SettingsStore.Current.TaskbarPreviews, value => SettingsStore.Current.TaskbarPreviews = value),
        ["TaskViewButton"] = Toggle(() => SettingsStore.Current.TaskViewButton, value => SettingsStore.Current.TaskViewButton = value),
        ["TaskbarAllDesktops"] = Toggle(() => SettingsStore.Current.TaskbarAllDesktops, value => SettingsStore.Current.TaskbarAllDesktops = value),
        ["SnapAssist"] = Toggle(() => SettingsStore.Current.SnapAssist, value => SettingsStore.Current.SnapAssist = value),
        ["Clock24h"] = Toggle(() => SettingsStore.Current.Clock24h, value => SettingsStore.Current.Clock24h = value),
        ["LockOnScreenOff"] = Toggle(() => SettingsStore.Current.LockOnScreenOff, value => SettingsStore.Current.LockOnScreenOff = value),
        ["ScreenOffMinutes"] = IdleTimeout(() => SettingsStore.Current.ScreenOffMinutes,
            value => SettingsStore.Current.ScreenOffMinutes = value, 0, 1, 2, 5, 10, 15, 30, 60),
        ["SleepMinutes"] = IdleTimeout(() => SettingsStore.Current.SleepMinutes,
            value => SettingsStore.Current.SleepMinutes = value, 0, 10, 15, 30, 60, 120),
        ["Theme"] = new(() => SettingsStore.Current.Theme, v => v is "Light" or "Dark" or "System",
            v => { SettingsStore.Current.Theme = v; ThemeService.Apply(); }),
        ["Accent"] = new(() => SettingsStore.Current.Accent, v => ThemeService.Accents.Any(a => a.Hex.Equals(v, StringComparison.OrdinalIgnoreCase)),
            v => { SettingsStore.Current.Accent = v.ToUpperInvariant(); ThemeService.Apply(); }),
        ["UiScale"] = new(() => SettingsStore.Current.UiScale.ToString(CultureInfo.InvariantCulture),
            v => double.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) && Scales.Any(s => Math.Abs(s - d) < 0.001),
            v => SettingsStore.Current.UiScale = double.Parse(v, CultureInfo.InvariantCulture)),
        ["HighContrast"] = new(() => B(SettingsStore.Current.HighContrast), Bool,
            v => { SettingsStore.Current.HighContrast = v == "true"; ThemeService.Apply(); }),
        ["ReduceMotion"] = new(() => B(SettingsStore.Current.ReduceMotion), Bool,
            v => { SettingsStore.Current.ReduceMotion = v == "true"; ThemeService.Apply(); }),
        ["SoundTheme"] = new(() => SystemSounds.Theme, v => SystemSounds.Themes().Any(t => t.Id == v), v => SystemSounds.Theme = v),
        ["Sounds"] = new(() => B(SystemSounds.Enabled), Bool,
            v => { SystemSounds.Enabled = v == "true"; if (v == "true") SystemSounds.Play("notify"); }),
        ["WelcomeDone"] = new(() => B(SettingsStore.Current.WelcomeDone), Bool,
            v => SettingsStore.Current.WelcomeDone = v == "true"),
        ["SlideshowEnabled"] = new(() => B(SettingsStore.Current.SlideshowEnabled), Bool,
            v => SettingsStore.Current.SlideshowEnabled = v == "true"),
        ["SlideshowMinutes"] = new(() => SettingsStore.Current.SlideshowMinutes.ToString(CultureInfo.InvariantCulture),
            v => int.TryParse(v, NumberStyles.None, CultureInfo.InvariantCulture, out var m) && m is >= 1 and <= 1440,
            v => SettingsStore.Current.SlideshowMinutes = int.Parse(v, CultureInfo.InvariantCulture)),
        ["WallpaperFolder"] = new(() => SettingsStore.Current.WallpaperFolder ?? "",
            v => v == "" || (System.IO.Path.IsPathRooted(v) && System.IO.Directory.Exists(v)),
            v => SettingsStore.Current.WallpaperFolder = v == "" ? null : v),
    };

    /// <summary>Every key and its value now.</summary>
    public static Dictionary<string, string> All()
    {
        var all = Keys.ToDictionary(k => k.Key, k => k.Value.Get());
        all["WallpaperPath"] = SettingsStore.Current.WallpaperPath ?? "";        // read-only: SetWallpaper changes it
        all["CollectionFolder"] = WallpaperService.CollectionFolder;
        all["ManagesIdle"] = B(Autostart.IsSession);
        all["BatteryStatus"] = SystemInfo.Battery() ?? "";
        all["SoundCredit"] = SystemSounds.Credit(SystemSounds.Theme) ?? "";
        all["ScreenReaderInstalled"] = B(ScreenReader.Installed);
        all["KeyboardUnavailable"] = OnScreenKeyboard.Program == null ? OnScreenKeyboard.WhyNot : "";
        foreach (var app in AppRegistry.Apps.Where(CanShowPin))
        {
            all["Pin." + app.Id] = B(WindowManager.IsPinned(app.Id));
            all["PinName." + app.Id] = app.Name;
        }
        return all;
    }

    /// <summary>The accents to choose from, "Name\t#RRGGBB" each.</summary>
    public static string[] Accents() => ThemeService.Accents.Select(a => a.Name + "\t" + a.Hex).ToArray();

    private static bool CanShowPin(AppInfo app) =>
        SettingsStore.Current.AccountType != "Child" || !app.RestrictedForChild;

    /// <summary>Null when the change may be made, else why not (public for the tests).</summary>
    public static string? Check(string key, string value) =>
        key.StartsWith("Pin.", StringComparison.Ordinal) ?
            (AppRegistry.Find(key[4..]) is { } app && CanShowPin(app) && Bool(value) ? null : "invalid pin") :
        !Keys.TryGetValue(key, out var k) ? "no such setting" : k.Valid(value) ? null : "not a value " + key + " takes";

    /// <summary>Makes a checked change (on the UI thread), saves, and tells the shell's windows.</summary>
    public static void Set(string key, string value)
    {
        if (Check(key, value) != null) return;
        if (key.StartsWith("Pin.", StringComparison.Ordinal))
        {
            string id = key[4..];
            if (WindowManager.IsPinned(id) != (value == "true")) WindowManager.TogglePin(id);
            return;
        }
        Keys[key].Set(value);
        SettingsStore.SaveOrThrow();
        WindowManager.RaiseChanged();
    }
}
