// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Linq;
using Avalonia.Threading;

namespace RedStarOS.Services;

/// <summary>
/// The shell's small apps that have moved to Vala and GTK 4 (utilities/, ROADMAP 5), each its own program now:
/// Calculator, Clock, Notes, Voice Memos, Image Viewer, Camera, Screenshot, Screen Recorder, Calendar, Task Manager,
/// Disks, Software, Terminal, Files, Studio, and the games
/// Ping Pong, Blocks, Mahjongg and Gems. The shell
/// starts them and shows their windows as its own apps (their icon, their pinned button), by the application id each
/// window carries. They ask things of the shell through <see cref="ShellService"/>.
/// </summary>
public static class Utilities
{
    /// <summary>The shell's app id, the program, and the GTK application id its windows carry.</summary>
    public static readonly (string Id, string Program, string WindowId)[] All =
    {
        ("calculator", "crimson-calculator", "org.redstaros.Calculator"),
        ("clock", "crimson-clock", "org.redstaros.Clock"),
        ("notes", "crimson-notes", "org.redstaros.Notes"),
        ("voicememos", "crimson-voice-memos", "org.redstaros.VoiceMemos"),
        ("imageviewer", "crimson-image-viewer", "org.redstaros.ImageViewer"),
        ("camera", "crimson-camera", "org.redstaros.Camera"),
        ("screenshot", "crimson-screenshot", "org.redstaros.Screenshot"),
        ("recorder", "crimson-screen-recorder", "org.redstaros.ScreenRecorder"),
        ("calendar", "crimson-calendar", "org.redstaros.Calendar"),
        ("pong", "crimson-pong", "org.redstaros.Pong"),
        ("blocks", "crimson-blocks", "org.redstaros.Blocks"),
        ("mahjongg", "crimson-mahjongg", "org.redstaros.Mahjongg"),
        ("gems", "crimson-gems", "org.redstaros.Gems"),
        ("taskmgr", "crimson-task-manager", "org.redstaros.TaskManager"),
        ("disks", "crimson-disks", "org.redstaros.Disks"),
        ("software", "crimson-software", "org.redstaros.Software"),
        ("terminal", "crimson-terminal", "org.redstaros.Terminal"),
        ("files", "crimson-files", "org.redstaros.Files"),
        ("studio", "crimson-studio", "org.redstaros.Studio"),
        ("settings", "crimson-settings", "org.redstaros.Settings"),
        ("welcome", "crimson-welcome", "org.redstaros.Welcome"),
        ("wallpaper", "crimson-wallpaper", "org.redstaros.Wallpaper"),
        ("messenger", "crimson-messenger", "org.redstaros.Messenger"),
        ("video", "crimson-video", "org.redstaros.Video"),
        ("cdplayer", "crimson-music", "org.redstaros.Music"),
        ("sheets", "crimson-sheets", "org.redstaros.Sheets"),
        ("slides", "crimson-slides", "org.redstaros.Slides"),
        ("paint", "crimson-paint", "org.redstaros.Paint"),
        ("writer", "crimson-writer", "org.redstaros.Writer"),  // and in the background from sign-in  // opened from Settings and the desktop's menu      // not on the Start menu: shown once, and from Settings
    };

    /// <summary>The program: next to the shell first (a build tree, the AppImage), then on PATH.</summary>
    public static string? ProgramPath(string program)
    {
        foreach (var dir in new[] { AppContext.BaseDirectory, System.IO.Path.GetDirectoryName(Environment.ProcessPath ?? "") ?? "" })
            if (dir.Length > 0 && System.IO.File.Exists(System.IO.Path.Combine(dir, program))) return System.IO.Path.Combine(dir, program);
        return ProcessUtil.Which(program);
    }

    /// <summary>Starts it, with files for it to open (Image Viewer: a picture) or options (Software: --search, --updates).
    /// A running one takes them over.</summary>
    public static void Launch(string id, params string[] files)
    {
        var u = All.FirstOrDefault(a => a.Id == id);
        if (u.Program == null) return;
        if (ProgramPath(u.Program) is { } path && ProcessUtil.StartDetached(path, files)) return;
        var name = AppRegistry.Find(id)?.Name ?? id;
        Dispatcher.UIThread.Post(() => Notifier.Show(name,
            $"{name} isn't installed ({u.Program}). It comes with the crimson-banner-shell package; from the source tree, build it with {(id == "software" ? "software" : "utilities")}/build.sh.", id));
    }

    /// <summary>The shell's app a window belongs to, by the id it carries (Wayland's app id, X11's class), or null.</summary>
    public static string? AppFor(string instance, string cls)
    {
        foreach (var u in All)
            if (Eq(instance, u.WindowId) || Eq(cls, u.WindowId) || Eq(instance, u.Program) || Eq(cls, u.Program)) return u.Id == "wallpaper" ? "settings" : u.Id;   // Wallpapers counts as Settings
        return null;
    }

    private static bool Eq(string a, string b) => string.Equals(a, b, StringComparison.OrdinalIgnoreCase);
}
