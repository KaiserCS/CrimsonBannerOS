// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using Avalonia.Threading;
using RedStarOS.Services.DBus;
using RedStarOS.Views;

namespace RedStarOS.Services;

/// <summary>
/// What the apps that left the shell (utilities/: Image Viewer, Screenshot, Camera…) still ask of it, on the session
/// bus as org.redstaros.Shell at /org/redstaros/Shell: open one of its apps (Paint with a picture, Files with a
/// folder), open a file in its Crimson Banner app, set the wallpaper, play one of its sounds, look at the Start
/// menu's programs again (Software installed or removed one), Studio's recent documents (listed, added, cleared), and
/// for Welcome its settings (ShellSettings: read, and changed one checked key at a time) and browser imports. Only the person's own
/// programs reach their session bus, and each call does what they could do by hand.
/// </summary>
public static class ShellService
{
    public const string Name = "org.redstaros.Shell", ObjectPath = "/org/redstaros/Shell", Iface = "org.redstaros.Shell";

    private static readonly HashSet<string> LegacySettingsPages = new(StringComparer.Ordinal)
    {
        "Wi-Fi & Network", "Bluetooth", "Displays", "Printers", "Users", "Crimson Online", "Account", "Software Updates"
    };

    private static DBusConnection? _bus;
    internal static bool SettingsAvailable { get; private set; }

    public static async void Start()
    {
        if (_bus != null || DBusConnection.SessionAddress() == null) return;
        try
        {
            var bus = await DBusConnection.ConnectAsync();
            bus.MethodCall = m => OnCall(bus, m);
            bus.Closed += () => { _bus = null; SettingsAvailable = false; };
            _bus = bus;
            uint got = await bus.RequestNameAsync(Name);
            SettingsAvailable = got is 1 or 4;
            Console.Error.WriteLine(got is 1 or 4 ? "shell: the utilities can reach the shell (org.redstaros.Shell)"
                                                  : "shell: another Crimson Banner shell answers org.redstaros.Shell");
        }
        catch (Exception ex)
        {
            _bus = null;
            Console.Error.WriteLine("shell: org.redstaros.Shell unavailable: " + ex.Message);
        }
    }

