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

    private static readonly Dictionary<string, Key> Keys = new()
    {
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
        return all;
    }

    /// <summary>The accents to choose from, "Name\t#RRGGBB" each.</summary>
    public static string[] Accents() => ThemeService.Accents.Select(a => a.Name + "\t" + a.Hex).ToArray();

    /// <summary>Null when the change may be made, else why not (public for the tests).</summary>
    public static string? Check(string key, string value) =>
        !Keys.TryGetValue(key, out var k) ? "no such setting" : k.Valid(value) ? null : "not a value " + key + " takes";

    /// <summary>Makes a checked change (on the UI thread), saves, and tells the shell's windows.</summary>
    public static void Set(string key, string value)
    {
        if (Check(key, value) != null) return;
        Keys[key].Set(value);
        SettingsStore.SaveOrThrow();
        WindowManager.RaiseChanged();
    }
}
