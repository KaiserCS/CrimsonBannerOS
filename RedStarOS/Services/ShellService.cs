// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections.Generic;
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

    private static DBusConnection? _bus;

    public static async void Start()
    {
        if (_bus != null || DBusConnection.SessionAddress() == null) return;
        try
        {
            var bus = await DBusConnection.ConnectAsync();
            bus.MethodCall = m => OnCall(bus, m);
            bus.Closed += () => _bus = null;
            _bus = bus;
            uint got = await bus.RequestNameAsync(Name);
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
            case "OpenFile":
            case "SetWallpaper":
                return First() is not { } p2 ? "no path" : p2 == "" || (Path.IsPathRooted(p2) && File.Exists(p2)) ? null : "no such file";   // "": the default
            case "PreviewSound":
                return body.Count == 1 && SystemSounds.Names.Contains(First()) ? null : "unknown sound";
            case "PlaySound":
                return First() is { Length: > 0 } ? null : "no sound named";
            case "ReloadApps":
            case "RecentDocuments":
            case "ClearRecentDocuments":
                return null;
            case "AddRecentDocument":
                return First() is { Length: > 0 } p3 && Path.IsPathRooted(p3) ? null : "paths must be absolute";
            case "OpenSettingsDetails":
            case "OpenSettingsPage":
                return body.Count == 1 && First() is string page && SettingsWindow.HasPage(page) ? null : "no such settings page";
            case "OpenSettingsUtility":
                return body.Count == 1 && First() is "welcome" or "wallpaper" or "shortcuts" or "keyboard" or "task-view" ? null : "unknown settings utility";
            case "AppearanceOptions":
            case "SettingsPages":
            case "GetSettings":
            case "Accents":
            case "BrowserSources":
                return null;
            case "SetSetting":
                return body.Count == 2 && body[0] is string key && body[1] is string value ? ShellSettings.Check(key, value) : "expected a key and value";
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
        if (m.Interface is not (Iface or null) || m.Member is not ("OpenApp" or "OpenFile" or "SetWallpaper" or "PlaySound" or "ReloadApps"
                                                                  or "RecentDocuments" or "AddRecentDocument" or "ClearRecentDocuments"
                                                                  or "PreviewSound" or "OpenSettingsUtility" or "AppearanceOptions" or "GetSettings" or "SettingsPages" or "OpenSettingsPage" or "OpenSettingsDetails" or "Accents" or "SetSetting" or "BrowserSources" or "ImportBrowser")) return false;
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
            case "PreviewSound":
                if (SystemSounds.FileFor(arg, SystemSounds.Theme) is not { } sound)
                    bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", "No sound for this event in the selected theme.");
                else if (!SystemSounds.PlayFile(sound))
                    bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", "Install a compatible audio player.");
                else bus.Reply(m);
                return true;
            case "AppearanceOptions":
                Dispatcher.UIThread.Post(() =>
                {
                    try { bus.Reply(m, "as", (object)ShellSettings.AppearanceOptions()); }
                    catch (Exception ex) { bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", ex.Message); }
                });
                return true;
            case "SettingsPages": bus.Reply(m, "as", (object)SettingsWindow.PageDirectory()); return true;
            case "SetSetting":
                Dispatcher.UIThread.Post(() =>
                {
                    try { ShellSettings.Set(arg, (string)body[1]); bus.Reply(m); }
                    catch (Exception ex) { bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", ex.Message); }
                });
                return true;
            case "GetSettings": bus.Reply(m, "a{ss}", ShellSettings.All()); return true;
            case "Accents": bus.Reply(m, "as", (object)ShellSettings.Accents()); return true;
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
                    case "OpenApp": OpenApp(arg, paths); break;
                    case "OpenFile": FileOpener.Open(arg); break;
                    case "SetWallpaper": WallpaperService.Set(arg == "" ? null : arg); break;
                    case "PlaySound": SystemSounds.Play(arg); break;
                    case "ReloadApps": DesktopEntries.Reload(); break;     // Software installed or removed a program
                    case "AddRecentDocument": RecentDocs.Add(arg); break;
                    case "ClearRecentDocuments": RecentDocs.Clear(); break;
                    case "OpenSettingsPage": SettingsWindow.OpenPage(arg); break;
                    case "OpenSettingsDetails": SettingsWindow.OpenLegacyPage(arg); break;
                }
            }
            catch (Exception ex) { Console.Error.WriteLine($"shell: {m.Member} failed: {ex.Message}"); }
        });
        return true;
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
        "    <method name=\"ReloadApps\"/>\n" +
        "    <method name=\"RecentDocuments\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"AddRecentDocument\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"ClearRecentDocuments\"/>\n" +
        "    <method name=\"OpenSettingsUtility\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"PreviewSound\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"AppearanceOptions\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"SettingsPages\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"OpenSettingsDetails\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"OpenSettingsPage\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"GetSettings\"><arg type=\"a{ss}\" direction=\"out\"/></method>\n" +
        "    <method name=\"Accents\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"SetSetting\"><arg type=\"s\" direction=\"in\"/><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"BrowserSources\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"ImportBrowser\"><arg type=\"s\" direction=\"in\"/><arg type=\"b\" direction=\"in\"/><arg type=\"b\" direction=\"in\"/>" +
        "<arg type=\"i\" direction=\"out\"/><arg type=\"i\" direction=\"out\"/><arg type=\"s\" direction=\"out\"/></method>\n" +
        "  </interface>\n" +
        "  <interface name=\"org.freedesktop.DBus.Introspectable\"><method name=\"Introspect\"><arg type=\"s\" direction=\"out\"/></method></interface>\n" +
        "</node>\n";
}
