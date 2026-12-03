// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using RedStarOS.Services.DBus;

namespace RedStarOS.Services;

/// <summary>One package with an update waiting.</summary>
public sealed record PackageUpdate(string Id, string Name, string Version, string Summary, bool Security);

/// <summary>
/// The system's own package updates. On Arch (and Arch-based systems such as CachyOS) straight through pacman: the
/// list from checkupdates (pacman-contrib, which never touches the system's own package lists), installing with
/// pkexec pacman, so Crimson Banner's administrator password prompt comes up. Elsewhere through PackageKit
/// (freedesktop.org's package-manager service, which drives apt, dnf… through its backends), spoken over the system
/// bus with our own D-Bus client. PackageKit isn't used with pacman: its backend reads pacman.conf with a parser of
/// its own, which lags behind pacman's (on CachyOS it stops at "url contained $arch, which is not set").
/// Crimson Banner's AppImage has its own updater (UpdateChecker); this is for everything else on the system. Settings
/// shows what's waiting; Software (software/, crimson-software) installs it on Arch.
/// </summary>
public static class SystemUpdates
{
    /// <summary>Whether this system's packages go through pacman directly.</summary>
    public static bool UsePacman => ProcessUtil.Which("pacman") != null && ProcessUtil.Which("pkexec") != null;

