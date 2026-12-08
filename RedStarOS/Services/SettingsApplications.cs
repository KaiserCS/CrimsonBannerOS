// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Linq;

namespace RedStarOS.Services;

/// <summary>Installed programs and the shell's default-app and startup choices for native Settings.</summary>
internal static class SettingsApplications
{
    public static object[][] Installed() => DesktopEntries.All()
        .Select(app => new object[] { app.FilePath, app.Name }).ToArray();

    public static object[][] Defaults() => DefaultApps.Kinds
        .Select(kind => new object[] { kind.Id, kind.Label, kind.RedStarName, DefaultApps.Get(kind.Id) }).ToArray();

    public static object[][] Startup()
    {
        var desktops = Autostart.Desktops();
        return Autostart.All().Select(entry => new object[] { entry.FileName, entry.Name,
            string.IsNullOrEmpty(entry.Comment) ? entry.Exec : entry.Comment + "\n" + entry.Exec,
            !entry.Hidden, entry.Hidden || entry.RunsHere(desktops), entry.UserFile && !entry.HasSystemFile }).ToArray();
    }

    public static void SetDefault(string kind, string choice, bool otherPrograms)
    {
        if (!DefaultApps.Kinds.Any(k => k.Id == kind)) throw new ArgumentException("No such file type");
        if (choice is not ("redstar" or "system") && !DesktopEntries.All().Any(app => app.FilePath == choice))
            throw new ArgumentException("The selected program is no longer installed");
        DefaultApps.Set(kind, choice, otherPrograms);
    }

    public static void SetStartup(string operation, string id)
    {
        if (operation == "add")
        {
            var app = DesktopEntries.All().FirstOrDefault(app => app.FilePath == id)
                ?? throw new ArgumentException("The selected program is no longer installed");
            Autostart.Add(app);
            return;
        }
        var entry = Autostart.All().FirstOrDefault(e => e.FileName == id)
            ?? throw new ArgumentException("No such startup entry");
        if (operation == "remove")
        {
            if (!entry.UserFile || entry.HasSystemFile) throw new ArgumentException("This startup entry belongs to the system");
            Autostart.Remove(entry);
            return;
        }
        if (!entry.Hidden && !entry.RunsHere(Autostart.Desktops()))
            throw new ArgumentException("This program starts only on other desktops");
        Autostart.SetEnabled(entry, operation == "enable");
    }
}
