// SPDX-License-Identifier: GPL-3.0-or-later
using System.Linq;
using RedStarOS.Services;
using Xunit;

namespace RedStarOS.Tests;

/// <summary>The shell's apps that are programs of their own now (utilities/): started from the Start menu's entries,
/// and their windows shown as those apps.</summary>
public class UtilitiesTests
{
    [Theory]
    [InlineData("calculator", "org.redstaros.Calculator")]
    [InlineData("clock", "org.redstaros.Clock")]
    [InlineData("notes", "org.redstaros.Notes")]
    [InlineData("voicememos", "org.redstaros.VoiceMemos")]
    [InlineData("imageviewer", "org.redstaros.ImageViewer")]
    [InlineData("camera", "org.redstaros.Camera")]
    [InlineData("screenshot", "org.redstaros.Screenshot")]
    [InlineData("recorder", "org.redstaros.ScreenRecorder")]
    [InlineData("calendar", "org.redstaros.Calendar")]
    [InlineData("pong", "org.redstaros.Pong")]
    [InlineData("blocks", "org.redstaros.Blocks")]
    [InlineData("mahjongg", "org.redstaros.Mahjongg")]
    [InlineData("gems", "org.redstaros.Gems")]
    [InlineData("taskmgr", "org.redstaros.TaskManager")]
    [InlineData("disks", "org.redstaros.Disks")]
    [InlineData("software", "org.redstaros.Software")]
    [InlineData("settings", "org.redstaros.Settings")]
    [InlineData("terminal", "org.redstaros.Terminal")]
    [InlineData("files", "org.redstaros.Files")]
    [InlineData("studio", "org.redstaros.Studio")]
    [InlineData("sheets", "org.redstaros.Sheets")]
    [InlineData("paint", "org.redstaros.Paint")]
    public void Their_windows_are_the_shells_apps(string id, string windowId)
    {
        Assert.Equal(id, Utilities.AppFor(windowId, windowId));                     // Wayland: the app id
        var program = System.Array.Find(Utilities.All, u => u.Id == id).Program;
        Assert.Equal(id, Utilities.AppFor(program, "Whatever"));                     // X11: the class's instance
        var app = AppRegistry.Find(id);
        Assert.NotNull(app);
        Assert.Null(app!.Create);                                                    // started as a program
        Assert.NotNull(app.Run);
    }

