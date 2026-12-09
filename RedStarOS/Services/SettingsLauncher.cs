// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Linq;

namespace RedStarOS.Services;

/// <summary>
/// System Settings is crimson-settings (utilities/, Vala and GTK 4); the shell only starts it, at a page, and lists
/// its pages for Start-menu search. The shell's own Settings window was retired on 9 Dec 2026.
/// </summary>
public static class SettingsLauncher
{
    public static void Open() => Utilities.Launch("settings");

    /// <summary>Opens Settings at a page (Start-menu search, the taskbar's and desktop's menus, notifications).</summary>
    public static void OpenPage(string name)
    {
        if (name == "Wallpapers" && Utilities.ProgramPath("crimson-wallpaper") != null)
        {
            Utilities.Launch("wallpaper");
            return;
        }
        if (Utilities.ProgramPath("crimson-settings") is { } path
            && ProcessUtil.StartDetached(path, new[] { "crimson-settings:" + Uri.EscapeDataString(HasPage(name) ? name : "Appearance") })) return;
        Notifier.Show("Settings", "Settings isn't installed (crimson-settings, in the crimson-banner-shell package).", "settings");
    }

    /// <summary>Makes the settings pages findable from the Start menu.</summary>
    public static void RegisterSearch()
    {
        if (SearchIndex.Settings.Count > 0) return;
        foreach (var (name, keywords, icon) in Pages)
        {
            var n = name;
            SearchIndex.Settings.Add((n, keywords, icon, () => OpenPage(n)));
        }
    }

    public static bool HasPage(string name) => Pages.Any(page => page.Name == name);

    /// <summary>"Name\tkeywords" for each page: what Settings lists in its sidebar and searches.</summary>
    public static string[] PageDirectory() => Pages.Select(page => page.Name + "\t" + page.Keywords).ToArray();

    private static readonly (string Name, string Keywords, string Icon)[] Pages =
    {
        ("Appearance", "theme dark light accent colour color font", "palette"),
        ("Desktop & Taskbar", "taskbar pinned labels desktop icons virtual desktops task view", "monitor"),
        ("Wallpapers", "background picture slideshow wallpaper search download", "image"),
        ("Wi-Fi & Network", "wifi wi-fi internet ethernet wired airplane network vpn hidden", "wifi"),
        ("Sound", "volume speaker headphones microphone audio output input", "volume"),
        ("Bluetooth", "headphones pair device mouse keyboard", "bluetooth"),
        ("Displays", "screen monitor resolution rotate mirror projector scale night light warm blue light", "monitor"),
        ("Printers", "print printer cups queue test page", "printer"),
        ("Default apps", "open with browser default program", "apps"),
        ("Startup apps", "sign in autostart programs", "power"),
        ("Power & battery", "idle sleep lock power mode", "battery"),
        ("Date & time", "timezone clock date", "clock"),
        ("Users", "accounts login password add user administrator", "user"),
        ("Region & keyboard", "language layout locale", "keyboard"),
        ("Crimson Online", "web browser privacy history bookmarks cookies cache permissions zoom import", "globe"),
        ("Accessibility", "size scale bigger text zoom contrast motion animation cursor pointer sounds keyboard screen reader", "accessibility"),
        ("Account", "password user photo child parental lock screen", "user"),
        ("Software Updates", "update upgrade version release channel testing packages", "refresh"),
        ("Diagnostics", "crash log error bug report system info toolbox tools memory uptime kernel storage disks processes task manager software", "bug"),
        ("Games", "pong blocks mahjongg gems scores", "game"),
        ("About", "version licence license source code suggestion feedback committee", "info"),
    };
}
