// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using Avalonia.Controls;

namespace RedStarOS.Services;

/// <summary>
/// The shell's settings that its programs outside it (Welcome, Wallpapers, and Settings) may read and change over the
/// session bus (ShellService: GetSettings, SetSetting). Only the keys listed here, each value checked, and each change
/// applied as the shell's own Settings applies it.
/// </summary>
public static class ShellSettings
{
    private sealed record Key(Func<string> Get, Func<string, bool> Valid, Action<string> Set);

    private static bool Bool(string v) => v is "true" or "false";
    private static string B(bool b) => b ? "true" : "false";
    private const string PinPrefix = "TaskbarPin.";
    private static readonly int[] ScreenOffChoices = { 0, 1, 2, 5, 10, 15, 30, 60 };
    private static readonly int[] SleepChoices = { 0, 10, 15, 30, 60, 120 };
    private static readonly int[] FontSizes = { 11, 12, 13, 14, 15, 16, 18, 20 };
    private static readonly int[] CursorSizes = { 24, 32, 40, 48, 64, 96 };

    private static int IntValue(string v) => int.Parse(v, NumberStyles.None, CultureInfo.InvariantCulture);
    private static bool OneOf(string v, int[] choices) =>
        int.TryParse(v, NumberStyles.None, CultureInfo.InvariantCulture, out int minutes) && choices.Contains(minutes);

    private static bool InstalledOrDefault(string value, Func<List<string>> installed) =>
        value == "" || installed().Contains(value, StringComparer.Ordinal);

    private static string? Optional(string value) => value == "" ? null : value;

    private static List<string> GtkThemes() => LookAndFeel.GtkThemes().Where(t => t != "Adwaita").ToList();

    private static void ApplyFont()
    {
        LookAndFeel.ApplyShellFont();
        LookAndFeel.ApplyOtherPrograms();
    }

    private static void ApplyAppStyle()
    {
        LookAndFeel.ApplyEnvironment();
        LookAndFeel.ApplyOtherPrograms();
    }

    private static bool CanEditPin(AppInfo app) => SettingsStore.Current.AccountType != "Child" || !app.RestrictedForChild;

    private static AppInfo? PinApp(string key) => key.StartsWith(PinPrefix, StringComparison.Ordinal)
        && AppRegistry.Find(key[PinPrefix.Length..]) is { } app && CanEditPin(app) ? app : null;

    private static readonly double[] Scales = { 1.0, 1.25, 1.5, 1.75, 2.0 };

