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

public static partial class SettingsPages
{
    // ═════════════════════════════════ Software updates ═════════════════════════════════
    public static Control Updates()
    {
        var st = SettingsStore.Current;
        var cur = AppVersion.Current;
        var p = Page("Software Updates", $"You have Crimson Banner OS {cur.Display}, {AppVersion.Kind switch { AppVersion.InstallKind.Package => "from its pacman package", AppVersion.InstallKind.AppImage => "as an AppImage", _ => "built from source" }}.");
        if (!UpdateChecker.SelfUpdating)
        {
            // installed from our pacman repository: pacman updates it, with everything else (below)
            p.Children.Add(Card(Note("Crimson Banner OS comes from its own pacman repository, so it updates together with "
                                     + "the system packages below.")));
            ChannelSection(p);
            SystemPackagesSection(p);
            return p;
        }
        var auto = new CheckBox { Content = "Check for updates automatically (once a day)", IsChecked = st.AutoUpdateCheck };
        auto.IsCheckedChanged += (_, _) => { st.AutoUpdateCheck = auto.IsChecked == true; SettingsStore.Save(); };
        p.Children.Add(auto);
        var last = Note(st.LastUpdateCheck is { } t ? $"Last checked {t:d MMM yyyy, HH:mm}." : "Not checked yet.");
        p.Children.Add(last);
        // where releases are announced (a GitHub "releases/latest" API address); set for released builds
        var source = new TextBox { Text = st.UpdateUrl ?? UpdateChecker.FeedUrl() ?? "", PlaceholderText = "https://api.github.com/repos/USER/REPO/releases/latest", MinWidth = 420 };
        Avalonia.Automation.AutomationProperties.SetName(source, "Update source");
        source.LostFocus += (_, _) =>
        {
            var url = (source.Text ?? "").Trim();
            var builtIn = st.UpdateUrl == null ? UpdateChecker.FeedUrl() : null;
            st.UpdateUrl = url.Length == 0 || url == builtIn ? null : url;          // empty: back to the build's own
            SettingsStore.Save();
        };
        var result = new TextBlock { TextWrapping = TextWrapping.Wrap, FontWeight = FontWeight.SemiBold };
        string? pageUrl = null;
        var download = Btn("Open the download page", () => { if (pageUrl != null) SystemUtil.OpenExternal(pageUrl); });
        var appImage = Btn("Update the AppImage", () =>
        {
            var file = Environment.GetEnvironmentVariable("APPIMAGE");
            var tool = ProcessUtil.Which("appimageupdatetool") ?? ProcessUtil.Which("AppImageUpdate");
            if (file != null && tool != null) { ProcessUtil.StartDetached(tool, new[] { file }); result.Text = "AppImageUpdate has started. Restart Crimson Banner OS when it finishes."; }
            else result.Text = "AppImageUpdate isn't installed. Use the download page instead.";
        });
        download.IsVisible = appImage.IsVisible = false;
        Button? check = null;
        check = Btn("Check now", async () =>
        {
            var url = (source.Text ?? "").Trim();
            if (url.Length > 0) { st.UpdateUrl = url; SettingsStore.Save(); }
            if (UpdateChecker.FeedUrl() == null) { result.Text = "Write where releases are announced in Update source first."; return; }
            check!.IsEnabled = false;
            download.IsVisible = appImage.IsVisible = false;
            result.Text = "Checking…";
            var r = await UpdateChecker.CheckAsync();
            check.IsEnabled = true;
            pageUrl = r.PageUrl;
            if (r.Error != null) { result.Text = "Couldn't check: " + r.Error; download.IsVisible = pageUrl != null; return; }
            st.LastUpdateCheck = DateTime.Now; SettingsStore.Save();
            last.Text = $"Last checked {DateTime.Now:d MMM yyyy, HH:mm}.";
            result.Text = r.Newer ? $"Crimson Banner OS {r.Latest} is available." : UpdateChecker.UpToDateText(r.Latest);
            download.IsVisible = r.Newer && pageUrl != null;
            appImage.IsVisible = r.Newer && Environment.GetEnvironmentVariable("APPIMAGE") != null;
        }, true);
        p.Children.Add(Row(check, download, appImage));
        p.Children.Add(result);
        p.Children.Add(Eyebrow("UPDATE SOURCE"));
        p.Children.Add(source);
        p.Children.Add(Note("Where this build looks for new releases: a GitHub “releases/latest” API address. Released AppImages have it already."));
        if (!string.IsNullOrEmpty(st.SkippedVersion))
            p.Children.Add(Row(Note($"Skipped version: {st.SkippedVersion}"), Btn("Don't skip", () => { st.SkippedVersion = null; SettingsStore.Save(); })));

        SystemPackagesSection(p);
        return p;
    }