    [Fact]
    public void Native_settings_can_open_only_known_pages()
    {
        Assert.True(SettingsLauncher.HasPage("Region & keyboard"));
        Assert.True(SettingsLauncher.HasPage("About"));
        Assert.False(SettingsLauncher.HasPage("Unknown"));
        Assert.Contains(SettingsLauncher.PageDirectory(), p => p.StartsWith("Software Updates\t"));
        Assert.NotNull(ShellService.Check("OpenSettingsUtility", new object[] { "unknown" }));
        Assert.Null(ShellService.Check("PreviewSound", new object[] { "notify" }));
        Assert.NotNull(ShellService.Check("PreviewSound", new object[] { "/tmp/test.wav" }));
        Assert.NotNull(ShellSettings.Check("CursorTheme", "/tmp/unknown-theme"));
        Assert.Null(ShellSettings.Check("CursorSize", "48"));
        Assert.NotNull(ShellSettings.Check("CursorSize", "500"));
        Assert.NotNull(ShellSettings.Check("Pin.missing-app", "true"));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "WallpaperFolder" }));
    }

    [Theory]
    [InlineData("Budget.xlsx")]
    [InlineData("Budget.CSV")]
    [InlineData("Budget.tsv")]
    public void Spreadsheet_files_belong_to_native_Sheets(string path)
    {
        Assert.Equal("Sheets", FileOpener.RedStarAppFor(path));
        Assert.Equal("sheets", DefaultApps.KindFor(path)?.Id);
        Assert.Equal("crimson-sheets", System.Array.Find(Utilities.All, u => u.Id == "sheets").Program);
    }

    [Fact]
    public void The_GTK_panels_reach_only_their_own_actions()
    {
        Assert.Null(ShellService.Check("PanelState", new object[0]));
        Assert.Null(ShellService.Check("Notifications", new object[0]));
        Assert.Null(ShellService.Check("PanelAction", new object[] { "dnd" }));
        Assert.Null(ShellService.Check("PanelAction", new object[] { "shutdown" }));
        Assert.NotNull(ShellService.Check("PanelAction", new object[] { "rm -rf" }));
        Assert.NotNull(ShellService.Check("PanelAction", new object[0]));
        Assert.Null(ShellService.Check("ClipboardAction", new object[] { "pin", "some text" }));
        Assert.NotNull(ShellService.Check("ClipboardAction", new object[] { "upload", "some text" }));
        Assert.NotNull(ShellService.Check("ClipboardAction", new object[] { "pin" }));
        // the program is started with the panel and where its right edge goes; only known panels
        Assert.Equal(new[] { "clipboard", "--at", "1912" }, Panels.Arguments("clipboard", 1912));
        Assert.Equal(new[] { "sidebar", "--at", "1912", "--height", "1000" }, Panels.Arguments("sidebar", 1912, 1000));
        Assert.Contains("power", Panels.Names);
    }

    [Fact]
    public void Settings_reaches_what_its_panels_need_and_nothing_else()
    {
        Assert.NotNull(ShellService.Check("OpenLegacySettingsPage", new object[] { "Bluetooth" }));     // the old window is gone
        Assert.Null(ShellService.Check("ClearBrowserData", new object[] { new List<object> { "history", "cache" }, 3 }));
        Assert.NotNull(ShellService.Check("ClearBrowserData", new object[] { new List<object> { "everything" }, 3 }));
        Assert.NotNull(ShellService.Check("ClearBrowserData", new object[] { new List<object> { "history" }, 9 }));
        Assert.Null(ShellService.Check("ForgetBrowserSite", new object[] { "zoom", "example.org" }));
        Assert.NotNull(ShellService.Check("ForgetBrowserSite", new object[] { "cookies", "example.org" }));
        Assert.Null(ShellService.Check("SetLockPassword", new object[] { "old", "new" }));
        Assert.Null(ShellService.Check("SetDisplayOutput", new object[] { "HDMI-A-1", true, 1920, 1080, 60000, 0, 0, 1.0, 0 }));
        Assert.NotNull(ShellService.Check("SetDisplayOutput", new object[] { "HDMI-A-1", true, 1920, 1080, 60000, 0, 0, 9.0, 0 }));
        Assert.NotNull(ShellService.Check("SetDisplayOutput", new object[] { "HDMI-A-1", true }));
        Assert.Null(ShellSettings.Check("AccountType", "Child"));
        Assert.NotNull(ShellSettings.Check("AccountType", "Root"));
        Assert.Null(ShellSettings.Check("UpdateUrl", ""));
        Assert.Null(ShellSettings.Check("UpdateUrl", "https://api.github.com/repos/KaiserCS/CrimsonBannerOS/releases/latest"));
        Assert.NotNull(ShellSettings.Check("UpdateUrl", "http://example.org/feed"));
        Assert.Null(ShellSettings.Check("SkippedVersion", ""));
        Assert.NotNull(ShellSettings.Check("SkippedVersion", "26.12.2"));
    }

    [Fact]
    public void Night_light_updates_the_two_hours_together()
    {
        Assert.Null(ShellService.Check("SetNightLightHours", new object[] { "21:00", "07:00" }));
        Assert.NotNull(ShellService.Check("SetNightLightHours", new object[] { "21:00", "24:00" }));
        Assert.NotNull(ShellService.Check("SetNightLightHours", new object[] { "21:00" }));
    }

    [Fact]
    public void A_program_runs_in_a_new_terminal_tab_in_its_folder()
    {
        Assert.Equal(new[] { "--dir", "/srv", "--", "htop", "-d", "5" }, TerminalLauncher.Arguments(new[] { "htop", "-d", "5" }, "/srv"));
    }

    [Fact]
    public void Other_windows_are_not()
    {
        Assert.Null(Utilities.AppFor("firefox", "Firefox"));
        Assert.Null(Utilities.AppFor("", ""));
    }

    [Fact]
    public void Their_desktop_entries_are_left_to_the_shell()
    {
        var dir = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "builtin-" + System.Guid.NewGuid().ToString("N"));
        System.IO.Directory.CreateDirectory(dir);
        var f = System.IO.Path.Combine(dir, "crimson-calculator.desktop");
        System.IO.File.WriteAllText(f, "[Desktop Entry]\nType=Application\nName=Calculator\nExec=crimson-calculator\nX-CrimsonBanner-Builtin=calculator\n");
        try { Assert.Null(DesktopEntries.ParseFile(f)); }
        finally { System.IO.Directory.Delete(dir, true); }
    }

    [Fact]
    public void The_shell_reads_the_events_again_after_Calendar_writes_them()
    {
        var file = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "events-" + System.Guid.NewGuid().ToString("N") + ".json");
        CalendarStore.FileOverride = file;
        try
        {
            CalendarStore.Add(new System.DateTime(2026, 12, 2), "14:00", "Library");
            Assert.Single(CalendarStore.All);
            // Calendar (crimson-calendar) adds one, in the same names
            var text = System.IO.File.ReadAllText(file);
            Assert.Contains("\"Title\":\"Library\"", text);
            System.IO.File.WriteAllText(file, text.TrimEnd(']') + ",{\"Id\":\"x\",\"Date\":\"2026-12-03\",\"Time\":\"\",\"Title\":\"Rent\",\"Notified\":false}]");
            System.IO.File.SetLastWriteTimeUtc(file, System.DateTime.UtcNow.AddSeconds(5));
            Assert.Equal(2, CalendarStore.All.Count);
            Assert.Equal("Rent", CalendarStore.ForDate(new System.DateTime(2026, 12, 3)).Single().Title);
        }
        finally
        {
            CalendarStore.FileOverride = null;
            System.IO.File.Delete(file);
        }
    }

    [Fact]
    public void Welcome_is_a_program_of_its_own_but_not_on_the_Start_menu()
    {
        Assert.Equal("welcome", Utilities.AppFor("org.redstaros.Welcome", "org.redstaros.Welcome"));
        Assert.Equal("crimson-welcome", System.Array.Find(Utilities.All, u => u.Id == "welcome").Program);
        Assert.Null(AppRegistry.Find("welcome"));
        // Video: its own program now (GStreamer)
        Assert.Equal("crimson-video", System.Array.Find(Utilities.All, u => u.Id == "video").Program);
        Assert.Equal("video", Utilities.AppFor("org.redstaros.Video", ""));
        Assert.Equal("crimson-music", System.Array.Find(Utilities.All, u => u.Id == "cdplayer").Program);
        Assert.Equal("cdplayer", Utilities.AppFor("org.redstaros.Music", ""));
        // Messenger: its own program now (the Crimson Banner network), still kept from children's accounts
        Assert.Equal("crimson-messenger", System.Array.Find(Utilities.All, u => u.Id == "messenger").Program);
        Assert.True(AppRegistry.Find("messenger")!.RestrictedForChild);
        Assert.Equal("messenger", Utilities.AppFor("org.redstaros.Messenger", ""));
    }

    [Fact]
    public void The_shell_service_checks_what_it_is_asked()
    {
        Assert.Null(ShellService.Check("OpenApp", new object[] { "paint", new System.Collections.Generic.List<object> { "/tmp/a.png" } }));
        Assert.Null(ShellService.Check("OpenApp", new object[] { "files", new System.Collections.Generic.List<object>() }));
        Assert.NotNull(ShellService.Check("OpenApp", new object[] { "nosuchapp", new System.Collections.Generic.List<object>() }));
        Assert.NotNull(ShellService.Check("OpenApp", new object[] { "paint", new System.Collections.Generic.List<object> { "relative.png" } }));
        Assert.NotNull(ShellService.Check("SetWallpaper", new object[] { "/no/such/picture.png" }));
        Assert.Null(ShellService.Check("RecentDocuments", new object[0]));
        Assert.Null(ShellService.Check("ClearRecentDocuments", new object[0]));
        Assert.Null(ShellService.Check("AddRecentDocument", new object[] { "/home/ana/Budget.xlsx" }));
        Assert.NotNull(ShellService.Check("AddRecentDocument", new object[] { "Budget.xlsx" }));
        // the settings Welcome (and later Settings) may change: listed keys, checked values
        Assert.Null(ShellService.Check("SetSetting", new object[] { "Theme", "Light" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "Theme", "Purple" }));
        Assert.Null(ShellService.Check("SetSetting", new object[] { "Accent", "#107c10" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "Accent", "#123456" }));
        Assert.Null(ShellService.Check("SetSetting", new object[] { "UiScale", "1.25" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "UiScale", "9" }));
        Assert.Null(ShellService.Check("SetSetting", new object[] { "UiFont", "" }));
        Assert.Null(ShellService.Check("SetSetting", new object[] { "UiFontSize", "18" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "UiFontSize", "999" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "CursorTheme", "/unknown/theme" }));
        Assert.Null(ShellService.Check("SetSetting", new object[] { "QtStyle", "off" }));
        Assert.Null(ShellService.Check("SetDefaultApp", new object[] { "documents", "system", false }));
        Assert.NotNull(ShellService.Check("SetDefaultApp", new object[] { "documents", "system", "false" }));
        Assert.Null(ShellService.Check("SetStartupEntry", new object[] { "disable", "notes.desktop" }));
        Assert.NotNull(ShellService.Check("SetStartupEntry", new object[] { "unknown", "notes.desktop" }));
        Assert.Null(ShellService.Check("SetKeyboardLayouts", new object[] { new System.Collections.Generic.List<object> { "us", "de:nodeadkeys" } }));
        Assert.NotNull(ShellService.Check("SetKeyboardLayouts", new object[] { "us" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "KeyboardCompose", "unknown" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "HighContrast", "yes" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "PinnedFolders", "/" }));
        Assert.Null(ShellService.Check("SetSetting", new object[] { "TaskbarPin.files", "true" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "TaskbarPin.unknown", "true" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "TaskbarPin.files", "yes" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "TaskbarPinLabel.files", "false" }));
        Assert.Null(ShellService.Check("SetSetting", new object[] { "ScreenOffMinutes", "15" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "SleepMinutes", "-1" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "SleepMinutes", "90" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "BatteryPercent", "100" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "IdleInhibitors", "" }));
        Assert.Null(ShellService.Check("LockScreen", System.Array.Empty<object>()));
        Assert.Null(ShellService.Check("Suspend", System.Array.Empty<object>()));
        Assert.NotNull(ShellService.Check("Suspend", new object[] { "unexpected" }));
        Assert.Null(ShellService.Check("ShowTaskView", System.Array.Empty<object>()));
        Assert.NotNull(ShellService.Check("ShowTaskView", new object[] { "unexpected" }));
        Assert.NotNull(ShellService.Check("ShowOnScreenKeyboard", new object[] { "/unexpected" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "OnScreenKeyboardAvailable", "true" }));
        Assert.Null(ShellService.Check("SetSetting", new object[] { "SoundTheme", SystemSounds.ChimesTheme }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "SoundTheme", "../unlisted" }));
        Assert.Null(ShellService.Check("PreviewSound", new object[] { "notify" }));
        Assert.NotNull(ShellService.Check("PreviewSound", new object[] { "unknown" }));
        Assert.Contains(ShellSettings.Accents(), a => a == "Crimson\t#C8102E");
        Assert.True(ShellSettings.All().ContainsKey("ReduceMotion"));
        Assert.Null(ShellSettings.Check("ScreenOffMinutes", "1"));
        Assert.NotNull(ShellSettings.Check("SleepMinutes", "1"));
        Assert.Null(ShellSettings.Check("SleepMinutes", "120"));
        Assert.NotNull(ShellSettings.Check("ScreenOffMinutes", "-1"));
        Assert.NotNull(ShellSettings.Check("TaskbarLabels", "yes"));
        Assert.NotNull(ShellSettings.Check("BatteryStatus", "Charging"));
        // Wallpapers': the slideshow and its folder, and "" for the default wallpaper
        Assert.Null(ShellService.Check("SetWallpaper", new object[] { "" }));
        Assert.Null(ShellService.Check("SetSetting", new object[] { "SlideshowMinutes", "30" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "SlideshowMinutes", "0" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "SlideshowMinutes", "-5" }));
        Assert.Null(ShellService.Check("SetSetting", new object[] { "WallpaperFolder", "" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "WallpaperFolder", "/no/such/folder" }));
        Assert.NotNull(ShellService.Check("SetSetting", new object[] { "WallpaperPath", "/etc/passwd" }));
        Assert.True(ShellSettings.All().ContainsKey("CollectionFolder"));
        Assert.Equal("settings", Utilities.AppFor("org.redstaros.Wallpaper", ""));
        Assert.NotNull(ShellService.Check("ImportBrowser", new object[] { "/no/such/profile", true, false }));
        Assert.Null(ShellService.Check("PlaySound", new object[] { "camera" }));
        Assert.Null(ShellService.Check("ReloadApps", System.Array.Empty<object>()));
        Assert.NotNull(ShellService.Check("Delete", new object[] { "/" }));
    }
}
