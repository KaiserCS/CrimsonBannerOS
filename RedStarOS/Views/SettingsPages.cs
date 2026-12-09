// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using RedStarOS.Services;

namespace RedStarOS.Views;

/// <summary>
/// Hardware pages of Settings: Wi-Fi &amp; network (NetworkManager), sound (PulseAudio / PipeWire), Bluetooth
/// (bluetoothctl), displays (xrandr), printers (CUPS) and default apps. Each page explains what is missing when the
/// system tool it needs isn't installed.
/// </summary>
public static partial class SettingsPages
{
    // ───────────────────────── helpers ─────────────────────────
    private static StackPanel Page(string title, string subtitle)
    {
        var p = new StackPanel { Spacing = 10 };
        p.Children.Add(new TextBlock { Text = "SETTINGS", Classes = { "kicker", "accent" }, Margin = new Thickness(0, 0, 0, -8) });
        p.Children.Add(new TextBlock { Text = title, Classes = { "h1" } });
        p.Children.Add(new TextBlock { Text = subtitle, Classes = { "caption" }, TextWrapping = TextWrapping.Wrap });
        return p;
    }
    private static TextBlock Eyebrow(string t) => new() { Text = t, Classes = { "eyebrow" }, Margin = new Thickness(0, 10, 0, 0) };
    private static TextBlock Note(string t) => new() { Text = t, Classes = { "muted" }, TextWrapping = TextWrapping.Wrap, FontSize = 13 };
    private static Button Btn(string text, Action act, bool primary = false)
    {
        var b = new Button { Content = text, Padding = new Thickness(12, 5) };
        if (primary) b.Classes.Add("primary");
        b.Click += (_, _) => act();
        return b;
    }
    private static StackPanel Row(params Control[] kids)
    {
        var p = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        foreach (var k in kids) p.Children.Add(k);
        return p;
    }
    private static Border Card(Control child) => new() { Child = child, Classes = { "panel" }, Padding = new Thickness(16, 12) };
    private static Window? Owner(Control c) => TopLevel.GetTopLevel(c) as Window;
    private static async Task<(int Code, string Out)> Run(string tool, params string[] args)
    {
        var path = ProcessUtil.Which(tool);
        if (path == null) return (-127, tool + " is not installed");
        return await ProcessUtil.RunAsync(path, args, 30000);
    }
    private static Control Missing(string what, string package) =>
        Card(Note($"{what} needs “{package}”, which isn't installed on this system. Install it with your distribution's package manager, then open this page again."));

    private static async Task<string?> AskSecret(Control anchor, string title, string label)
    {
        var owner = Owner(anchor);
        if (owner == null) return null;
        string? result = null;
        var box = new TextBox { PasswordChar = '•', MinWidth = 280 };
        var win = new Window { Title = title, SizeToContent = SizeToContent.WidthAndHeight, CanResize = false, WindowStartupLocation = WindowStartupLocation.CenterOwner };
        var ok = new Button { Content = "Connect", IsDefault = true, Classes = { "primary" } };
        var cancel = new Button { Content = "Cancel", IsCancel = true };
        ok.Click += (_, _) => { result = box.Text ?? ""; win.Close(); };
        cancel.Click += (_, _) => win.Close();
        win.Content = new StackPanel { Margin = new Thickness(20), Spacing = 10, Children = { new TextBlock { Text = label, TextWrapping = TextWrapping.Wrap }, box, Row(ok, cancel) } };
        win.Opened += (_, _) => box.Focus();
        await win.ShowDialog(owner);
        return result;
    }

    // ═════════════════════════════════ Default apps ═════════════════════════════════
    public static Control DefaultAppsPage()
    {
        var p = Page("Default apps", "Which program opens links and each kind of file. Crimson Banner apps are used unless you pick another.");
        var linux = DesktopEntries.All().OrderBy(a => a.Name).ToList();
        var systemWide = new CheckBox { Content = "Also make it the default for other programs (xdg-mime)", IsChecked = false };
        foreach (var kind in DefaultApps.Kinds)
        {
            var k = kind;
            var names = new List<string> { k.RedStarName + " (built in)", "The system's default" };
            names.AddRange(linux.Select(a => a.Name));
            var combo = new ComboBox { ItemsSource = names, MinWidth = 280 };
            var cur = DefaultApps.Get(k.Id);
            combo.SelectedIndex = cur == "redstar" ? 0 : cur == "system" ? 1 : Math.Max(0, linux.FindIndex(a => a.FilePath == cur) + 2);
            combo.SelectionChanged += (_, _) =>
            {
                int i = combo.SelectedIndex;
                var value = i <= 0 ? "redstar" : i == 1 ? "system" : linux[i - 2].FilePath;
                DefaultApps.Set(k.Id, value, systemWide.IsChecked == true);
            };
            p.Children.Add(Row(new TextBlock { Text = k.Label, Width = 160, VerticalAlignment = VerticalAlignment.Center }, combo));
        }
        p.Children.Add(systemWide);
        p.Children.Add(Note("Terminal programs (Terminal=true) open in Terminal."));
        p.Children.Add(Note(RedStarOnline.ProgramPath() is { } online
            ? "Crimson Online: " + online + ". Its own settings are under Crimson Online in this window."
            : "Crimson Online (GTK + WebKitGTK) isn't installed: build it with browser/build.sh and run install-session.sh."));
        return p;
    }

}