    /// <summary>Releases or testing: which of [crimson-banner]'s two servers this system updates from.</summary>
    private static void ChannelSection(StackPanel p)
    {
        p.Children.Add(Eyebrow("UPDATE CHANNEL"));
        var choices = new[] { "Releases (recommended)", "Testing: builds of main, before they're released" };
        var box = new ComboBox { ItemsSource = choices, MinWidth = 340, IsEnabled = false };
        Avalonia.Automation.AutomationProperties.SetName(box, "Update channel");
        var note = Note("Looking…");
        p.Children.Add(box);
        p.Children.Add(note);
        const string releasesNote = "Each release, once it's been checked.";
        const string testingNote = "The newest changes, a few days or weeks before a release, and less checked: something may break. "
                                   + "Going back to releases keeps the newer build until the next release overtakes it.";
        bool loading = true;
        box.SelectionChanged += async (_, _) =>
        {
            if (loading || box.SelectedIndex < 0) return;
            bool testing = box.SelectedIndex == 1;
            box.IsEnabled = false;
            note.Text = "Switching… (you'll be asked for the administrator password)";
            var err = await UpdateChannel.SetAsync(testing);
            box.IsEnabled = true;
            if (err != null)
            {
                loading = true; box.SelectedIndex = testing ? 0 : 1; loading = false;
                note.Text = "The channel wasn't changed: " + err;
                return;
            }
            note.Text = (testing ? testingNote : releasesNote) + " Check for system updates below to get it.";
        };
        _ = System.Threading.Tasks.Task.Run(async () =>
        {
            var state = await UpdateChannel.CurrentAsync();
            Avalonia.Threading.Dispatcher.UIThread.Post(() =>
            {
                switch (state)
                {
                    case UpdateChannel.State.Releases or UpdateChannel.State.Testing:
                        box.SelectedIndex = state == UpdateChannel.State.Testing ? 1 : 0;
                        box.IsEnabled = true;
                        note.Text = state == UpdateChannel.State.Testing ? testingNote : releasesNote;
                        break;
                    case UpdateChannel.State.Off:
                        box.IsVisible = false;
                        note.Text = "Updates from Crimson Banner OS's repository are off (sudo crimson-repo enable os turns them on).";
                        break;
                    case UpdateChannel.State.OwnBuilds:
                        box.IsVisible = false;
                        note.Text = "This system installs your own builds (./install-arch.sh), so it has no channel: ./install-arch.sh --pull updates it.";
                        break;
                    default:
                        box.IsVisible = false;
                        note.Text = "The update channel can't be read here (crimson-repo is missing).";
                        break;
                }
                loading = false;
            });
        });
    }

