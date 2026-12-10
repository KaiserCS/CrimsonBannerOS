// SPDX-License-Identifier: GPL-3.0-or-later
using System.IO;
using System.Text.Json;
using RedStarOS.Services;
using Xunit;

namespace RedStarOS.Tests;

/// <summary>
/// What the C# shell and the new desktop (shell/, Vala) must agree on while both exist (DESKTOP-PLAN.md, step 1):
/// the shell's bus interface, and the settings file. shell/test reads the same files.
/// </summary>
public class SharedFilesTests
{
    private static string RepoRoot()
    {
        var d = new DirectoryInfo(System.AppContext.BaseDirectory);
        while (d != null && !File.Exists(Path.Combine(d.FullName, "VERSION"))) d = d.Parent;
        return d?.FullName ?? throw new DirectoryNotFoundException("the repository");
    }

    [Fact]
    public void Both_shells_describe_the_same_bus_interface()
    {
        var file = File.ReadAllText(Path.Combine(RepoRoot(), "shell", "data", "org.redstaros.Shell.xml"));
        Assert.Equal(file, ShellService.Introspection);
    }

    [Fact]
    public void The_settings_fixture_reads_as_the_new_desktop_reads_it()
    {
        var text = File.ReadAllText(Path.Combine(RepoRoot(), "shell", "test", "fixtures", "settings.json"));
        var s = JsonSerializer.Deserialize<Settings>(text)!;
        Assert.Equal(new[] { "files", "online", "music", "linux:/usr/share/applications/steam.desktop" }, s.PinnedApps);
        Assert.Equal(3, s.StartPins.Count);
        Assert.False(s.Clock24h);
        Assert.False(s.TaskbarLabels);
        Assert.Equal("Light", s.Theme);
        Assert.Equal("#2E7D32", s.Accent);
        Assert.Equal(3, s.DesktopCount);
        Assert.Equal("Meetings", s.DesktopNames[2]);
        Assert.Equal(15, s.SlideshowMinutes);
        Assert.Equal(1.25, s.UiScale);
        Assert.Equal(640.5, s.Windows["notes"].W);
        Assert.True(s.ReduceMotion);
        Assert.Null(s.SkippedVersion);
    }
}
