// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using Avalonia.Threading;
using RedStarOS.Views;

namespace RedStarOS.Services;

/// <summary>
/// The shell's small panels, moved to Vala and GTK 4 (utilities/src/panels.vala, the program crimson-panels): Quick
/// the sidebar (Quick Settings, the clock's calendar and the notifications in one), the clipboard history and
/// Ctrl+Alt+Delete's menu. The
/// shell starts the program with the panel and where it goes; the panel asks the shell, over org.redstaros.Shell, for
/// what it shows (<see cref="State"/>, <see cref="NotificationRows"/>, <see cref="ClipboardRows"/>) and to do the
/// things on it (<see cref="Perform"/>, <see cref="Clipboard"/>), and hears PanelsChanged when its list changes.
/// </summary>
public static class Panels
{
    public const string Program = "crimson-panels";

    /// <summary>The panels crimson-panels draws.</summary>
    public static readonly string[] Names = { "sidebar", "clipboard", "power" };

    /// <summary>What a panel may ask the shell to do: nothing else is done.</summary>
    public static readonly string[] Actions =
    {
        "theme", "dnd", "nightlight", "wallpaper-next", "task-view", "screenshot", "settings", "network-settings",
        "clipboard", "lock", "logoff", "restart", "shutdown", "taskmgr", "calendar", "clear-notifications",
    };

    /// <summary>What the clipboard history may be asked to do.</summary>
    public static readonly string[] ClipboardOps = { "use", "pin", "remove", "clear", "pause", "resume" };

    /// <summary>Opens a panel: its right edge at <paramref name="anchor"/> (screen x, just above the taskbar), or
    /// centred on the screen when 0 (Ctrl+Alt+Delete's menu); <paramref name="height"/>, when not 0, the height it
    /// fills (the sidebar). Opening the one that's open closes it.</summary>
    public static void Open(string panel, int anchor = 0, int height = 0)
    {
        if (!Names.Contains(panel)) return;
        var path = Utilities.ProgramPath(Program);
        if (path != null && ProcessUtil.StartDetached(path, Arguments(panel, anchor, height))) return;
        Dispatcher.UIThread.Post(() => Notifier.Show("Crimson Banner OS",
            $"The shell's panels aren't installed ({Program}). They come with the crimson-banner-shell package; from the source tree, build them with utilities/build.sh."));
    }

    /// <summary>The arguments the shell starts the program with (public for the tests).</summary>
    public static string[] Arguments(string panel, int anchor, int height = 0) => height > 0
        ? new[] { panel, "--at", anchor.ToString(CultureInfo.InvariantCulture), "--height", height.ToString(CultureInfo.InvariantCulture) }
        : new[] { panel, "--at", anchor.ToString(CultureInfo.InvariantCulture) };

    /// <summary>Everything Quick Settings shows, as text (the UI thread's).</summary>
    public static Dictionary<string, string> State(DateTime now)
    {
        var s = SettingsStore.Current;
        string Bool(bool b) => b ? "true" : "false";
        var battery = SystemInfo.BatteryInfo();
        var kind = SystemInfo.ConnectionKind();
        return new Dictionary<string, string>
        {
            ["user"] = Environment.UserName,
            ["host"] = Environment.MachineName,
            ["avatar"] = s.AvatarPath is { Length: > 0 } a && System.IO.File.Exists(a) ? a : "",
            ["dark"] = Bool(ThemeService.IsDark),
            ["dnd"] = Bool(Notifier.DoNotDisturb),
            ["nightlight"] = Bool(NightLight.On),
            ["nightlight-status"] = NightLight.Status(now),
            ["desktops"] = VirtualDesktops.Count.ToString(CultureInfo.InvariantCulture),
            ["network-kind"] = kind,
            ["network"] = kind == "offline" ? "Not connected" : SystemInfo.NetworkSummary(),
            ["battery"] = battery == null ? "" : battery.Percent.ToString(CultureInfo.InvariantCulture),
            ["charging"] = Bool(battery?.Charging == true),
            ["session"] = Bool(ShellActions.IsSession),
            ["clock24h"] = Bool(s.Clock24h),
            ["accent"] = ThemeService.AccentHex,
            ["unread"] = Notifier.Unread.ToString(CultureInfo.InvariantCulture),
        };
    }

    /// <summary>The notification centre's rows, newest first: when (Unix seconds), title (with its app's name), text,
    /// app id (or ""). Reading them marks them read.</summary>
    public static object[] NotificationRows()
    {
        var rows = Notifier.History.Select(n =>
        {
            var app = n.AppId != null ? AppRegistry.Find(n.AppId) : null;
            var title = app != null && app.Name != n.Title ? $"{app.Name} · {n.Title}" : n.Title;
            return (object)new object[] { new DateTimeOffset(n.When).ToUnixTimeSeconds(), title, n.Message, n.AppId ?? "" };
        }).ToArray();
        Notifier.MarkAllRead();
        return rows;
    }

    /// <summary>The clipboard history, pinned first: (text, pinned).</summary>
    public static object[] ClipboardRows() =>
        ClipboardHistory.Items.OrderByDescending(ClipboardHistory.IsPinned)
            .Select(t => (object)new object[] { t, ClipboardHistory.IsPinned(t) }).ToArray();

    public static void Clipboard(string op, string text)
    {
        switch (op)
        {
            case "use": if (ClipboardHistory.Items.Contains(text)) ClipboardHistory.Use(text); break;
            case "pin": if (ClipboardHistory.Items.Contains(text)) ClipboardHistory.TogglePin(text); break;
            case "remove": ClipboardHistory.Remove(text); break;
            case "clear": ClipboardHistory.Clear(); break;
            case "pause": ClipboardHistory.Paused = true; Changed?.Invoke("clipboard"); break;
            case "resume": ClipboardHistory.Paused = false; Changed?.Invoke("clipboard"); break;
        }
    }

    /// <summary>Raised when a panel's list changes ("notifications", "clipboard"); the shell's bus sends it on.</summary>
    public static event Action<string>? Changed;

    internal static void Watch()
    {
        Notifier.Changed += () => Changed?.Invoke("notifications");
        ClipboardHistory.Changed += () => Changed?.Invoke("clipboard");
    }

    /// <summary>Does what a panel asked (one of <see cref="Actions"/>), on the UI thread.</summary>
    public static void Perform(string action)
    {
        switch (action)
        {
            case "theme": ShellActions.ToggleTheme(); break;
            case "dnd": Notifier.SetDoNotDisturb(!Notifier.DoNotDisturb); break;
            case "nightlight": NightLight.Toggle(); break;
            case "wallpaper-next": WallpaperService.Next(); break;
            case "task-view": TaskViewWindow.Toggle(); break;
            case "screenshot": Utilities.Launch("screenshot"); break;
            case "settings": ShellActions.OpenSettings(); break;
            case "network-settings": SettingsLauncher.OpenPage("Wi-Fi & Network"); break;
            case "clipboard": (WindowManager.Desktop as DesktopWindow)?.Bar.ShowClipboard(); break;
            case "lock": ShellActions.Lock(); break;
            case "logoff": ShellActions.LogOff(); break;
            case "restart": ShellActions.Restart(); break;
            case "shutdown": ShellActions.Shutdown(); break;
            case "taskmgr": AppRegistry.Launch("taskmgr"); break;
            case "calendar": AppRegistry.Launch("calendar"); break;
            case "clear-notifications": Notifier.Clear(); break;
        }
    }
}
