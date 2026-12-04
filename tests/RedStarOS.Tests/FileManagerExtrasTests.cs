using RedStarOS.Services;
using Xunit;

namespace RedStarOS.Tests;

/// <summary>What the shell's file dialogs share with Files: its stars and pins, Recent (xbel), network names.</summary>
public class FileManagerExtrasTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "rs-extras-" + Guid.NewGuid().ToString("N"));

    public FileManagerExtrasTests() => Directory.CreateDirectory(_root);

    public void Dispose()
    {
        try { Directory.Delete(_root, true); } catch { }
    }

    [Fact]
    public void Stars_and_pins_are_the_ones_Files_keeps()
    {
        var json = Path.Combine(_root, "files.json");
        File.WriteAllText(json, "{ \"Starred\": [\"/home/ana/Budget.ods\", 3], \"Shelf\": [] }");
        Assert.Equal(new[] { "/home/ana/Budget.ods" }, Places.StarredIn(json));
        Assert.Empty(Places.StarredIn(Path.Combine(_root, "none.json")));
        var marks = Path.Combine(_root, "bookmarks");
        File.WriteAllText(marks, "file:///home/ana/Banner%20artwork\nsftp://server/x Server\nfile:///home/ana/Committee Committee work\n");
        Assert.Equal(new[] { "/home/ana/Banner artwork", "/home/ana/Committee" }, Places.PinnedIn(marks));
    }

    [Fact]
    public void Recent_files_from_xbel()
    {
        var doc = Path.Combine(_root, "report.odt");
        File.WriteAllText(doc, "x");
        var xbel = Path.Combine(_root, "recently-used.xbel");
        File.WriteAllText(xbel, $"""
            <?xml version="1.0" encoding="UTF-8"?>
            <xbel version="1.0" xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks">
              <bookmark href="{new Uri(doc).AbsoluteUri}" added="2026-01-02T10:00:00Z" modified="2026-01-03T10:00:00Z" visited="2026-01-04T10:00:00Z" />
              <bookmark href="https://example.com/" added="2026-01-02T10:00:00Z" />
            </xbel>
            """);
        var list = Places.ReadXbel(xbel);
        var hit = Assert.Single(list);
        Assert.Equal(doc, hit.Path);
        Assert.Equal(2026, hit.When.Year);
    }

    [Fact]
    public void Network_names()
    {
        var (label, kind, uri) = RemoteMounts.ParseGvfsName("smb-share:server=nas,share=photos");
        Assert.Equal("photos on nas", label);
        Assert.Equal("smb", kind);
        Assert.Equal("smb://nas/photos", uri);

        (label, kind, _) = RemoteMounts.ParseGvfsName("sftp:host=example.org,user=kim");
        Assert.Equal("kim@example.org", label);
        Assert.Equal("sftp", kind);

        Assert.Equal(new[] { "gdrive", "box" }, RemoteMounts.ParseRemotes("gdrive:\nbox:\n\n"));
    }

    [Fact]
    public void Folders_have_the_directory_type()
    {
        Assert.Equal("inode/directory", DesktopEntries.MimeFor(_root));
        Assert.Null(FileOpener.RedStarAppFor("/x/unknown.qqq"));
        Assert.Equal("Image Viewer", FileOpener.RedStarAppFor("/x/a.png"));
    }

    [Fact]
    public void Dialog_filters_match_and_name_the_extension()
    {
        var docs = new RedStarOS.Views.FileChooserWindow.Filter("Documents", new[] { "*.docx", "*.txt" });
        Assert.True(docs.Matches("Report.DOCX"));
        Assert.False(docs.Matches("photo.png"));
        Assert.Equal(".docx", docs.Extension);
        var all = new RedStarOS.Views.FileChooserWindow.Filter("All files", new[] { "*" });
        Assert.True(all.All);
        Assert.True(all.Matches("anything"));
        Assert.Null(all.Extension);
    }

    [Fact]
    public void Dialogs_start_in_the_suggested_folder_or_the_one_last_open_in_Files()
    {
        Assert.Equal(_root, RedStarOS.Views.FileDialogs.StartFolder(_root));
        var file = Path.Combine(_root, "x.txt");
        File.WriteAllText(file, "x");
        Assert.Equal(_root, RedStarOS.Views.FileDialogs.StartFolder(file));
        var before = SettingsStore.Current.LastFolder;
        try
        {
            SettingsStore.Current.LastFolder = _root;
            Assert.Equal(_root, RedStarOS.Views.FileDialogs.StartFolder(null));
        }
        finally { SettingsStore.Current.LastFolder = before; }
    }
}