    /// <summary>The system's packages: what's waiting, installed by Software on Arch (pacman) and here through
    /// PackageKit elsewhere.</summary>
    private static void SystemPackagesSection(StackPanel p)
    {
        // everything else on the system: its packages, through PackageKit
        p.Children.Add(Eyebrow("SYSTEM PACKAGES"));
        var sysNote = Note("Looking for PackageKit…");
        var sysList = new StackPanel { Spacing = 2 };
        var bar = new ProgressBar { Maximum = 100, Height = 6, MaxWidth = 360, HorizontalAlignment = HorizontalAlignment.Left, IsVisible = false };
        var sysButtons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        p.Children.Add(sysNote);
        p.Children.Add(sysButtons);
        p.Children.Add(bar);
        p.Children.Add(sysList);
        List<PackageUpdate> pending = new();
        Button? checkSys = null, install = null;
        async System.Threading.Tasks.Task Check(bool refresh)
        {
            checkSys!.IsEnabled = install!.IsEnabled = false;
            sysNote.Text = refresh ? "Refreshing the package lists…" : "Checking…";
            var (list, err) = await SystemUpdates.CheckAsync(refresh);
            checkSys.IsEnabled = true;
            pending = list;
            sysList.Children.Clear();
            if (err != null) { sysNote.Text = "Couldn't check: " + err; return; }
            int sec = list.Count(u => u.Security);
            sysNote.Text = list.Count == 0 ? "The system is up to date."
                : $"{list.Count} update{(list.Count == 1 ? "" : "s")} waiting" + (sec > 0 ? $", {sec} for security." : ".");
            foreach (var u in list.Take(60))
                sysList.Children.Add(new TextBlock { Text = (u.Security ? "● " : "  ") + u.Name + "  " + u.Version, Classes = { "caption" } });
            if (list.Count > 60) sysList.Children.Add(Note($"…and {list.Count - 60} more."));
            install.IsEnabled = list.Count > 0 || SystemUpdates.UsePacman;
            SettingsStore.Current.LastSystemUpdateCheck = DateTime.Now; SettingsStore.Save();
        }
        checkSys = Btn("Check for system updates", () => _ = Check(true));
        // on Arch, Software installs them, with the programs' own updates (Flatpak, AppImages)
        install = SystemUpdates.UsePacman ? Btn("Open Software", SystemUpdates.OpenUpdates, true) : Btn("Install updates", async () =>
        {
            install!.IsEnabled = checkSys!.IsEnabled = false;
            bar.IsVisible = true; bar.Value = 0;
            sysNote.Text = "Installing… (you'll be asked for the administrator password)";
            var err = await SystemUpdates.InstallAsync(pending, pct => Avalonia.Threading.Dispatcher.UIThread.Post(() => bar.Value = pct));
            bar.IsVisible = false;
            checkSys.IsEnabled = true;
            if (err != null) { sysNote.Text = "The updates weren't installed: " + err; install.IsEnabled = true; return; }
            sysNote.Text = "Updates installed. Restart if the kernel or graphics drivers were among them.";
            sysList.Children.Clear();
            pending = new();
        }, true);
        install.IsEnabled = SystemUpdates.UsePacman;
        if (SystemUpdates.UsePacman)
            p.Children.Insert(p.Children.IndexOf(sysButtons), Note("Software installs them, together with your programs' updates."));
        _ = System.Threading.Tasks.Task.Run(async () =>
        {
            bool pk = await SystemUpdates.AvailableAsync();
            Avalonia.Threading.Dispatcher.UIThread.Post(() =>
            {
                if (pk)
                {
                    sysButtons.Children.Add(checkSys);
                    sysButtons.Children.Add(install);
                    sysNote.Text = SettingsStore.Current.LastSystemUpdateCheck is { } t ? $"Last checked {t:d MMM yyyy, HH:mm}." : "Not checked yet.";
                    _ = Check(false);
                    return;
                }
                sysNote.Text = "Install PackageKit to see and install the system's updates here (Arch/CachyOS: pacman -S packagekit).";
                if (SystemUpdates.TerminalCommand(ProcessUtil.Which) is { } cmd)
                    sysButtons.Children.Add(Btn("Update in Terminal", () => ProcessUtil.RunInTerminal(cmd.Exe, cmd.Args)));
            });
        });
    }

    // ═════════════════════════════════ Diagnostics ═════════════════════════════════
    public static Control DiagnosticsPage()
    {
        var p = Page("Diagnostics", "System facts and error logs, to help find out why something doesn't work. Nothing is sent anywhere.");
        p.Children.Add(Eyebrow("THIS SYSTEM"));
        var facts = new Grid { ColumnDefinitions = new ColumnDefinitions("170,*") };
        int row = 0;
        foreach (var (k, v) in Diagnostics.SystemFacts())
        {
            facts.RowDefinitions.Add(new RowDefinition(GridLength.Auto));
            var a = new TextBlock { Text = k, Opacity = 0.7, Margin = new Thickness(0, 2) };
            var b = new SelectableTextBlock { Text = v, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 2) };
            Grid.SetRow(a, row); Grid.SetRow(b, row); Grid.SetColumn(b, 1);
            facts.Children.Add(a); facts.Children.Add(b);
            row++;
        }
        p.Children.Add(Card(facts));

