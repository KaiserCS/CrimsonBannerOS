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
            case "ShowOnScreenKeyboard":
                if (body.Count != 0) return "expected no arguments";
                return OnScreenKeyboard.Program != null ? null : "the on-screen keyboard is unavailable";
            case "ShowTaskView":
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
            case "GetSettings":
            case "Accents":
            case "BrowserSources":
                return null;
            case "SetSetting":
                return ShellSettings.Check(First() ?? "", body.Count > 1 ? body[1] as string ?? "" : "");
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
                                                                  or "LockScreen" or "Suspend" or "ShowOnScreenKeyboard" or "ShowTaskView")) return false;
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
            case "Accents": bus.Reply(m, "as", (object)ShellSettings.Accents()); return true;
            case "SetSetting":
                Dispatcher.UIThread.Post(() =>
                {
                    try
                    {
                        ShellSettings.Set(arg, body.Count > 1 ? body[1] as string ?? "" : "");
                        bus.Reply(m);
                    }
                    catch (Exception ex) { bus.ReplyError(m, "org.freedesktop.DBus.Error.Failed", ex.Message); }
                });
                return true;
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
                    case "OpenApp": OpenApp(arg, paths); break;
                    case "OpenFile": FileOpener.Open(arg); break;
                    case "SetWallpaper": WallpaperService.Set(arg == "" ? null : arg); break;
                    case "PlaySound": SystemSounds.Play(arg); break;
                    case "LockScreen": ShellActions.Lock(); break;
                    case "ShowOnScreenKeyboard": OnScreenKeyboard.Toggle(); break;
                    case "ShowTaskView": TaskViewWindow.Toggle(); break;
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
        "    <method name=\"Suspend\"/>\n" +
        "    <method name=\"ReloadApps\"/>\n" +
        "    <method name=\"RecentDocuments\"><arg type=\"as\" direction=\"out\"/></method>\n" +
        "    <method name=\"AddRecentDocument\"><arg type=\"s\" direction=\"in\"/></method>\n" +
        "    <method name=\"ClearRecentDocuments\"/>\n" +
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