    private static readonly Dictionary<string, Key> Keys = new()
    {
        ["Theme"] = new(() => SettingsStore.Current.Theme, v => v is "Light" or "Dark" or "System",
            v => { SettingsStore.Current.Theme = v; ThemeService.Apply(); }),
        ["Accent"] = new(() => SettingsStore.Current.Accent, v => ThemeService.Accents.Any(a => a.Hex.Equals(v, StringComparison.OrdinalIgnoreCase)),
            v => { SettingsStore.Current.Accent = v.ToUpperInvariant(); ThemeService.Apply(); }),
        ["UiFont"] = new(() => SettingsStore.Current.UiFont ?? "", v => InstalledOrDefault(v, LookAndFeel.Fonts),
            v => { SettingsStore.Current.UiFont = Optional(v); ApplyFont(); }),
        ["UiFontSize"] = new(() => SettingsStore.Current.UiFontSize.ToString(CultureInfo.InvariantCulture),
            v => OneOf(v, FontSizes), v => { SettingsStore.Current.UiFontSize = IntValue(v); ApplyFont(); }),
        ["CursorTheme"] = new(() => SettingsStore.Current.CursorTheme ?? "", v => InstalledOrDefault(v, LookAndFeel.CursorThemes),
            v => { SettingsStore.Current.CursorTheme = Optional(v); LookAndFeel.ApplyPointer(); }),
        ["CursorSize"] = new(() => SettingsStore.Current.CursorSize.ToString(CultureInfo.InvariantCulture),
            v => OneOf(v, CursorSizes), v => { SettingsStore.Current.CursorSize = IntValue(v); LookAndFeel.ApplyPointer(); }),
        ["StyleOtherApps"] = new(() => B(LookAndFeel.StylesOtherPrograms), Bool,
            v => { SettingsStore.Current.StyleOtherApps = v == "true"; ApplyAppStyle(); }),
        ["GtkTheme"] = new(() => LookAndFeel.EffectiveGtkTheme(SettingsStore.Current) ?? "", v => InstalledOrDefault(v, GtkThemes),
            v => { SettingsStore.Current.GtkTheme = Optional(v); LookAndFeel.ApplyOtherPrograms(); }),
        ["IconTheme"] = new(() => LookAndFeel.EffectiveIconTheme(SettingsStore.Current) ?? "", v => InstalledOrDefault(v, LookAndFeel.IconThemes),
            v =>
            {
                SettingsStore.Current.IconTheme = Optional(v);
                LookAndFeel.ApplyOtherPrograms();
                DesktopEntries.Reload();
                AdaptiveIcons.RefreshSoon();
            }),
        ["QtStyle"] = new(() => SettingsStore.Current.QtStyle, v => v is "gtk" or "qt6ct" or "off",
            v => { SettingsStore.Current.QtStyle = v; ApplyAppStyle(); }),
        ["Fullscreen"] = new(() => B(SettingsStore.Current.Fullscreen), Bool,
            v =>
            {
                SettingsStore.Current.Fullscreen = v == "true";
                if (WindowManager.Desktop is { } desktop)
                    desktop.WindowState = SettingsStore.Current.Fullscreen ? WindowState.FullScreen : WindowState.Maximized;
            }),
        ["UiScale"] = new(() => SettingsStore.Current.UiScale.ToString(CultureInfo.InvariantCulture),
            v => double.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) && Scales.Any(s => Math.Abs(s - d) < 0.001),
            v => SettingsStore.Current.UiScale = double.Parse(v, CultureInfo.InvariantCulture)),
        ["HighContrast"] = new(() => B(SettingsStore.Current.HighContrast), Bool,
            v => { SettingsStore.Current.HighContrast = v == "true"; ThemeService.Apply(); }),
        ["ReduceMotion"] = new(() => B(SettingsStore.Current.ReduceMotion), Bool,
            v => { SettingsStore.Current.ReduceMotion = v == "true"; ThemeService.Apply(); }),
        ["Sounds"] = new(() => B(SystemSounds.Enabled), Bool,
            v => { SystemSounds.Enabled = v == "true"; if (v == "true") SystemSounds.Play("notify"); }),
        ["SoundTheme"] = new(() => SystemSounds.Theme, v => SystemSounds.Themes().Any(theme => theme.Id == v),
            v => SystemSounds.Theme = v),
        ["IsolateInput"] = new(() => B(SettingsStore.Current.IsolateInput), Bool,
            v => SettingsStore.Current.IsolateInput = v == "true"),
        ["WindowShadows"] = new(() => B(SettingsStore.Current.WindowShadows), Bool,
            v => SettingsStore.Current.WindowShadows = v == "true"),
        ["SnapAssist"] = new(() => B(SettingsStore.Current.SnapAssist), Bool,
            v => SettingsStore.Current.SnapAssist = v == "true"),
        ["PeekDesktop"] = new(() => B(SettingsStore.Current.PeekDesktop), Bool,
            v => SettingsStore.Current.PeekDesktop = v == "true"),
        ["TaskbarPreviews"] = new(() => B(SettingsStore.Current.TaskbarPreviews), Bool,
            v => SettingsStore.Current.TaskbarPreviews = v == "true"),
        ["TaskViewButton"] = new(() => B(SettingsStore.Current.TaskViewButton), Bool,
            v => SettingsStore.Current.TaskViewButton = v == "true"),
        ["TaskbarAllDesktops"] = new(() => B(SettingsStore.Current.TaskbarAllDesktops), Bool,
            v => SettingsStore.Current.TaskbarAllDesktops = v == "true"),
        ["AltTabAllDesktops"] = new(() => B(SettingsStore.Current.AltTabAllDesktops), Bool,
            v => SettingsStore.Current.AltTabAllDesktops = v == "true"),
        ["StartBanner"] = new(() => B(SettingsStore.Current.StartBanner), Bool,
            v => SettingsStore.Current.StartBanner = v == "true"),
        ["TaskbarLabels"] = new(() => B(SettingsStore.Current.TaskbarLabels), Bool,
            v => SettingsStore.Current.TaskbarLabels = v == "true"),
        ["Clock24h"] = new(() => B(SettingsStore.Current.Clock24h), Bool,
            v => SettingsStore.Current.Clock24h = v == "true"),
        ["NightLight"] = new(() => B(NightLight.On), Bool, v => NightLight.Set(v == "true")),
        ["NightLightKelvin"] = new(() => SettingsStore.Current.NightLightKelvin.ToString(CultureInfo.InvariantCulture),
            v => int.TryParse(v, NumberStyles.None, CultureInfo.InvariantCulture, out var k) && k is >= NightLight.Warmest and <= NightLight.Coolest,
            v => NightLight.SetKelvin(IntValue(v))),
        ["NightLightSchedule"] = new(() => SettingsStore.Current.NightLightSchedule, v => v is "off" or "sunset" or "hours",
            v => { SettingsStore.Current.NightLightSchedule = v; NightLight.Evaluate(); }),
        ["AutoUpdateCheck"] = new(() => B(SettingsStore.Current.AutoUpdateCheck), Bool,
            v => SettingsStore.Current.AutoUpdateCheck = v == "true"),
        // where an AppImage looks for releases: empty goes back to the build's own
        ["UpdateUrl"] = new(() => SettingsStore.Current.UpdateUrl ?? "",
            v => v == "" || (Uri.TryCreate(v, UriKind.Absolute, out var u) && u.Scheme == "https"),
            v => SettingsStore.Current.UpdateUrl = v == "" ? null : v),
        // a version skipped from the update notice: it can only be cleared
        ["SkippedVersion"] = new(() => SettingsStore.Current.SkippedVersion ?? "", v => v == "",
            _ => SettingsStore.Current.SkippedVersion = null),
        ["AccountType"] = new(() => SettingsStore.Current.AccountType, v => v is "Admin" or "Developer" or "Child",
            v => SettingsStore.Current.AccountType = v),
        ["LockWithSystemPassword"] = new(() => B(SettingsStore.Current.LockWithSystemPassword), Bool,
            v => SettingsStore.Current.LockWithSystemPassword = v == "true"),
        ["BrowserSearchEngine"] = new(() => BrowserData.Settings.SearchEngine, v => BrowserData.Engines.Any(e => e.Name == v),
            v => BrowserData.Settings.SearchEngine = v),
        ["BrowserShowBookmarksBar"] = new(() => B(BrowserData.Settings.ShowBookmarksBar), Bool,
            v => BrowserData.Settings.ShowBookmarksBar = v == "true"),
        ["BrowserRestoreSession"] = new(() => B(BrowserData.Settings.RestoreSession), Bool,
            v => BrowserData.Settings.RestoreSession = v == "true"),
        ["BrowserSaveHistory"] = new(() => B(BrowserData.Settings.SaveHistory), Bool,
            v => BrowserData.Settings.SaveHistory = v == "true"),
        ["BrowserBlockTrackers"] = new(() => B(BrowserData.Settings.BlockTrackers), Bool,
            v => BrowserData.Settings.BlockTrackers = v == "true"),
        ["BrowserBlockedSites"] = new(() => BrowserData.Settings.BlockedSites, _ => true,
            v => BrowserData.Settings.BlockedSites = v),
        ["RunAutostart"] = new(() => B(SettingsStore.Current.RunAutostart), Bool,
            v => SettingsStore.Current.RunAutostart = v == "true"),
        ["Graphics"] = new(() => SettingsStore.Current.Graphics, v => v is "auto" or "gpu" or "software",
            v => SettingsStore.Current.Graphics = v),
        ["TracePointer"] = new(() => B(SettingsStore.Current.TracePointer), Bool,
            v => SettingsStore.Current.TracePointer = v == "true"),
        ["KeyboardSwitch"] = new(() => SettingsStore.Current.KeyboardSwitch,
            v => v is "grp:alt_shift_toggle" or "grp:win_space_toggle" or "grp:ctrl_shift_toggle" or "grp:caps_toggle",
            v => { SettingsStore.Current.KeyboardSwitch = v; RegionSettings.ApplyKeyboard(); }),
        ["KeyboardCompose"] = new(() => SettingsStore.Current.KeyboardCompose, v => v is "" or "compose:ralt" or "compose:menu" or "compose:rctrl",
            v => { SettingsStore.Current.KeyboardCompose = v; RegionSettings.ApplyKeyboard(); }),
        ["KeyboardCapsLock"] = new(() => SettingsStore.Current.KeyboardCapsLock, v => v is "" or "caps:escape" or "ctrl:nocaps" or "caps:none",
            v => { SettingsStore.Current.KeyboardCapsLock = v; RegionSettings.ApplyKeyboard(); }),
        ["WaylandCompositor"] = new(() => B(SettingsStore.Current.WaylandCompositor), Bool,
            v => SettingsStore.Current.WaylandCompositor = v == "true"),
        ["WaylandApps"] = new(() => B(SettingsStore.Current.WaylandApps), Bool,
            v => SettingsStore.Current.WaylandApps = v == "true"),
        ["NativeWaylandShell"] = new(() => B(SettingsStore.Current.NativeWaylandShell), Bool,
            v => SettingsStore.Current.NativeWaylandShell = v == "true"),
        ["DoNotDisturb"] = new(() => B(Notifier.DoNotDisturb), Bool, v => Notifier.SetDoNotDisturb(v == "true")),
        ["LargeCursor"] = new(() => B(SettingsStore.Current.LargeCursor), Bool,
            v => { SettingsStore.Current.LargeCursor = v == "true"; AccessibleNames.ApplyPointerSize(); }),
        ["ScreenReaderOn"] = new(() => B(SettingsStore.Current.ScreenReaderOn),
            v => Bool(v) && ScreenReader.Installed,
            v =>
            {
                SettingsStore.Current.ScreenReaderOn = v == "true";
                if (v == "true") ScreenReader.Start();
                else _ = ScreenReader.StopAsync();
            }),
        ["ScreenOffMinutes"] = new(() => SettingsStore.Current.ScreenOffMinutes.ToString(CultureInfo.InvariantCulture),
            v => OneOf(v, ScreenOffChoices),
            v => { SettingsStore.Current.ScreenOffMinutes = IntValue(v); IdleManager.Apply(); }),
        ["SleepMinutes"] = new(() => SettingsStore.Current.SleepMinutes.ToString(CultureInfo.InvariantCulture),
            v => OneOf(v, SleepChoices),
            v => { SettingsStore.Current.SleepMinutes = IntValue(v); IdleManager.Apply(); }),
        ["LockOnScreenOff"] = new(() => B(SettingsStore.Current.LockOnScreenOff), Bool,
            v => SettingsStore.Current.LockOnScreenOff = v == "true"),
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
        var all = Keys.Where(k => !k.Key.StartsWith("Browser", StringComparison.Ordinal)).ToDictionary(k => k.Key, k => k.Value.Get());
        all["WallpaperPath"] = SettingsStore.Current.WallpaperPath ?? "";        // read-only: SetWallpaper changes it
        all["CollectionFolder"] = WallpaperService.CollectionFolder;
        all["BatteryStatus"] = SystemInfo.Battery() ?? "";
        all["ScreenReaderInstalled"] = B(ScreenReader.Installed);
        all["KeyboardUnavailable"] = OnScreenKeyboard.Program == null ? OnScreenKeyboard.WhyNot : "";
        all["SystemAuthAvailable"] = B(SystemAuth.Available);
        all["HasLockPassword"] = B(PasswordUtil.HasPassword);
        all["InRedStarComp"] = B(InputIsolation.InRedStarComp);
        all["Qt6ctInstalled"] = B(LookAndFeel.Qt6ctInstalled);
        if (!ScreenReader.Installed) all.Remove("ScreenReaderOn");
        all["OnScreenKeyboardAvailable"] = B(OnScreenKeyboard.Program != null);
        all["OnScreenKeyboardSupported"] = B(!InputIsolation.InRedStarComp);
        all["SessionManagesIdle"] = B(Autostart.IsSession);
        all["IdleInhibitors"] = string.Join(", ", IdleManager.Inhibitors);
        if (SystemInfo.BatteryInfo() is { } battery)
        {
            all["BatteryPercent"] = battery.Percent.ToString(CultureInfo.InvariantCulture);
            all["BatteryCharging"] = B(battery.Charging);
        }
        foreach (var theme in SystemSounds.Themes())
        {
            all["SoundThemeLabel." + theme.Id] = theme.Name;
            if (SystemSounds.Credit(theme.Id) is { } credit)
                all["SoundThemeCredit." + theme.Id] = credit;
        }
        foreach (var app in AppRegistry.Apps.Where(CanEditPin))
        {
            all[PinPrefix + app.Id] = B(WindowManager.IsPinned(app.Id));
            all["TaskbarPinLabel." + app.Id] = app.Name;
        }
        return all;
    }

    /// <summary>Additional data shown by the GTK Settings panels.</summary>
    public static Dictionary<string, string> Overview()
    {
        var data = Keys.Where(k => k.Key.StartsWith("Browser", StringComparison.Ordinal)).ToDictionary(k => k.Key, k => k.Value.Get());
        var current = SettingsStore.Current;
        data["NightLightFrom"] = current.NightLightFrom;
        data["NightLightTo"] = current.NightLightTo;
        data["NightLightSupported"] = B(NightLight.Supported != false);
        data["CanScheduleSunset"] = B(NightLight.NextNight(DateTime.Now) != null);
        data["BrowserSearchEngines"] = string.Join('\n', BrowserData.Engines.Select(e => e.Name));
        data["AccountName"] = Environment.UserName;
        data["ComputerName"] = Environment.MachineName;
        data["AccountType"] = current.AccountType;
        data["AvatarPath"] = current.AvatarPath ?? "";
        data["InstalledVersion"] = AppVersion.Current.Display;
        data["InstallKind"] = AppVersion.KindName(AppVersion.Kind);
        data["SelfUpdating"] = B(UpdateChecker.SelfUpdating);
        data["HasUpdateFeed"] = B(UpdateChecker.SelfUpdating && UpdateChecker.FeedUrl() != null);
        data["LastUpdateCheck"] = current.LastUpdateCheck?.ToString("g", CultureInfo.CurrentCulture) ?? "";
        return data;
    }

    /// <summary>The accents to choose from, "Name\t#RRGGBB" each.</summary>
    public static string[] Accents() => ThemeService.Accents.Select(a => a.Name + "\t" + a.Hex).ToArray();

    public static string[] AppearanceChoices() => LookAndFeel.Fonts().Select(name => "UiFont\t" + name)
        .Concat(LookAndFeel.CursorThemes().Select(name => "CursorTheme\t" + name))
        .Concat(GtkThemes().Select(name => "GtkTheme\t" + name))
        .Concat(LookAndFeel.IconThemes().Select(name => "IconTheme\t" + name)).ToArray();

    /// <summary>Null when the change may be made, else why not (public for the tests).</summary>
    public static string? Check(string key, string value)
    {
        if (Keys.TryGetValue(key, out var k))
            return k.Valid(value) ? null : "not a value " + key + " takes";
        if (PinApp(key) != null) return Bool(value) ? null : "expected true or false";
        return "no such setting";
    }

    /// <summary>Makes a checked change (on the UI thread), saves, and tells the shell's windows.</summary>
    public static void Set(string key, string value)
    {
        if (Check(key, value) != null) return;
        if (PinApp(key) is { } app)
        {
            if (WindowManager.IsPinned(app.Id) != (value == "true")) WindowManager.TogglePin(app.Id);
            return;
        }
        if (key == "DoNotDisturb")
        {
            Keys[key].Set(value);
            return;
        }
        Keys[key].Set(value);
        if (key.StartsWith("Browser", StringComparison.Ordinal))
        {
            BrowserData.Save();
            BrowserData.FlushNow();
            return;
        }
        SettingsStore.Save();
        WindowManager.RaiseChanged();
    }
}