        p.Children.Add(Eyebrow("GRAPHICS ACCELERATION"));
        var modes = new[] { ("auto", "Automatic — use the GPU where it works"), ("gpu", "Always use the GPU"), ("software", "Software only (most compatible)") };
        var gfx = new ComboBox { ItemsSource = modes.Select(m => m.Item2).ToList(), MinWidth = 300 };
        gfx.SelectedIndex = Math.Max(0, Array.FindIndex(modes, m => m.Item1 == (SettingsStore.Current.Graphics ?? "auto")));
        Avalonia.Automation.AutomationProperties.SetName(gfx, "Graphics acceleration");
        var gfxNote = Note("Automatic: the browser renders pages and decodes video on the GPU whenever the display allows it; "
                           + "Crimson Banner's own windows use the GPU when a compositor (picom) runs as well. Changes apply after Crimson Banner OS restarts.");
        gfx.SelectionChanged += (_, _) =>
        {
            if (gfx.SelectedIndex < 0) return;
            SettingsStore.Current.Graphics = modes[gfx.SelectedIndex].Item1;
            SettingsStore.Save();
            gfxNote.Text = "Saved — restart Crimson Banner OS (Shut down, then start it again) to apply.";
        };
        p.Children.Add(gfx);
        p.Children.Add(gfxNote);

        Control LogBox(string title, string file)
        {
            var text = Diagnostics.Tail(AppPaths.ConfigFile(file), 60).Trim();
            var box = new TextBox
            {
                Text = text.Length == 0 ? "(empty — no errors recorded)" : text, IsReadOnly = true, AcceptsReturn = true,
                FontFamily = new FontFamily("DejaVu Sans Mono,Liberation Mono,monospace"), FontSize = 11.5,
                MaxHeight = 220, TextWrapping = TextWrapping.NoWrap
            };
            Avalonia.Automation.AutomationProperties.SetName(box, title);
            return new StackPanel { Spacing = 4, Children = { Eyebrow(title), box } };
        }
        p.Children.Add(Eyebrow("HOVER PROBLEMS"));
        var trace = new CheckBox
        {
            Content = "Record pointer activity: which buttons and menu items the pointer enters and leaves",
            IsChecked = SettingsStore.Current.TracePointer
        };
        trace.IsCheckedChanged += (_, _) => { SettingsStore.Current.TracePointer = trace.IsChecked == true; SettingsStore.Save(); };
        p.Children.Add(trace);
        p.Children.Add(Note("For highlights that blink or flicker: turn this on, sign out and back in, move the pointer over the "
                            + "things that blink for a few seconds, then Export diagnostics. It records only pointer positions over "
                            + "Crimson Banner's own controls, stays on this computer, and is turned off again here."));
        p.Children.Add(LogBox("ERRORS (crash.log)", "crash.log"));
        p.Children.Add(LogBox("BROWSER (browser.log)", "browser.log"));

        var status = Note("");
        p.Children.Add(Row(
            Btn("Export diagnostics…", () =>
            {
                try
                {
                    var desk = Path.Combine(AppPaths.Home, "Desktop");
                    var folder = Directory.Exists(desk) ? desk : AppPaths.Home;
                    var zip = Diagnostics.Export(folder);
                    status.Text = "Saved " + zip;
                    Notifier.Show("Diagnostics exported", Path.GetFileName(zip) + " — attach it to a bug report.", "files",
                        new NotificationAction("Show in folder", () => FilesLauncher.Open(folder)));
                }
                catch (Exception ex) { status.Text = "Couldn't export: " + ex.Message; }
            }, true),
            Btn("Copy system facts", () =>
            {
                var sb = new System.Text.StringBuilder();
                foreach (var (k, v) in Diagnostics.SystemFacts()) sb.Append(k).Append(": ").Append(v).Append('\n');
                ClipboardHistory.Use(sb.ToString());
                status.Text = "Copied.";
            }),
            Btn("Open logs folder", () => FilesLauncher.Open(AppPaths.ConfigDir)),
            Btn("Clear logs", () => { Diagnostics.ClearLogs(); status.Text = "Logs cleared. Reopen this page to refresh."; })));
        p.Children.Add(status);
        return p;
    }
}
