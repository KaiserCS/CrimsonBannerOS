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
    // ═════════════════════════════════ Account ═════════════════════════════════
    /// <summary>Profile photo, the lock screen's password and the account type (what the Account window had).</summary>
    public static Control Account()
    {
        var st = SettingsStore.Current;
        var p = Page("Account", "Your photo, the lock screen's password and what kind of account this is.");
        var status = new TextBlock { TextWrapping = TextWrapping.Wrap, FontWeight = FontWeight.SemiBold };

        // who
        var photo = new Image { Width = 72, Height = 72, Stretch = Stretch.UniformToFill };
        void ShowPhoto()
        {
            try
            {
                if (!string.IsNullOrEmpty(st.AvatarPath) && File.Exists(st.AvatarPath)) { using var fs = File.OpenRead(st.AvatarPath); photo.Source = new Avalonia.Media.Imaging.Bitmap(fs); }
                else photo.Source = new Avalonia.Media.Imaging.Bitmap(Avalonia.Platform.AssetLoader.Open(new Uri("avares://RedStarOS/Assets/avatar.png")));
            }
            catch { }
        }
        ShowPhoto();
        var change = Btn("Change photo…", async () =>
        {
            if (Owner(p) is not { } owner) return;
            var files = await FileDialogs.Open(owner, new Avalonia.Platform.Storage.FilePickerOpenOptions
            {
                Title = "Choose a profile photo", AllowMultiple = false, FileTypeFilter = new[] { Avalonia.Platform.Storage.FilePickerFileTypes.ImageAll },
            });
            if (files.Count == 0) return;
            try
            {
                await using var stream = await files[0].OpenReadAsync();
                using var ms = new MemoryStream();
                await stream.CopyToAsync(ms);
                // a private copy, so the photo survives the original being moved
                var ext = Path.GetExtension(files[0].Name);
                var dest = AppPaths.ConfigFile("avatar" + (string.IsNullOrEmpty(ext) ? ".png" : ext));
                await File.WriteAllBytesAsync(dest, ms.ToArray());
                st.AvatarPath = dest;
                SettingsStore.Save();
                ShowPhoto();
                status.Text = "Profile photo changed.";
            }
            catch (Exception ex) { status.Text = "That picture couldn't be used: " + ex.Message; }
        });
        var who = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 16, Children =
        {
            new Border { Width = 72, Height = 72, CornerRadius = new CornerRadius(36), ClipToBounds = true, Child = photo },
            new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 6, Children =
            {
                new TextBlock { Text = Environment.UserName, FontSize = 16, FontWeight = FontWeight.SemiBold },
                new TextBlock { Text = "on " + Environment.MachineName, Classes = { "caption" } },
                change,
            } },
        } };
        p.Children.Add(Card(who));

        // the lock screen
        p.Children.Add(Eyebrow("LOCK SCREEN"));
        var sys = new CheckBox { Content = "The lock screen asks for my Linux password", IsChecked = st.LockWithSystemPassword, IsEnabled = SystemAuth.Available };
        ToolTip.SetTip(sys, SystemAuth.Available
            ? "Checked by the system's sign-in rules (PAM, service \"" + SystemAuth.ServiceName + "\"). Turn it off to use a lock password of its own, below."
            : "PAM (libpam) isn't available here, so the lock password below is used.");
        var own = new StackPanel { Spacing = 8 };
        TextBox Pw(string label) { var t = new TextBox { PasswordChar = '●', Width = 260, HorizontalAlignment = HorizontalAlignment.Left, PlaceholderText = label }; Avalonia.Automation.AutomationProperties.SetName(t, label); return t; }
        var current = Pw("Current lock password");
        var fresh = Pw("New lock password");
        var again = Pw("New lock password again");
        own.Children.Add(current); own.Children.Add(fresh); own.Children.Add(again);
        own.Children.Add(Btn("Change the lock password", () =>
        {
            if (!PasswordUtil.Verify(current.Text)) { status.Text = "The current lock password isn't right."; return; }
            if ((fresh.Text ?? "") != (again.Text ?? "")) { status.Text = "The two new passwords aren't the same."; return; }
            PasswordUtil.Set(fresh.Text);
            current.Text = fresh.Text = again.Text = "";
            status.Text = PasswordUtil.HasPassword ? "Lock password changed." : "Lock password removed: the lock screen opens without one.";
        }));
        own.IsVisible = !(sys.IsChecked == true && SystemAuth.Available);
        sys.IsCheckedChanged += (_, _) =>
        {
            st.LockWithSystemPassword = sys.IsChecked == true;
            SettingsStore.Save();
            own.IsVisible = !(sys.IsChecked == true && SystemAuth.Available);
        };
        p.Children.Add(sys);
        p.Children.Add(own);
        p.Children.Add(Btn("Change my Linux password…", () => ProcessUtil.RunInTerminal("passwd", new List<string>())));

        // the kind of account
        p.Children.Add(Eyebrow("ACCOUNT TYPE"));
        var kinds = new (string Id, string Name, string What)[]
        {
            ("Admin", "Administrator", "Can install software and change the system."),
            ("Developer", "Developer", "The same as an administrator account, for now."),
            ("Child", "Child", "Online apps and installed Linux apps are hidden from the Start menu."),
        };
        var group = new StackPanel { Spacing = 6 };
        foreach (var k in kinds)
        {
            var id = k.Id;
            var r = new RadioButton { GroupName = "accounttype", IsChecked = st.AccountType == id, Content = new StackPanel { Spacing = 1, Children =
            {
                new TextBlock { Text = k.Name, FontWeight = FontWeight.SemiBold },
                new TextBlock { Text = k.What, Classes = { "caption" }, TextWrapping = TextWrapping.Wrap },
            } } };
            r.IsCheckedChanged += (_, _) =>
            {
                if (r.IsChecked != true || st.AccountType == id) return;
                st.AccountType = id;
                SettingsStore.Save();
                WindowManager.RaiseChanged();
                status.Text = $"This is now a {k.Name.ToLowerInvariant()} account.";
            };
            group.Children.Add(r);
        }
        p.Children.Add(group);
        p.Children.Add(status);
        return p;
    }
}