    /// <summary>`checkupdates` lines ("name 1.0-1 -> 1.1-1") → updates.</summary>
    public static List<PackageUpdate> ParseCheckUpdates(string output) =>
        output.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Select(l => l.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            .Where(p => p.Length >= 4 && p[2] == "->")
            .Select(p => new PackageUpdate(p[0], p[0], p[3], p[1] + " → " + p[3], false))
            .OrderBy(u => u.Name, StringComparer.Ordinal).ToList();

    /// <summary>Where updates are installed: Software's Updates page on Arch (pacman), else Settings → Software
    /// Updates, which installs them through PackageKit.</summary>
    public static void OpenUpdates()
    {
        if (UsePacman) Utilities.Launch("software", "--updates");
        else Views.SettingsWindow.OpenPage("Software Updates");
    }

    public const string Name = "org.freedesktop.PackageKit", Root = "/org/freedesktop/PackageKit", TxIface = "org.freedesktop.PackageKit.Transaction";
    private const ulong FilterNone = 1UL << 1, OnlyTrusted = 1UL << 1;
    private const uint InfoSecurity = 8;              // PK_INFO_ENUM_SECURITY
    private const uint ExitSuccess = 1;               // PK_EXIT_ENUM_SUCCESS

    /// <summary>Whether system updates can be managed here: pacman (with pkexec), or PackageKit, which starts on
    /// demand through D-Bus activation.</summary>
    public static async Task<bool> AvailableAsync()
    {
        if (UsePacman) return true;
        if (!System.IO.File.Exists("/run/dbus/system_bus_socket")) return false;
        try
        {
            using var bus = await DBusConnection.ConnectAsync("unix:path=/run/dbus/system_bus_socket");
            var r = await bus.CallAsync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListActivatableNames");
            if (r.Body.FirstOrDefault() is List<object> names && names.Contains(Name)) return true;
            var o = await bus.CallAsync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner", "s", new object[] { Name });
            return o.Body.FirstOrDefault() is true;
        }
        catch { return false; }
    }

    /// <summary>"name;version;arch;repo" → its parts.</summary>
    public static PackageUpdate Parse(uint info, string id, string summary)
    {
        var p = id.Split(';');
        return new PackageUpdate(id, p.ElementAtOrDefault(0) ?? id, p.ElementAtOrDefault(1) ?? "", summary, info == InfoSecurity);
    }

    /// <summary>One PackageKit transaction: runs <paramref name="start"/> on it and collects its signals until it
    /// finishes. Returns the packages it reported and an error, if any.</summary>
    private static async Task<(List<PackageUpdate> Packages, string? Error)> Transaction(DBusConnection bus, Func<string, Task> start,
        Action<int>? progress, CancellationToken ct)
    {
        var tx = (await bus.CallAsync(Name, Root, "org.freedesktop.PackageKit", "CreateTransaction")).Body[0].ToString()!;
        var packages = new List<PackageUpdate>();
        string? error = null;
        var done = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        void OnSignal(Message m)
        {
            if (m.Path != tx) return;
            switch (m.Member)
            {
                case "Package" when m.Body.Length >= 3:
                    lock (packages) packages.Add(Parse(Convert.ToUInt32(m.Body[0]), m.Body[1] as string ?? "", m.Body[2] as string ?? ""));
                    break;
                case "ErrorCode" when m.Body.Length >= 2:
                    error = m.Body[1] as string;
                    break;
                case "Finished":
                    if (m.Body.FirstOrDefault() is uint exit && exit != ExitSuccess && error == null) error = exit == 3 ? "cancelled" : "it didn't finish";
                    done.TrySetResult(true);
                    break;
                case "PropertiesChanged" when progress != null && m.Body.Length >= 2 && m.Body[1] is Dictionary<object, object> props:
                    if (props.TryGetValue("Percentage", out var v) && (v is Variant vv ? vv.Value : v) is uint pct && pct <= 100) progress((int)pct);
                    break;
            }
        }
        bus.Signal += OnSignal;
        try
        {
            await bus.AddMatchAsync($"type='signal',path='{tx}'");
            // interactive: polkit may ask for the administrator password
            await bus.CallAsync(Name, tx, TxIface, "SetHints", "as", new object[] { new List<object> { "interactive=true", "background=false",
                "locale=" + (Environment.GetEnvironmentVariable("LANG") ?? "C") } });
            await start(tx);
            using (ct.Register(() => { _ = bus.CallAsync(Name, tx, TxIface, "Cancel"); }))
                await done.Task.WaitAsync(TimeSpan.FromHours(2), CancellationToken.None);
        }
        catch (DBusException ex) { error = ex.Message; }
        finally { bus.Signal -= OnSignal; }
        lock (packages) return (packages.ToList(), error);
    }

    /// <summary>Refreshes the package lists (when <paramref name="refresh"/>) and returns the updates waiting.</summary>
    public static async Task<(List<PackageUpdate> Updates, string? Error)> CheckAsync(bool refresh, CancellationToken ct = default)
    {
        if (UsePacman)
        {
            if (ProcessUtil.Which("checkupdates") is { } cu)
            {
                // fresh lists in a copy of pacman's database: no root, and the system's own lists aren't touched
                var (code, output) = await ProcessUtil.RunAsync(cu, Array.Empty<string>(), 300000);
                if (code == 2) return (new(), null);                       // nothing to update
                if (code != 0) return (new(), "checkupdates didn't work: " + (output.Split('\n', StringSplitOptions.RemoveEmptyEntries).LastOrDefault() ?? "exit " + code));
                return (ParseCheckUpdates(output), null);
            }
            // without pacman-contrib: what the last sync knew
            var (c, o) = await ProcessUtil.RunAsync("pacman", new[] { "-Qu" }, 60000);
            return (c is 0 or 1 ? ParseCheckUpdates(o) : new(), c is 0 or 1 ? null : "pacman -Qu didn't work");
        }
        using var bus = await DBusConnection.ConnectAsync("unix:path=/run/dbus/system_bus_socket");
        if (refresh)
        {
            var (_, err) = await Transaction(bus, tx => bus.CallAsync(Name, tx, TxIface, "RefreshCache", "b", new object[] { false }), null, ct);
            if (err != null) return (new(), "couldn't refresh the package lists: " + err);
        }
        var (list, error) = await Transaction(bus, tx => bus.CallAsync(Name, tx, TxIface, "GetUpdates", "t", new object[] { FilterNone }), null, ct);
        return (list.GroupBy(p => p.Id).Select(g => g.First()).OrderByDescending(p => p.Security).ThenBy(p => p.Name).ToList(), error);
    }

    /// <summary>Installs them through PackageKit (polkit asks for the password); on Arch, Software installs them
    /// instead (<see cref="OpenUpdates"/>). Null when it worked, else why not.</summary>
    public static async Task<string?> InstallAsync(IReadOnlyList<PackageUpdate> updates, Action<int>? progress, CancellationToken ct = default)
    {
        if (updates.Count == 0) return null;
        if (UsePacman) return "Software installs the updates on this system";
        using var bus = await DBusConnection.ConnectAsync("unix:path=/run/dbus/system_bus_socket");
        var ids = updates.Select(u => (object)u.Id).ToList();
        var (_, error) = await Transaction(bus, tx => bus.CallAsync(Name, tx, TxIface, "UpdatePackages", "tas", new object[] { OnlyTrusted, ids }, 600000),
            progress, ct);
        return error;
    }

    /// <summary>Once a day in a Crimson Banner session: looks for system updates and says so when there are some.</summary>
    public static async void CheckInBackground()
    {
        try
        {
            await Task.Delay(TimeSpan.FromMinutes(3));
            var last = SettingsStore.Current.LastSystemUpdateCheck;
            if (last is { } t && DateTime.Now - t < TimeSpan.FromHours(20)) return;
            if (!await AvailableAsync()) return;
            var (list, err) = await CheckAsync(refresh: true);
            if (err != null) return;
            Avalonia.Threading.Dispatcher.UIThread.Post(() =>
            {
                SettingsStore.Current.LastSystemUpdateCheck = DateTime.Now;
                SettingsStore.Save();
                if (list.Count == 0) return;
                int sec = list.Count(u => u.Security);
                Notifier.Show("System updates", $"{list.Count} update{(list.Count == 1 ? " is" : "s are")} ready" + (sec > 0 ? $", {sec} for security." : "."),
                    "settings", new NotificationAction("Open Updates", OpenUpdates));
            });
        }
        catch (Exception ex) { Console.Error.WriteLine("updates: " + ex.Message); }
    }

    /// <summary>The package manager's own full upgrade, for a terminal when PackageKit isn't installed.</summary>
    public static (string Exe, List<string> Args)? TerminalCommand(Func<string, string?> which)
    {
        if (which("pacman") != null) return ("sudo", new List<string> { "pacman", "-Syu" });
        if (which("apt") != null) return ("sh", new List<string> { "-c", "sudo apt update && sudo apt full-upgrade" });
        if (which("dnf") != null) return ("sudo", new List<string> { "dnf", "upgrade" });
        if (which("zypper") != null) return ("sudo", new List<string> { "zypper", "dup" });
        return null;
    }
}
