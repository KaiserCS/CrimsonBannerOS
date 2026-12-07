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
    // ═════════════════════════════════ Accessibility ═════════════════════════════════
    public static Control Accessibility()
    {
        var st = SettingsStore.Current;
        var p = Page("Accessibility", "Make Crimson Banner OS easier to see, hear and use with the keyboard.");
        void Changed() { SettingsStore.Save(); WindowManager.RaiseChanged(); }

        p.Children.Add(Eyebrow("SIZE"));
        var sizes = new[] { 1.0, 1.25, 1.5, 1.75, 2.0 };
        var size = new ComboBox
        {
            ItemsSource = sizes.Select(v => $"{v * 100:0}%" + (v == 1.0 ? " (normal)" : "")).ToList(),
            SelectedIndex = Math.Max(0, Array.FindIndex(sizes, v => Math.Abs(v - st.UiScale) < 0.01)), MinWidth = 200
        };
        Avalonia.Automation.AutomationProperties.SetName(size, "Size of text and controls");
        var sizeNote = Note(Environment.GetEnvironmentVariable("AVALONIA_GLOBAL_SCALE_FACTOR") is { } now ? $"Now: {now}×." : "");
        size.SelectionChanged += (_, _) =>
        {
            if (size.SelectedIndex < 0) return;
            st.UiScale = sizes[size.SelectedIndex]; Changed();
            sizeNote.Text = "The new size is used the next time you sign in (Crimson Online, Writer and the other apps follow it).";
        };
        p.Children.Add(Row(new TextBlock { Text = "Text and controls", Width = 160, VerticalAlignment = VerticalAlignment.Center }, size));
        p.Children.Add(sizeNote);

        p.Children.Add(Eyebrow("SEEING"));
        CheckBox Toggle(string text, bool value, Action<bool> set)
        {
            var c = new CheckBox { Content = text, IsChecked = value };
            c.IsCheckedChanged += (_, _) => { set(c.IsChecked == true); Changed(); };
            return c;
        }
        p.Children.Add(Toggle("High contrast — black and white text, strong borders, thick focus outline", st.HighContrast, v => { st.HighContrast = v; ThemeService.Apply(); }));
        p.Children.Add(Toggle("Large mouse pointer (at once inside redstar-comp; elsewhere new programs now, everything at next sign-in)", st.LargeCursor, v => { st.LargeCursor = v; AccessibleNames.ApplyPointerSize(); }));
        p.Children.Add(Toggle("Reduce motion — no fades or blinking cursors; web pages are asked to keep still", st.ReduceMotion, v => st.ReduceMotion = v));

        p.Children.Add(Eyebrow("HEARING"));
        var sounds = new CheckBox { Content = "Play system sounds (start-up, sign-in, notifications, errors)", IsChecked = SystemSounds.Enabled };
        sounds.IsCheckedChanged += (_, _) => SystemSounds.Enabled = sounds.IsChecked == true;
        p.Children.Add(sounds);
        p.Children.Add(Row(Btn("Play start-up", () => SystemSounds.Play("startup", true)), Btn("Play notification", () => SystemSounds.Play("notify", true)), Btn("Play error", () => SystemSounds.Play("error", true))));
        p.Children.Add(Note("Notifications always show on screen as well, and stay in the notification centre. The sounds themselves (their theme) are chosen in Settings → Sound."));

        p.Children.Add(Eyebrow("KEYBOARD"));
        p.Children.Add(Note("Tab and Shift+Tab move between controls; the one with keyboard focus gets an outline in your accent colour. Space or Enter presses it, Esc closes menus and dialogs. Super opens Start; Alt+Tab switches windows."));
        p.Children.Add(Btn("Show all shortcuts", () => Utilities.Launch("welcome", "--shortcuts")));

        p.Children.Add(Eyebrow("SCREEN READER"));
        var reader = new CheckBox { Content = "Read the screen aloud (Orca) · Super+Alt+S", IsChecked = SettingsStore.Current.ScreenReaderOn, IsEnabled = ScreenReader.Installed };
        reader.IsCheckedChanged += async (_, _) =>
        {
            SettingsStore.Current.ScreenReaderOn = reader.IsChecked == true;
            SettingsStore.Save();
            if (reader.IsChecked == true) ScreenReader.Start(); else await ScreenReader.StopAsync();
        };
        p.Children.Add(reader);
        p.Children.Add(Card(Note(ScreenReader.Installed
            ? "Orca reads Crimson Banner's windows (through Avalonia's AT-SPI support), Crimson Online and other GTK and Qt programs. Its own settings open with Orca+Space."
              + (InputIsolation.InRedStarComp ? " Inside redstar-comp some of Orca's own keyboard commands may not work yet; under X11 they all do." : "")
            : "Install Orca to have the screen read aloud (Arch/CachyOS: pacman -S orca).")));
        p.Children.Add(Eyebrow("ON-SCREEN KEYBOARD"));
        p.Children.Add(OnScreenKeyboard.Program != null ? Btn("Show the on-screen keyboard", OnScreenKeyboard.Toggle) : Note(OnScreenKeyboard.WhyNot));
        return p;
    }

    // ═════════════════════════════════ Red Star Online ═════════════════════════════════
    /// <summary>The browser's settings. Red Star Online reads the same file (browser-data.json) and picks changes up when
    /// one of its windows is next focused. Each handler reads <see cref="BrowserData.Settings"/> afresh, because the file
    /// is reloaded when the browser writes it.</summary>
    public static Control OnlinePage()
    {
        static BrowserSettings S() => BrowserData.Settings;
        var p = Page("Crimson Online", "Search, privacy, blocked sites and imports for the web browser.");
        if (RedStarOnline.ProgramPath() == null)
            p.Children.Add(Card(Note("Crimson Online isn't installed: build it with browser/build.sh and run install-session.sh. These settings are kept for when it is.")));
        CheckBox Toggle(string text, bool value, Action<bool> set)
        {
            var c = new CheckBox { Content = text, IsChecked = value };
            c.IsCheckedChanged += (_, _) => { set(c.IsChecked == true); BrowserData.Save(); };
            return c;
        }

        p.Children.Add(Eyebrow("SEARCH"));
        var engines = new ComboBox { ItemsSource = BrowserData.Engines.Select(e => e.Name).ToList(), SelectedItem = S().SearchEngine, MinWidth = 200 };
        engines.SelectionChanged += (_, _) => { if (engines.SelectedItem is string n) { S().SearchEngine = n; BrowserData.Save(); } };
        p.Children.Add(Row(new TextBlock { Text = "Search engine", Width = 160, VerticalAlignment = VerticalAlignment.Center }, engines));

        p.Children.Add(Eyebrow("GENERAL"));
        p.Children.Add(Toggle("Show the bookmarks bar", S().ShowBookmarksBar, v => S().ShowBookmarksBar = v));
        p.Children.Add(Toggle("Reopen the previous tabs when Crimson Online starts", S().RestoreSession, v => S().RestoreSession = v));
        p.Children.Add(Toggle("Remember browsing history", S().SaveHistory, v => S().SaveHistory = v));

        p.Children.Add(Eyebrow("PRIVACY AND SAFETY"));
        p.Children.Add(Toggle("Block ads and trackers (EasyList, EasyPrivacy, Peter Lowe's list)", S().BlockTrackers, v => S().BlockTrackers = v));
        p.Children.Add(Note("The lists are downloaded by the browser and refreshed every few days; its menu shows how many rules are in use."));
        var allow = new StackPanel { Spacing = 4 };
        void FillAllow()
        {
            allow.Children.Clear();
            var sites = S().TrackerAllowSites.ToList();
            if (sites.Count == 0) { allow.Children.Add(Note("Blocking is on for every site.")); return; }
            allow.Children.Add(Note("Sites where blocking is turned off:"));
            foreach (var h in sites)
            {
                var host = h;
                allow.Children.Add(Row(new TextBlock { Text = host, VerticalAlignment = VerticalAlignment.Center, Width = 260 },
                    Btn("Block again", () => { S().TrackerAllowSites.Remove(host); BrowserData.Save(); FillAllow(); })));
            }
        }
        FillAllow();
        p.Children.Add(allow);

        p.Children.Add(Note("Blocked sites: one address per line. These sites and their subdomains won't load."));
        var blocked = new TextBox { Text = S().BlockedSites, AcceptsReturn = true, Height = 110, MaxWidth = 480, HorizontalAlignment = HorizontalAlignment.Left,
            PlaceholderText = "example.com\nanother-site.org", TextWrapping = TextWrapping.NoWrap };
        blocked.LostFocus += (_, _) => { S().BlockedSites = blocked.Text ?? ""; BrowserData.Save(); };
        p.Children.Add(blocked);

        p.Children.Add(Eyebrow("CLEAR BROWSING DATA"));
        var range = new ComboBox { ItemsSource = new[] { "Last hour", "Last 24 hours", "Last 7 days", "All time" }, SelectedIndex = 3, MinWidth = 160 };
        var hist = new CheckBox { Content = "Browsing history (in the time range)", IsChecked = true };
        var cook = new CheckBox { Content = "Cookies and other site data (all time; signs you out of sites)", IsChecked = false };
        var cache = new CheckBox { Content = "Cached images and files (all time)", IsChecked = true };
        var site = new CheckBox { Content = "Site permissions and zoom levels", IsChecked = false };
        var clearNote = Note("");
        p.Children.Add(Row(new TextBlock { Text = "History from", Width = 160, VerticalAlignment = VerticalAlignment.Center }, range));
        p.Children.Add(hist); p.Children.Add(cook); p.Children.Add(cache); p.Children.Add(site);
        p.Children.Add(Btn("Clear data", () =>
        {
            var done = new List<string>();
            if (hist.IsChecked == true)
            {
                long now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
                long cutoff = range.SelectedIndex switch { 0 => now - 3600, 1 => now - 86400, 2 => now - 7 * 86400, _ => 0 };
                BrowserData.Store.History.RemoveAll(h => h.Time >= cutoff);
                done.Add("history");
            }
            if (site.IsChecked == true) { S().SitePermissions.Clear(); S().SiteZoom.Clear(); done.Add("site permissions and zoom"); }
            if (done.Count > 0) BrowserData.FlushNow();
            var what = new List<string>();
            if (cook.IsChecked == true) what.Add("cookies");
            if (cache.IsChecked == true) what.Add("cache");
            if (what.Count > 0)
            {
                if (RedStarOnline.ClearData(what.ToArray())) done.AddRange(what.Select(w => w == "cookies" ? "cookies and site data" : "the cache"));
                else done.Add("(cookies and the cache need Crimson Online installed)");
            }
            clearNote.Text = done.Count > 0 ? "Cleared: " + string.Join(", ", done) + "." : "Nothing was cleared.";
        }, true));
        p.Children.Add(clearNote);

        p.Children.Add(Eyebrow("SITE PERMISSIONS"));
        var perms = new StackPanel { Spacing = 4 };
        void FillPerms()
        {
            perms.Children.Clear();
            var all = S().SitePermissions.OrderBy(k => k.Key).ToList();
            if (all.Count == 0) { perms.Children.Add(Note("No saved choices for camera, microphone, location or notifications.")); return; }
            foreach (var kv in all)
            {
                var key = kv.Key; var parts = key.Split('|');
                perms.Children.Add(Row(new TextBlock { Text = (kv.Value ? "Allowed: " : "Blocked: ") + parts[0] + " — " + (parts.Length > 1 ? parts[1] : ""), VerticalAlignment = VerticalAlignment.Center },
                    Btn("Forget", () => { S().SitePermissions.Remove(key); BrowserData.Save(); FillPerms(); })));
            }
        }
        FillPerms();
        p.Children.Add(perms);

        p.Children.Add(Eyebrow("PAGE ZOOM"));
        var zooms = new StackPanel { Spacing = 4 };
        void FillZoom()
        {
            zooms.Children.Clear();
            var all = S().SiteZoom.OrderBy(k => k.Key).ToList();
            if (all.Count == 0) { zooms.Children.Add(Note("No sites have their own zoom.")); return; }
            foreach (var kv in all)
            {
                var key = kv.Key;
                zooms.Children.Add(Row(new TextBlock { Text = key + " — " + (int)Math.Round(kv.Value * 100) + "%", VerticalAlignment = VerticalAlignment.Center },
                    Btn("Reset", () => { S().SiteZoom.Remove(key); BrowserData.Save(); FillZoom(); })));
            }
        }
        FillZoom();
        p.Children.Add(zooms);

        p.Children.Add(Eyebrow("IMPORT BOOKMARKS AND HISTORY"));
        p.Children.Add(Note("Copies from Firefox, Chrome, Chromium, Brave, Edge, Vivaldi or Opera on this computer. Nothing is duplicated or removed."));
        var importStatus = Note("");
        var found = BrowserImport.Detect();
        if (found.Count == 0) p.Children.Add(Note("No other browsers were found on this computer."));
        foreach (var src in found)
        {
            var sc = src;
            Button? btn = null;
            btn = Btn("Import", async () =>
            {
                btn!.IsEnabled = false;
                importStatus.Text = "Importing from " + sc.Name + "…";
                var r = await BrowserImport.ImportAsync(sc, true, true);
                btn.IsEnabled = true;
                importStatus.Text = $"{sc.Name}: {r.Bookmarks} new bookmarks, {r.History} history entries." + (r.Note != null ? " " + r.Note : "");
            });
            p.Children.Add(Row(btn, new TextBlock { Text = sc.Name, VerticalAlignment = VerticalAlignment.Center }));
        }
        p.Children.Add(importStatus);
        return p;
    }

    // ═════════════════════════════════ Startup apps ═════════════════════════════════
    /// <summary>Programs that start at sign-in (the standard autostart folders; Autostart).</summary>
    public static Control StartupPage()
    {
        var p = Page("Startup apps", "Programs that start when you sign in to Crimson Banner OS.");
        var run = new CheckBox { Content = "Start these programs when I sign in", IsChecked = SettingsStore.Current.RunAutostart };
        run.IsCheckedChanged += (_, _) => { SettingsStore.Current.RunAutostart = run.IsChecked == true; SettingsStore.Save(); };
        p.Children.Add(run);
        p.Children.Add(Note(Autostart.IsSession
            ? "They come from ~/.config/autostart and /etc/xdg/autostart, the same folders other desktops use."
            : "Crimson Banner OS is running on top of another desktop, which starts these itself; switching them on or off here changes it for that desktop too."));
        var list = new StackPanel { Spacing = 6 };
        void Fill()
        {
            list.Children.Clear();
            var all = Autostart.All();
            var desktops = Autostart.Desktops();
            if (all.Count == 0) list.Children.Add(Note("Nothing starts at sign-in."));
            foreach (var e in all)
            {
                var entry = e;
                var notHere = !entry.Hidden && !entry.RunsHere(desktops);
                var box = new CheckBox { Content = entry.Name + (notHere ? "  (only for other desktops)" : ""), IsChecked = !entry.Hidden, IsEnabled = !notHere };
                ToolTip.SetTip(box, (entry.Comment is { Length: > 0 } c ? c + "\n" : "") + entry.Exec);
                box.IsCheckedChanged += (_, _) =>
                {
                    try { Autostart.SetEnabled(entry, box.IsChecked == true); }
                    catch (Exception ex) { Notifier.Show("Startup apps", "Couldn't change it: " + ex.Message, "settings"); }
                    Fill();
                };
                if (entry.UserFile && !entry.HasSystemFile)
                    list.Children.Add(Row(box, Btn("Remove", () => { try { Autostart.Remove(entry); } catch { } Fill(); })));
                else list.Children.Add(box);
            }
        }
        Fill();
        p.Children.Add(Eyebrow("STARTS AT SIGN-IN"));
        p.Children.Add(list);

        p.Children.Add(Eyebrow("ADD A PROGRAM"));
        var apps = DesktopEntries.All().OrderBy(a => a.Name, StringComparer.OrdinalIgnoreCase).ToList();
        var pick = new ComboBox { ItemsSource = apps.Select(a => a.Name).ToList(), MinWidth = 280, PlaceholderText = "Choose an installed program" };
        p.Children.Add(Row(pick, Btn("Add", () =>
        {
            if (pick.SelectedIndex < 0) return;
            try { Autostart.Add(apps[pick.SelectedIndex]); } catch (Exception ex) { Notifier.Show("Startup apps", "Couldn't add it: " + ex.Message, "settings"); }
            pick.SelectedIndex = -1;
            Fill();
        })));
        return p;
    }
}