    /// <summary>What a call asks for, checked (public for the tests): null when it's fine, else why not.</summary>
    public static string? Check(string member, IReadOnlyList<object> body)
    {
        string? First() => body.Count > 0 ? body[0] as string : null;
        switch (member)
        {
            case "OpenApp":
                if (First() is not { Length: > 0 } id || AppRegistry.Find(id) == null) return "no such app";
                var paths = body.Count > 1 ? (body[1] as List<object>)?.OfType<string>().ToList() : null;
                if (paths != null && paths.Any(p => !Path.IsPathRooted(p))) return "paths must be absolute";
                return null;
            case "ShowOnScreenKeyboard":
                if (body.Count != 0) return "expected no arguments";
                return OnScreenKeyboard.Program != null ? null : "the on-screen keyboard is unavailable";
            case "ShowTaskView":
            case "ShowWelcome":
            case "AppearanceChoices":
            case "InstalledApps":
            case "DefaultAppKinds":
            case "StartupEntries":
            case "DiagnosticsData":
            case "OpenLogsFolder":
            case "ClearDiagnosticLogs":
            case "KeyboardLayouts":
            case "SetLoginKeyboard":
            case "NetworkInterfaces":
            case "UserAccounts":
            case "CheckShellUpdate":
            case "SettingsOverview":
            case "LockScreen":
            case "Suspend":
                return body.Count == 0 ? null : "expected no arguments";
            case "OpenFile":
            case "SetWallpaper":
                return First() is not { } p2 ? "no path" : p2 == "" || (Path.IsPathRooted(p2) && File.Exists(p2)) ? null : "no such file";   // "": the default
            case "PreviewSound":
                return SystemSounds.Events.Any(sound => sound.Event == First()) ? null : "no such system sound";
            case "PlaySound":
                return First() is { Length: > 0 } ? null : "no sound named";
            case "ReloadApps":
            case "RecentDocuments":
            case "ClearRecentDocuments":
                return null;
            case "AddRecentDocument":
                return First() is { Length: > 0 } p3 && Path.IsPathRooted(p3) ? null : "paths must be absolute";
            case "SettingsPages":
            case "AppearanceOptions":
                return body.Count == 0 ? null : "expected no arguments";
            case "OpenSettingsDetails":
            case "OpenSettingsPage":
                return body.Count == 1 && First() is { } destination && SettingsWindow.HasPage(destination) ? null : "no such settings page";
            case "OpenSettingsUtility":
                return body.Count == 1 && First() is "welcome" or "wallpaper" or "shortcuts" or "keyboard" or "task-view" ? null : "unknown settings utility";
            case "GetSettings":
            case "Accents":
            case "BrowserSources":
                return null;
            case "SetSetting":
                return body.Count == 2 && body[0] is string key && body[1] is string value
                    ? ShellSettings.Check(key, value) : "expected a key and value";
            case "SetDefaultApp":
                return body.Count == 3 && First() is { Length: > 0 } && body[1] is string { Length: > 0 } && body[2] is bool
                    ? null : "expected a file type, program and preference for other apps";
            case "SetStartupEntry":
                return body.Count == 2 && First() is "add" or "remove" or "enable" or "disable" && body[1] is string { Length: > 0 }
                    ? null : "expected a startup operation and program";
            case "SetKeyboardLayouts":
                return body.Count == 1 && body[0] is List<object> layouts && layouts.All(v => v is string { Length: > 0 })
                    ? null : "expected a list of keyboard layouts";
            case "ExportDiagnostics":
                return body.Count == 1 && First() is { } folder && Path.IsPathRooted(folder) && Directory.Exists(folder)
                    ? null : "expected an existing folder";
            case "OpenLegacySettingsPage":
                return body.Count == 1 && First() is { } page && LegacySettingsPages.Contains(page)
                    ? null : "no such settings panel";
            case "SetNightLightHours":
                return body.Count == 2 && First() is { } from && body[1] is string to && ValidClock(from) && ValidClock(to)
                    ? null : "expected two times in HH:mm format";
            case "SetProfilePhoto":
                return body.Count == 1 && First() is { } photo && Path.IsPathFullyQualified(photo) && File.Exists(photo)
                    ? null : "expected a local profile photo";
            case "ImportBrowser":
                return First() is { Length: > 0 } dir && BrowserImport.Detect().Any(s => s.ProfileDir == dir) ? null : "no such browser profile";
        }
        return "unknown";
    }

