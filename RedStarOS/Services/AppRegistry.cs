using System;
using System.Collections.Generic;
using System.Linq;
using Avalonia.Controls;
using RedStarOS.Views;

namespace RedStarOS.Services;

/// <summary>
/// One entry per built-in app. Either <paramref name="Create"/> builds a window, or
/// <paramref name="Run"/> starts something else (such as Red Star Online, its own program).
/// </summary>
public sealed record AppInfo(
    string Id,
    string Name,
    string Category,
    Func<Window>? Create,
    bool RestrictedForChild = false,
    Action? Run = null)
{
    public void Start()
    {
        if (Run != null) Run();
        else if (Create != null) WindowManager.Open(Create(), Id);
    }
}

public static class AppRegistry
{
    public static readonly IReadOnlyList<AppInfo> Apps = new List<AppInfo>
    {
        new("studio",      "Studio",             "RSOffice",    () => new StudioWindow()),
        new("writer",      "Writer",             "RSOffice",    () => new RichWriterWindow(), false, () => WriterLauncher.Launch()),
        new("sheets",      "Sheets",             "RSOffice",    () => new SpreadsheetWindow()),
        new("slides",      "Slides",             "RSOffice",    () => new SlidesWindow()),
        new("pong",        "Ping Pong",          "RSGames",     () => new PongWindow()),
        new("blocks",      "Blocks",             "RSGames",     () => new BlocksWindow()),
        new("mahjongg",    "Mahjongg",           "RSGames",     () => new MahjonggWindow()),
        new("gems",        "Gems",               "RSGames",     () => new GemsWindow()),
        new("online",      "Crimson Online",     "RSOnline",    null, true, () => BrowserLauncher.Launch()),
        new("messenger",   "Messenger",          "RSOnline",    () => new MessengerWindow(), true),
        new("video",       "Video",              "RSMedia",     null, false, () => VideoLauncher.Launch()),
        new("cdplayer",    "Music",              "RSMedia",     null, false, () => CdPlayerLauncher.Launch()),
        new("terminal",    "Terminal",           "RSUtilities", null, true, () => TerminalLauncher.Launch()),
        new("files",       "File Manager",       "RSUtilities", () => new FileManagerWindow()),
        new("calculator",  "Calculator",         "RSUtilities", null, false, () => Utilities.Launch("calculator")),
        new("notes",       "Notes",              "RSUtilities", null, false, () => Utilities.Launch("notes")),
        new("imageviewer", "Image Viewer",       "RSUtilities", null, false, () => Utilities.Launch("imageviewer")),
        new("camera",      "Camera",             "RSUtilities", null, false, () => Utilities.Launch("camera")),
        new("screenshot",  "Screenshot",         "RSUtilities", null, false, () => Utilities.Launch("screenshot")),
        new("disks",         "Disks",              "RSUtilities", () => new DisksWindow()),
        new("recorder",    "Screen Recorder",    "RSMedia",     null, false, () => Utilities.Launch("recorder")),
        new("voicememos",  "Voice Memos",        "RSMedia",     null, false, () => Utilities.Launch("voicememos")),
        new("paint",       "Paint",              "RSMedia",     () => new PaintWindow()),
        new("clock",       "Clock",              "RSUtilities", null, false, () => Utilities.Launch("clock")),
        new("software",    "Software",           "System",      () => new SoftwareWindow()),
        new("taskmgr",     "Task Manager",       "System",      () => new TaskManagerWindow()),
        new("calendar",    "Calendar",           "RSUtilities", null, false, () => Utilities.Launch("calendar")),
        new("settings",    "System Settings",    "System",      () => new SettingsWindow()),
    };

    // Which app a window belongs to (icon + taskbar pinning). Settings sub-dialogs count as Settings.
    private static readonly Dictionary<string, string> WindowApps = new()
    {
        ["BlocksWindow"] = "blocks", ["MahjonggWindow"] = "mahjongg", ["GemsWindow"] = "gems",
        ["DisksWindow"] = "disks", ["SoftwareWindow"] = "software",
        ["StudioWindow"] = "studio", ["VideoWindow"] = "video", ["CdPlayerWindow"] = "cdplayer", ["RichWriterWindow"] = "writer", ["TerminalWindow"] = "terminal", ["SpreadsheetWindow"] = "sheets", ["SlidesWindow"] = "slides", ["SlideShowWindow"] = "slides", ["SheetChartWindow"] = "sheets",
        ["PongWindow"] = "pong", ["MessengerWindow"] = "messenger", ["FileManagerWindow"] = "files",
        ["PaintWindow"] = "paint", ["TaskManagerWindow"] = "taskmgr", ["SettingsWindow"] = "settings",
        ["WallpaperPickerWindow"] = "settings"
    };

    public static string? IdForWindow(Window w) =>
        WindowApps.TryGetValue(w.GetType().Name, out var id) ? id : null;

    public static AppInfo? Find(string id) => Apps.FirstOrDefault(a => a.Id == id);

    public static void Launch(string id) => Find(id)?.Start();
}
