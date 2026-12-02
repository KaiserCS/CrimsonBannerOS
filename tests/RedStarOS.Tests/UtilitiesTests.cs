// SPDX-License-Identifier: GPL-3.0-or-later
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
}
