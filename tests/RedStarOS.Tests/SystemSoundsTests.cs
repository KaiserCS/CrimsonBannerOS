// SPDX-License-Identifier: GPL-3.0-or-later
using Avalonia.Headless.XUnit;
using RedStarOS.Services;
using Xunit;

namespace RedStarOS.Tests;

/// <summary>System sounds: themes found and read as the freedesktop Sound Theme Specification says, the two that come
/// with Crimson Banner (built in, and in packaging/sounds), and each of our events in them.</summary>
public class SystemSoundsTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "sounds-test-" + Guid.NewGuid().ToString("N"));
    public SystemSoundsTests() => Directory.CreateDirectory(_dir);
    public void Dispose() { try { Directory.Delete(_dir, true); } catch (IOException) { } }

    private string Theme(string id, string index, params string[] files)
    {
        var d = Path.Combine(_dir, id);
        Directory.CreateDirectory(d);
        File.WriteAllText(Path.Combine(d, "index.theme"), index);
        foreach (var f in files)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Path.Combine(d, f))!);
            File.WriteAllText(Path.Combine(d, f), "x");
        }
        return d;
    }

    [Fact]
    public void A_sound_is_found_in_the_theme_then_what_it_inherits_then_freedesktop()
    {
        var a = Theme("a", "[Sound Theme]\nName=A\nInherits=b\nDirectories=stereo\n\n[stereo]\nOutputProfile=stereo\n",
            "stereo/desktop-login.wav", "stereo/desktop-login.oga");
        var b = Theme("b", "[Sound Theme]\nName=B\nDirectories=stereo\n", "stereo/dialog-error.wav");
        var fd = Theme("freedesktop", "[Sound Theme]\nName=Default\nDirectories=stereo\n", "stereo/bell.oga");
        var dirs = new[] { _dir };
        Assert.Equal(Path.Combine(a, "stereo", "desktop-login.oga"), SystemSounds.FileFor("startup", "a", dirs));   // .oga before .wav
        Assert.Equal(Path.Combine(b, "stereo", "dialog-error.wav"), SystemSounds.FileFor("error", "a", dirs));      // inherited
        Assert.Equal(Path.Combine(fd, "stereo", "bell.oga"), SystemSounds.FileFor("notify", "a", dirs));            // the last name, from freedesktop
        Assert.Null(SystemSounds.FileFor("camera", "a", dirs));
        Assert.Null(SystemSounds.FileFor("startup", "../a", dirs));
    }

    [Fact]
    public void Installed_themes_are_listed_by_their_own_names_after_the_two_that_come_with_the_system()
    {
        Theme("zeta", "[Sound Theme]\nName=Zeta Sounds\n");
        Theme("hidden", "[Sound Theme]\nName=Nope\nHidden=true\n");
        Theme("alpha", "# a comment\n[Sound Theme]\nName=Alpha\n[Other]\nName=Wrong\n");
        Directory.CreateDirectory(Path.Combine(_dir, "not-a-theme"));
        var list = SystemSounds.Themes(new[] { _dir });
        Assert.Equal(new[] { "modern-minimal-ui", "crimson-banner", "alpha", "zeta" }, list.Select(t => t.Id));
        Assert.Equal(new[] { "Modern Minimal UI", "Crimson Banner chimes", "Alpha", "Zeta Sounds" }, list.Select(t => t.Name));
        Assert.Null(list[0].Dir);                                   // built in, not installed here
        Assert.Equal(Path.Combine(_dir, "zeta"), list[3].Dir);
    }

    private static string RepoRoot()
    {
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        while (d != null && !File.Exists(Path.Combine(d.FullName, "VERSION"))) d = d.Parent;
        return d?.FullName ?? throw new InvalidOperationException("VERSION not found above the test's folder");
    }

    [Fact]
    public void Modern_Minimal_UI_as_the_package_installs_it_has_every_event()
    {
        var dirs = new[] { Path.Combine(RepoRoot(), "packaging", "sounds") };
        Assert.Equal("Modern Minimal UI", SystemSounds.ReadIndex(Path.Combine(dirs[0], "modern-minimal-ui", "index.theme"))["Name"]);
        foreach (var e in SystemSounds.Names)
        {
            var f = SystemSounds.FileFor(e, SystemSounds.DefaultTheme, dirs);
            Assert.True(f != null && f.Contains("modern-minimal-ui"), $"{e}: {f}");
            Assert.Equal("OggS"u8.ToArray(), File.ReadAllBytes(f!)[..4]);
        }
    }

    [AvaloniaFact]
    public void Both_built_in_themes_play_without_being_installed()
    {
        var none = new[] { _dir };
        foreach (var e in SystemSounds.Names)
        {
            var mm = SystemSounds.FileFor(e, SystemSounds.DefaultTheme, none);
            Assert.True(mm != null, e);
            Assert.Equal("OggS"u8.ToArray(), File.ReadAllBytes(mm!)[..4]);
            var chime = SystemSounds.FileFor(e, SystemSounds.ChimesTheme, none);
            Assert.True(chime != null && chime.EndsWith(".wav"), e);
            Assert.Equal("RIFF"u8.ToArray(), File.ReadAllBytes(chime!)[..4]);
        }
    }
}