    private static bool OnCall(DBusConnection bus, Message m)
    {
        if (m.Path != ObjectPath) return false;
        if (m.Member == "Introspect" && m.Interface is "org.freedesktop.DBus.Introspectable" or null)
        {
            bus.Reply(m, "s", Introspection);
            return true;
        }
        if (m.Member == "Ping" && m.Interface == "org.freedesktop.DBus.Peer") { bus.Reply(m); return true; }
        if (m.Interface is not (Iface or null) || m.Member is not ("OpenApp" or "OpenFile" or "SetWallpaper" or "PlaySound" or "PreviewSound" or "ReloadApps"
                                                                  or "RecentDocuments" or "AddRecentDocument" or "ClearRecentDocuments"
                                                                  or "GetSettings" or "Accents" or "SetSetting" or "BrowserSources" or "ImportBrowser"
                                                                  or "LockScreen" or "Suspend" or "ShowOnScreenKeyboard" or "ShowTaskView"
                                                                  or "ShowWelcome" or "AppearanceChoices" or "InstalledApps" or "DefaultAppKinds"
                                                                  or "StartupEntries" or "SetDefaultApp" or "SetStartupEntry"
                                                                  or "DiagnosticsData" or "ExportDiagnostics" or "OpenLogsFolder" or "ClearDiagnosticLogs"
                                                                  or "KeyboardLayouts" or "SetKeyboardLayouts" or "SetLoginKeyboard"
                                                                  or "SettingsPages" or "AppearanceOptions" or "OpenSettingsPage" or "OpenSettingsDetails" or "OpenSettingsUtility"
                                                                  or "OpenLegacySettingsPage" or "SetNightLightHours" or "SetProfilePhoto"
                                                                  or "NetworkInterfaces" or "UserAccounts" or "CheckShellUpdate" or "SettingsOverview")) return false;
        var body = m.Body.ToList();
        if (Check(m.Member, body) is { } why)
        {
            bus.ReplyError(m, "org.freedesktop.DBus.Error.InvalidArgs", why);
            return true;
        }
        var arg = body.Count > 0 ? body[0] as string ?? "" : "";
        var paths = body.Count > 1 ? (body[1] as List<object>)?.OfType<string>().ToList() ?? new() : new List<string>();
        if (m.Member == "RecentDocuments")                 // Studio's list: documents, spreadsheets, presentations
        {
            bus.Reply(m, "as", (object)RecentDocs.List(40).ToArray());
            return true;
        }
        switch (m.Member)                                  // Welcome (and later Settings): the shell's settings
        {
            case "GetSettings": bus.Reply(m, "a{ss}", ShellSettings.All()); return true;
            case "SettingsOverview": return ReplyOnUi(bus, m, () => bus.Reply(m, "a{ss}", ShellSettings.Overview()));
            case "Accents": bus.Reply(m, "as", (object)ShellSettings.Accents()); return true;
            case "SettingsPages":
                bus.Reply(m, "as", (object)SettingsWindow.PageDirectory());
                return true;
            case "AppearanceOptions":
                return ReplyOnUi(bus, m, () => bus.Reply(m, "as", (object)ShellSettings.AppearanceChoices().Concat(
                    SystemSounds.Themes().Select(t => "SoundTheme\t" + t.Id + "\t" + t.Name)).ToArray()));
            case "AppearanceChoices":
                return ReplyOnUi(bus, m, () => bus.Reply(m, "as", (object)ShellSettings.AppearanceChoices()));
            case "InstalledApps":
                return ReplyOnUi(bus, m, () => bus.Reply(m, "a(ss)", (object)SettingsApplications.Installed()));
            case "DefaultAppKinds":
                return ReplyOnUi(bus, m, () => bus.Reply(m, "a(ssss)", (object)SettingsApplications.Defaults()));
            case "StartupEntries":
                return ReplyOnUi(bus, m, () => bus.Reply(m, "a(sssbbb)", (object)SettingsApplications.Startup()));
            case "DiagnosticsData":
                _ = Task.Run(() => ReplyOrError(bus, m, () => bus.Reply(m, "sss",
                    string.Join('\n', Diagnostics.SystemFacts().Select(f => f.Key + ": " + f.Value)),
                    Diagnostics.Tail(Diagnostics.CrashLog, 60).Trim(),
                    Diagnostics.Tail(AppPaths.ConfigFile("browser.log"), 60).Trim())));
                return true;
            case "ExportDiagnostics":
                _ = Task.Run(() => ReplyOrError(bus, m, () => bus.Reply(m, "s", Diagnostics.Export(arg))));
                return true;
            case "OpenLogsFolder":
                return ReplyOnUi(bus, m, () => { FilesLauncher.Open(AppPaths.ConfigDir); bus.Reply(m); });
            case "OpenLegacySettingsPage":
                return ReplyOnUi(bus, m, () => { SettingsWindow.OpenLegacyPage(arg); bus.Reply(m); });
            case "SetNightLightHours":
                return ReplyOnUi(bus, m, () =>
                {
                    SettingsStore.Current.NightLightFrom = arg;
                    SettingsStore.Current.NightLightTo = (string)body[1];
                    SettingsStore.Save();
                    NightLight.Evaluate();
                    bus.Reply(m);
                });
            case "SetProfilePhoto":
                return ReplyOnUi(bus, m, () => bus.Reply(m, "s", SaveProfilePhoto(arg)));
            case "NetworkInterfaces":
                _ = Task.Run(() => ReplyOrError(bus, m, () => bus.Reply(m, "a(ssssb)",
                    (object)SystemInfo.NetworkInterfaces().Select(n => new object[] { n.Name, n.Type, n.Ipv4, n.Mac, n.Up }).ToArray())));
                return true;
            case "UserAccounts":
                _ = Task.Run(async () =>
                {
                    try
                    {
                        if (!await UserAccounts.AvailableAsync()) throw new InvalidOperationException("AccountsService is unavailable.");
                        var accounts = await UserAccounts.ListAsync();
                        bus.Reply(m, "a(ssbb)", (object)accounts.Select(a => new object[] { a.UserName, a.RealName, a.Admin, a.IsMe }).ToArray());
                    }
                    catch (Exception ex) { bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", ex.Message); }
                });
                return true;
            case "CheckShellUpdate":
                Dispatcher.UIThread.Post(async () =>
                {
                    try
                    {
                        if (!UpdateChecker.SelfUpdating) throw new InvalidOperationException("Crimson Banner OS updates with the system packages.");
                        var result = await UpdateChecker.CheckAsync();
                        if (result.Error is { } error) throw new InvalidOperationException(error);
                        SettingsStore.Current.LastUpdateCheck = DateTime.Now;
                        SettingsStore.Save();
                        bus.Reply(m, "s", result.Newer ? $"Crimson Banner OS {result.Latest} is available." : UpdateChecker.UpToDateText(result.Latest));
                    }
                    catch (Exception ex) { bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", ex.Message); }
                });
                return true;
            case "ClearDiagnosticLogs":
                return ReplyOnUi(bus, m, () => { Diagnostics.ClearLogs(); bus.Reply(m); });
            case "KeyboardLayouts":
                return ReplyOnUi(bus, m, () => bus.Reply(m, "a(ssa(ss))as",
                    RegionSettings.Layouts().Select(l => new object[] { l.Code, l.Name,
                        l.Variants.Select(v => new object[] { v.Variant, v.Name }).ToArray() }).ToArray(),
                    SettingsStore.Current.KeyboardLayouts.ToArray()));
            case "SetKeyboardLayouts":
                return ReplyOnUi(bus, m, () => { RegionSettings.SetLayouts(((List<object>)body[0]).Cast<string>()); bus.Reply(m); });
            case "SetLoginKeyboard":
                Dispatcher.UIThread.Post(async () =>
                {
                    try
                    {
                        var (codes, variants, options) = RegionSettings.Xkb(SettingsStore.Current);
                        var error = codes.Length == 0 ? "Add a layout first."
                            : await RegionSettings.RunAsync("localectl", "set-x11-keymap", codes, "", variants, options);
                        if (error == null) bus.Reply(m);
                        else bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", error);
                    }
                    catch (Exception ex) { bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", ex.Message); }
                });
                return true;
            case "SetDefaultApp":
                return ReplyOnUi(bus, m, () =>
                {
                    SettingsApplications.SetDefault(arg, (string)body[1], (bool)body[2]);
                    bus.Reply(m);
                });
            case "SetStartupEntry":
                return ReplyOnUi(bus, m, () =>
                {
                    SettingsApplications.SetStartup(arg, (string)body[1]);
                    bus.Reply(m);
                });
            case "SetSetting":
                return ReplyOnUi(bus, m, () =>
                {
                    ShellSettings.Set(arg, body.Count > 1 ? body[1] as string ?? "" : "");
                    bus.Reply(m);
                });
            case "PreviewSound":
                try
                {
                    if (SystemSounds.FileFor(arg, SystemSounds.Theme) is { } file && SystemSounds.PlayFile(file))
                        bus.Reply(m);
                    else
                        bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", "No sound or player is available");
                }
                catch (Exception ex) { bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", ex.Message); }
                return true;
            case "BrowserSources":
                bus.Reply(m, "as", (object)BrowserImport.Detect().Select(s => s.Name + "\t" + s.Kind + "\t" + s.ProfileDir).ToArray());
                return true;
            case "ImportBrowser":
            {
                var src = BrowserImport.Detect().First(s => s.ProfileDir == arg);
                bool marks = body.Count > 1 && body[1] is true, history = body.Count > 2 && body[2] is true;
                _ = Task.Run(async () =>
                {
                    try
                    {
                        var r = await BrowserImport.ImportAsync(src, marks, history);
                        bus.Reply(m, "iis", r.Bookmarks, r.History, r.Note ?? "");
                    }
                    catch (Exception ex) { bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", ex.Message); }
                });
                return true;
            }
        }
        bus.Reply(m);
        Dispatcher.UIThread.Post(() =>
        {
            try
            {
                switch (m.Member)
                {
                    case "OpenSettingsUtility":
                        if (arg == "shortcuts") Utilities.Launch("welcome", "--shortcuts");
                        else if (arg == "keyboard") OnScreenKeyboard.Toggle();
                        else if (arg == "task-view") TaskViewWindow.Toggle();
                        else Utilities.Launch(arg);
                        break;
                    case "OpenSettingsPage": SettingsWindow.OpenPage(arg); break;
                    case "OpenSettingsDetails": SettingsWindow.OpenLegacyPage(arg); break;
                    case "OpenApp": OpenApp(arg, paths); break;
                    case "OpenFile": FileOpener.Open(arg); break;
                    case "SetWallpaper": WallpaperService.Set(arg == "" ? null : arg); break;
                    case "PlaySound": SystemSounds.Play(arg); break;
                    case "LockScreen": ShellActions.Lock(); break;
                    case "ShowOnScreenKeyboard": OnScreenKeyboard.Toggle(); break;
                    case "ShowTaskView": TaskViewWindow.Toggle(); break;
                    case "ShowWelcome": Utilities.Launch("welcome"); break;
                    case "Suspend": ShellActions.Suspend(); break;
                    case "ReloadApps": DesktopEntries.Reload(); break;     // Software installed or removed a program
                    case "AddRecentDocument": RecentDocs.Add(arg); break;
                    case "ClearRecentDocuments": RecentDocs.Clear(); break;
                }
            }
            catch (Exception ex) { Console.Error.WriteLine($"shell: {m.Member} failed: {ex.Message}"); }
        });
        return true;
    }

    private static bool ReplyOnUi(DBusConnection bus, Message call, Action reply)
    {
        Dispatcher.UIThread.Post(() => ReplyOrError(bus, call, reply));
        return true;
    }

    private static void ReplyOrError(DBusConnection bus, Message call, Action reply)
    {
        try { reply(); }
        catch (Exception ex) { bus.ReplyError(call, "org.freedesktop.DBus.Error.Failed", ex.Message); }
    }

    private static bool ValidClock(string value) => TimeOnly.TryParseExact(value, "HH:mm", CultureInfo.InvariantCulture, DateTimeStyles.None, out _);

    private static string SaveProfilePhoto(string path)
    {
        using var source = File.OpenRead(path);
        using var photo = Avalonia.Media.Imaging.Bitmap.DecodeToWidth(source, 256);
        var target = AppPaths.ConfigFile("avatar.png");
        var temp = target + ".tmp";
        try
        {
            using (var output = File.Create(temp)) photo.Save(output, Avalonia.Media.Imaging.PngBitmapEncoderOptions.Default);
            File.Move(temp, target, overwrite: true);
        }
        finally { if (File.Exists(temp)) File.Delete(temp); }
        SettingsStore.Current.AvatarPath = target;
        SettingsStore.Save();
        WindowManager.RaiseChanged();
        return target;
    }

    private static void OpenApp(string id, List<string> paths)
    {
        var path = paths.FirstOrDefault();
        if (id == "paint" && path != null && File.Exists(path))
            Utilities.Launch("paint", path);
        else if (id == "sheets" && path != null)
            Utilities.Launch("sheets", paths.ToArray());
        else if (id == "slides" && path != null)
            Utilities.Launch("slides", path);
        else if (id == "files")
            FilesLauncher.Open(path);
        else if (id == "terminal" && path != null && Directory.Exists(path))
            TerminalLauncher.Launch(path);
        else
            AppRegistry.Launch(id);
    }

    private const string Introspection =
        "<!DOCTYPE node PUBLIC \"-//freedesktop//DTD D-BUS Object Introspection 1.0//EN\" \"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd\">\n" +
        "<node>\n" +
        "  <interface name=\"org.redstaros.Shell\">\n" +
        "    <method name=\"OpenApp\"><arg type=\"s\" direction=\"in\"/><arg type=\"as\" direction=\"in\"/></method>\n" +
        "    <method name=\"OpenFile\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"SetWallpaper\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"PlaySound\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"PreviewSound\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"LockScreen\"/>\n" +
        "    <method name=\"ShowOnScreenKeyboard\"/>\n" +
        "    <method name=\"ShowTaskView\"/>\n" +
        "    <method name=\"ShowWelcome\"/>\n" +
        "    <method name=\"Suspend\"/>\n" +
        "    <method name=\"ReloadApps\"/>\n" +
        "    <method name=\"RecentDocuments\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"AddRecentDocument\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"ClearRecentDocuments\"/>\n" +
        "    <method name=\"GetSettings\"><arg type=\"a{ss}\" direction=\"out\"/></method>\n" +
        "    <method name=\"SettingsOverview\"><arg type=\"a{ss}\" direction=\"out\"/></method>\n" +
        "    <method name=\"Accents\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"SettingsPages\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"AppearanceOptions\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"OpenSettingsUtility\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"OpenSettingsPage\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"OpenSettingsDetails\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"AppearanceChoices\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"InstalledApps\"><arg type=\"a(ss)\" direction=\"out\"/></method>\n" +
        "    <method name=\"DefaultAppKinds\"><arg type=\"a(ssss)\" direction=\"out\"/></method>\n" +
        "    <method name=\"StartupEntries\"><arg type=\"a(sssbbb)\" direction=\"out\"/></method>\n" +
        "    <method name=\"DiagnosticsData\"><arg type=\"s\" direction=\"out\"/><arg type=\"s\" direction=\"out\"/><arg type=\"s\" direction=\"out\"/></method>\n" +
        "    <method name=\"ExportDiagnostics\"><arg type=\"s\" direction=\"in\"/><arg type=\"s\" direction=\"out\"/></method>\n" +
        "    <method name=\"OpenLogsFolder\"/>\n" +
        "    <method name=\"ClearDiagnosticLogs\"/>\n" +
        "    <method name=\"OpenLegacySettingsPage\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"SetNightLightHours\"><arg type=\"s\" direction=\"in\"/><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"SetProfilePhoto\"><arg type=\"s\" direction=\"in\"/><arg type=\"s\" direction=\"out\"/></method>\n" +
        "    <method name=\"NetworkInterfaces\"><arg type=\"a(ssssb)\" direction=\"out\"/></method>\n" +
        "    <method name=\"UserAccounts\"><arg type=\"a(ssbb)\" direction=\"out\"/></method>\n" +
        "    <method name=\"CheckShellUpdate\"><arg type=\"s\" direction=\"out\"/></method>\n" +
        "    <method name=\"KeyboardLayouts\"><arg type=\"a(ssa(ss))\" direction=\"out\"/><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"SetKeyboardLayouts\"><arg type=\"as\" direction=\"in\"/></method>\n" +
        "    <method name=\"SetLoginKeyboard\"/>\n" +
        "    <method name=\"SetDefaultApp\"><arg type=\"s\" direction=\"in\"/><arg type=\"s\" direction=\"in\"/><arg type=\"b\" direction=\"in\"/></method>\n" +
        "    <method name=\"SetStartupEntry\"><arg type=\"s\" direction=\"in\"/><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"SetSetting\"><arg type=\"s\" direction=\"in\"/><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"BrowserSources\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"ImportBrowser\"><arg type=\"s\" direction=\"in\"/><arg type=\"b\" direction=\"in\"/><arg type=\"b\" direction=\"in\"/>" +
        "<arg type=\"i\" direction=\"out\"/><arg type=\"i\" direction=\"out\"/><arg type=\"s\" direction=\"out\"/></method>\n" +
        "  </interface>\n" +
        "  <interface name=\"org.freedesktop.DBus.Introspectable\"><method name=\"Introspect\"><arg type=\"s\" direction=\"out\"/></method></interface>\n" +
        "</node>\n";
}
