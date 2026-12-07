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
    // ═════════════════════════════════ Power & battery ═════════════════════════════════
    /// <summary>Screen off, lock and sleep when idle (IdleManager), the power mode (power-profiles-daemon), the battery.</summary>
    public static Control PowerPage()
    {
        var p = Page("Power & battery", "What happens when you leave the computer, and how it uses power.");
        var s = SettingsStore.Current;
        if (SystemInfo.BatteryInfo() is { } b)
        {
            p.Children.Add(Eyebrow("BATTERY"));
            p.Children.Add(new TextBlock { Text = $"{b.Percent}%" + (b.Charging ? ", charging" : ", on battery"), FontSize = 20, FontWeight = FontWeight.SemiBold });
            p.Children.Add(new ProgressBar { Value = b.Percent, Maximum = 100, Height = 8, MaxWidth = 320, HorizontalAlignment = HorizontalAlignment.Left });
        }

        p.Children.Add(Eyebrow("WHEN I'M AWAY"));
        int[] offChoices = { 0, 1, 2, 5, 10, 15, 30, 60 }, sleepChoices = { 0, 10, 15, 30, 60, 120 };
        string Min(int m) => m == 0 ? "Never" : m < 60 ? $"After {m} minute{(m == 1 ? "" : "s")}" : $"After {m / 60} hour{(m == 60 ? "" : "s")}";
        ComboBox Pick(int[] choices, int current, Action<int> set)
        {
            var c = new ComboBox { ItemsSource = choices.Select(Min).ToList(), SelectedIndex = Math.Max(0, Array.IndexOf(choices, current)), MinWidth = 200 };
            c.SelectionChanged += (_, _) => { if (c.SelectedIndex >= 0) { set(choices[c.SelectedIndex]); SettingsStore.Save(); IdleManager.Apply(); } };
            return c;
        }
        p.Children.Add(Row(new TextBlock { Text = "Turn the screen off", Width = 180, VerticalAlignment = VerticalAlignment.Center },
            Pick(offChoices, s.ScreenOffMinutes, v => SettingsStore.Current.ScreenOffMinutes = v)));
        p.Children.Add(Row(new TextBlock { Text = "Put the computer to sleep", Width = 180, VerticalAlignment = VerticalAlignment.Center },
            Pick(sleepChoices, s.SleepMinutes, v => SettingsStore.Current.SleepMinutes = v)));
        var lockBox = new CheckBox { Content = "Lock the screen when it turns off and before sleeping", IsChecked = s.LockOnScreenOff };
        lockBox.IsCheckedChanged += (_, _) => { SettingsStore.Current.LockOnScreenOff = lockBox.IsChecked == true; SettingsStore.Save(); };
        p.Children.Add(lockBox);
        var keeping = IdleManager.Inhibitors;
        p.Children.Add(Note(!Autostart.IsSession ? "Crimson Banner OS is running on top of another desktop, which decides this itself."
            : keeping.Count > 0 ? "Keeping the screen on right now: " + string.Join(", ", keeping) + "."
            : "Videos playing in Crimson Online, Video and other players keep the screen on."));
        p.Children.Add(Row(Btn("Lock now", ShellActions.Lock), Btn("Sleep now", ShellActions.Suspend)));

        p.Children.Add(Eyebrow("POWER MODE"));
        var modeNote = Note("");
        var modes = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        p.Children.Add(modes);
        p.Children.Add(modeNote);
        _ = FillPowerModes(modes, modeNote);
        return p;
    }

    private static readonly (string Key, string Label)[] PowerModes = { ("power-saver", "Power saver"), ("balanced", "Balanced"), ("performance", "Performance") };

    private static async System.Threading.Tasks.Task FillPowerModes(StackPanel modes, TextBlock note)
    {
        var ppc = ProcessUtil.Which("powerprofilesctl");
        if (ppc == null) { note.Text = "Install power-profiles-daemon to choose a power mode (pacman -S power-profiles-daemon, then enable its service)."; return; }
        var (code, current) = await ProcessUtil.RunAsync(ppc, new[] { "get" }, 5000);
        var (_, list) = await ProcessUtil.RunAsync(ppc, new[] { "list" }, 5000);
        if (code != 0) { note.Text = "power-profiles-daemon isn't running (systemctl enable --now power-profiles-daemon)."; return; }
        current = current.Trim();
        modes.Children.Clear();
        foreach (var (key, label) in PowerModes)
        {
            if (!list.Contains(key)) continue;
            var k = key;
            var r = new RadioButton { Content = label, GroupName = "powermode", IsChecked = current == key };
            r.IsCheckedChanged += async (_, _) =>
            {
                if (r.IsChecked != true) return;
                var (c, text) = await ProcessUtil.RunAsync(ppc, new[] { "set", k }, 10000);
                note.Text = c == 0 ? label + " is on." : "Couldn't change it: " + text.Trim();
            };
            modes.Children.Add(r);
        }
        note.Text = "Power saver lowers performance to make the battery last; Performance lets the processor run fastest.";
    }

    // ═════════════════════════════════ Date & time ═════════════════════════════════
    public static Control DateTimePage()
    {
        var p = Page("Date & time", "The time zone, setting the clock from the internet, and how the clock looks.");
        var status = Note("");
        var zone = new ComboBox { MinWidth = 280, MaxDropDownHeight = 420, IsEnabled = false };
        var ntp = new CheckBox { Content = "Set the time automatically (network time)", IsEnabled = false };
        p.Children.Add(Eyebrow("TIME ZONE"));
        p.Children.Add(zone);
        p.Children.Add(ntp);
        p.Children.Add(status);
        p.Children.Add(Eyebrow("CLOCK"));
        var h24 = new CheckBox { Content = "24-hour clock", IsChecked = SettingsStore.Current.Clock24h };
        h24.IsCheckedChanged += (_, _) => { SettingsStore.Current.Clock24h = h24.IsChecked == true; SettingsStore.Save(); };
        p.Children.Add(h24);
        _ = Fill();
        async System.Threading.Tasks.Task Fill()
        {
            var info = await RegionSettings.TimeAsync();
            if (info == null) { status.Text = "timedatectl (systemd) isn't available, so the time zone can't be changed here."; return; }
            var zones = await RegionSettings.TimezonesAsync();
            bool loading = true;
            zone.ItemsSource = zones;
            zone.SelectedItem = info.Timezone;
            zone.IsEnabled = ntp.IsEnabled = true;
            ntp.IsChecked = info.Ntp;
            loading = false;
            status.Text = $"Now: {DateTime.Now:dddd d MMMM, HH:mm} ({info.Timezone})" + (info.Ntp ? info.Synchronized ? ", set from the network." : ", waiting for the network time." : ".");
            zone.SelectionChanged += async (_, _) =>
            {
                if (loading || zone.SelectedItem is not string z || z == info.Timezone) return;
                var err = await RegionSettings.RunAsync("timedatectl", "set-timezone", z);
                status.Text = err == null ? $"Time zone: {z}." : "Couldn't change it: " + err;
                if (err == null) { info = info with { Timezone = z }; TimeZoneInfo.ClearCachedData(); }
            };
            ntp.IsCheckedChanged += async (_, _) =>
            {
                if (loading) return;
                var err = await RegionSettings.RunAsync("timedatectl", "set-ntp", ntp.IsChecked == true ? "true" : "false");
                status.Text = err == null ? (ntp.IsChecked == true ? "The time is set from the network." : "Network time is off.") : "Couldn't change it: " + err;
            };
        }
        return p;
    }

    // ═════════════════════════════════ Region & keyboard ═════════════════════════════════
    public static Control RegionPage()
    {
        var p = Page("Region & keyboard", "Keyboard layouts and the system's language.");
        var s = SettingsStore.Current;
        p.Children.Add(Eyebrow("KEYBOARD LAYOUTS"));
        var list = new StackPanel { Spacing = 6 };
        p.Children.Add(list);
        void Save() { SettingsStore.Save(); RegionSettings.ApplyKeyboard(); Fill(); }
        void Fill()
        {
            list.Children.Clear();
            var cur = SettingsStore.Current.KeyboardLayouts;
            if (cur.Count == 0) list.Children.Add(Note("The system's layout is used. Add one to choose your own."));
            for (int i = 0; i < cur.Count; i++)
            {
                int k = i;
                var row = Row(new TextBlock { Text = RegionSettings.Describe(RegionSettings.Layout.Parse(cur[k])), Width = 300, VerticalAlignment = VerticalAlignment.Center },
                    Btn("Up", () => { if (k > 0) { (cur[k - 1], cur[k]) = (cur[k], cur[k - 1]); Save(); } }),
                    Btn("Remove", () => { cur.RemoveAt(k); Save(); }));
                list.Children.Add(row);
            }
        }
        Fill();
        var layouts = RegionSettings.Layouts();
        var layoutBox = new ComboBox { ItemsSource = layouts.Select(l => l.Name).ToList(), MinWidth = 260, MaxDropDownHeight = 420, PlaceholderText = "Layout" };
        var variantBox = new ComboBox { MinWidth = 220, MaxDropDownHeight = 420, PlaceholderText = "Variant" };
        layoutBox.SelectionChanged += (_, _) =>
        {
            if (layoutBox.SelectedIndex < 0) return;
            var l = layouts[layoutBox.SelectedIndex];
            variantBox.ItemsSource = new[] { "Standard" }.Concat(l.Variants.Select(v => v.Name)).ToList();
            variantBox.SelectedIndex = 0;
        };
        p.Children.Add(Row(layoutBox, variantBox, Btn("Add", () =>
        {
            if (layoutBox.SelectedIndex < 0) return;
            var l = layouts[layoutBox.SelectedIndex];
            var v = variantBox.SelectedIndex > 0 ? l.Variants[variantBox.SelectedIndex - 1].Variant : "";
            var code = new RegionSettings.Layout(l.Code, v).ToString();
            var cur = SettingsStore.Current.KeyboardLayouts;
            if (!cur.Contains(code)) cur.Add(code);
            Save();
        })));
        if (layouts.Count == 0) p.Children.Add(Note("XKB's list of layouts wasn't found (xkeyboard-config)."));

        ComboBox Option(string[] keys, string[] labels, string current, Action<string> set)
        {
            var c = new ComboBox { ItemsSource = labels, SelectedIndex = Math.Max(0, Array.IndexOf(keys, current)), MinWidth = 260 };
            c.SelectionChanged += (_, _) => { if (c.SelectedIndex >= 0) { set(keys[c.SelectedIndex]); SettingsStore.Save(); RegionSettings.ApplyKeyboard(); } };
            return c;
        }
        p.Children.Add(Row(new TextBlock { Text = "Switch layouts with", Width = 160, VerticalAlignment = VerticalAlignment.Center },
            Option(new[] { "grp:alt_shift_toggle", "grp:win_space_toggle", "grp:ctrl_shift_toggle", "grp:caps_toggle" },
                   new[] { "Alt+Shift", "Super+Space", "Ctrl+Shift", "Caps Lock" }, s.KeyboardSwitch, v => SettingsStore.Current.KeyboardSwitch = v)));
        p.Children.Add(Row(new TextBlock { Text = "Compose key", Width = 160, VerticalAlignment = VerticalAlignment.Center },
            Option(new[] { "", "compose:ralt", "compose:menu", "compose:rctrl" }, new[] { "None", "Right Alt", "Menu", "Right Ctrl" },
                   s.KeyboardCompose, v => SettingsStore.Current.KeyboardCompose = v)));
        p.Children.Add(Row(new TextBlock { Text = "Caps Lock", Width = 160, VerticalAlignment = VerticalAlignment.Center },
            Option(new[] { "", "caps:escape", "ctrl:nocaps", "caps:none" }, new[] { "Caps Lock", "Escape", "Another Ctrl", "Nothing" },
                   s.KeyboardCapsLock, v => SettingsStore.Current.KeyboardCapsLock = v)));
        p.Children.Add(Note(InputIsolation.InRedStarComp ? "Changes take effect at once." : "Changes take effect at once for this display, and in full at the next sign-in."));
        var sysNote = Note("");
        p.Children.Add(Btn("Use these layouts at the login screen too", async () =>
        {
            var (l, v, o) = RegionSettings.Xkb(SettingsStore.Current);
            if (l.Length == 0) { sysNote.Text = "Add a layout first."; return; }
            var err = await RegionSettings.RunAsync("localectl", "set-x11-keymap", l, "", v, o);
            sysNote.Text = err == null ? "The login screen and new sessions use them too." : "Couldn't change it: " + err;
        }));
        p.Children.Add(sysNote);

        p.Children.Add(Eyebrow("LANGUAGE"));
        var lang = new ComboBox { MinWidth = 280, MaxDropDownHeight = 420, IsEnabled = false };
        var langNote = Note("");
        p.Children.Add(lang);
        p.Children.Add(langNote);
        _ = FillLang();
        async System.Threading.Tasks.Task FillLang()
        {
            var (current, all) = await RegionSettings.LocalesAsync();
            if (all.Count == 0) { langNote.Text = "localectl (systemd) isn't available, or no languages are generated (see /etc/locale.gen)."; return; }
            bool loading = true;
            lang.ItemsSource = all;
            lang.SelectedItem = all.FirstOrDefault(x => x == current);
            lang.IsEnabled = true;
            loading = false;
            langNote.Text = "The system's language and formats (dates, numbers), from the next sign-in. Only languages generated in /etc/locale.gen are listed.";
            lang.SelectionChanged += async (_, _) =>
            {
                if (loading || lang.SelectedItem is not string l || l == current) return;
                var err = await RegionSettings.RunAsync("localectl", "set-locale", "LANG=" + l);
                langNote.Text = err == null ? $"Language: {l}, from the next sign-in." : "Couldn't change it: " + err;
                if (err == null) current = l;
            };
        }
        return p;
    }

    // ═════════════════════════════════ Users ═════════════════════════════════
    /// <summary>The computer's accounts (AccountsService); every change asks for the administrator password.</summary>
    public static Control UsersPage()
    {
        var p = Page("Users", "The people who can sign in to this computer.");
        var list = new StackPanel { Spacing = 8 };
        var note = Note("Loading…");
        p.Children.Add(note);
        p.Children.Add(list);
        Button add = null!;
        add = Btn("Add a user…", async () =>
        {
            var d = new AddUserDialog();
            if (TopLevel.GetTopLevel(p) is Window owner) await d.ShowDialog(owner); else d.Show();
            if (d.Added) await Fill();
        }, true);
        p.Children.Add(add);
        add.IsVisible = false;
        _ = Fill();
        async Task Fill()
        {
            if (!await UserAccounts.AvailableAsync())
            {
                note.Text = "Install AccountsService to manage users here (Arch/CachyOS: pacman -S accountsservice).";
                return;
            }
            List<UserAccount> users;
            try { users = await UserAccounts.ListAsync(); }
            catch (Exception ex) { note.Text = "Couldn't list the users: " + ex.Message; return; }
            add.IsVisible = true;
            note.Text = "Administrators can install software and change system settings. Changes ask for the administrator password.";
            list.Children.Clear();
            foreach (var u in users)
            {
                var a = u;
                var name = new TextBlock { Text = (a.RealName.Length > 0 ? a.RealName : a.UserName) + (a.IsMe ? " (you)" : ""), FontWeight = FontWeight.SemiBold };
                var sub = new TextBlock { Text = a.UserName + " · " + (a.Admin ? "Administrator" : "Standard user"), Classes = { "caption" } };
                var status = Note("");
                async Task Run(Task<string?> t, string ok) { var err = await t; status.Text = err == null ? ok : "Couldn't: " + err; if (err == null) await Fill(); }
                var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
                buttons.Children.Add(Btn("Set password…", async () =>
                {
                    if (TopLevel.GetTopLevel(p) is not Window owner) return;
                    var pw = await Dialogs.Prompt(owner, "Set password", "New password for " + a.UserName);
                    if (string.IsNullOrEmpty(pw)) return;
                    var err = await UserAccounts.SetPasswordAsync(a, pw);
                    status.Text = err == null ? "Password changed." : "Couldn't: " + err;
                }));
                if (!a.IsMe)
                {
                    buttons.Children.Add(Btn(a.Admin ? "Make standard user" : "Make administrator",
                        () => _ = Run(UserAccounts.SetAdminAsync(a, !a.Admin), "Changed.")));
                    buttons.Children.Add(Btn("Remove…", async () =>
                    {
                        if (TopLevel.GetTopLevel(p) is not Window owner) return;
                        int choice = await Dialogs.Ask(owner, "Remove " + a.UserName, $"Remove {a.UserName}'s account? Their home folder can be kept or deleted.",
                            "Keep their files", "Delete their files", "Cancel");
                        if (choice is 0 or 1) await Run(UserAccounts.DeleteAsync(a, choice == 1), "Removed.");
                    }));
                }
                list.Children.Add(Card(new StackPanel { Spacing = 4, Children = { name, sub, buttons, status } }));
            }
        }
        return p;
    }
}
