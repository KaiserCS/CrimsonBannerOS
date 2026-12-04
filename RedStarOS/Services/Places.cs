using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Xml;

namespace RedStarOS.Services;

/// <summary>
/// The virtual places in the shell's file dialogs: <b>Recent</b> (files opened lately, from Crimson Banner and from
/// other Linux apps through ~/.local/share/recently-used.xbel) and <b>Starred</b> (what's starred in Files), and the
/// folders pinned in Files.
/// </summary>
public static class Places
{
    public const string Recent = "recent:";
    public const string Starred = "starred:";

    public static bool IsVirtual(string path) => path is Recent or Starred;

    public static string Title(string place) => place == Recent ? "Recent" : "Starred";

    // ─────────── Recent ───────────
    /// <summary>Recently used files (existing ones only), newest first.</summary>
    public static List<(string Path, DateTime When)> RecentFiles(int max = 100)
    {
        var found = new Dictionary<string, DateTime>(StringComparer.Ordinal);
        void Add(string p, DateTime when)
        {
            if (string.IsNullOrEmpty(p)) return;
            if (!found.TryGetValue(p, out var old) || when > old) found[p] = when;
        }
        // Red Star's own list is in order, newest first: give it descending times so it sorts naturally
        var own = SettingsStore.Current.RecentFiles;
        for (int i = 0; i < own.Count; i++)
        {
            DateTime t;
            try { t = File.Exists(own[i]) ? File.GetLastAccessTime(own[i]) : DateTime.MinValue; } catch { t = DateTime.MinValue; }
            // the access time can be stale (relatime); keep the list's order as a fallback
            Add(own[i], t > DateTime.MinValue ? Max(t, DateTime.Now.AddMinutes(-i)) : DateTime.Now.AddMinutes(-i));
        }
        foreach (var (p, when) in ReadXbel(XbelPath)) Add(p, when);
        return found.Where(kv => File.Exists(kv.Key)).OrderByDescending(kv => kv.Value).Take(max).Select(kv => (kv.Key, kv.Value)).ToList();
    }

    private static DateTime Max(DateTime a, DateTime b) => a > b ? a : b;

    public static string XbelPath => Path.Combine(AppPaths.DataHome, "recently-used.xbel");

    /// <summary>file:// bookmarks of a freedesktop recently-used.xbel file, with their "modified"/"visited" time.</summary>
    public static List<(string Path, DateTime When)> ReadXbel(string file)
    {
        var list = new List<(string, DateTime)>();
        if (!File.Exists(file)) return list;
        try
        {
            using var reader = XmlReader.Create(file, new XmlReaderSettings { DtdProcessing = DtdProcessing.Ignore, XmlResolver = null });
            while (reader.Read())
            {
                if (reader.NodeType != XmlNodeType.Element || reader.LocalName != "bookmark") continue;
                var href = reader.GetAttribute("href");
                if (href == null || !href.StartsWith("file://")) continue;
                string path;
                try { path = new Uri(href).LocalPath; } catch { continue; }
                var when = DateTime.MinValue;
                foreach (var attr in new[] { "visited", "modified", "added" })
                    if (DateTime.TryParse(reader.GetAttribute(attr), null, System.Globalization.DateTimeStyles.AdjustToUniversal | System.Globalization.DateTimeStyles.AssumeUniversal, out var d))
                    { when = d.ToLocalTime(); break; }
                list.Add((path, when));
            }
        }
        catch { /* a broken recent list is not worth an error */ }
        return list;
    }

    public static void ForgetRecent(string path)
    {
        SettingsStore.Current.RecentFiles.RemoveAll(p => p == path);
        SettingsStore.Save();
    }

    // ─────────── Starred and pinned: Files' own ───────────
    /// <summary>Files' stars (~/.config/redstaros/files.json, "Starred"), for the shell's file dialogs.</summary>
    public static List<string> StarredItems() =>
        StarredIn(AppPaths.ConfigFile("files.json")).Where(p => File.Exists(p) || Directory.Exists(p)).ToList();

    /// <summary>The stars in a files.json (public for the tests).</summary>
    public static List<string> StarredIn(string filesJson)
    {
        try
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(filesJson));
            if (doc.RootElement.TryGetProperty("Starred", out var s) && s.ValueKind == JsonValueKind.Array)
                return s.EnumerateArray().Where(e => e.ValueKind == JsonValueKind.String).Select(e => e.GetString()!).ToList();
        }
        catch { }
        return new();
    }

    /// <summary>The pinned folders: GTK's bookmarks, where Files pins them (so GTK's own file choosers show them too).</summary>
    public static List<string> PinnedFolders()
    {
        var config = Environment.GetEnvironmentVariable("XDG_CONFIG_HOME") is { Length: > 0 } x ? x : Path.Combine(AppPaths.Home, ".config");
        return PinnedIn(Path.Combine(config, "gtk-3.0", "bookmarks")).Where(Directory.Exists).ToList();
    }

    /// <summary>The local folders in a GTK bookmarks file ("URI [label]" a line; public for the tests).</summary>
    public static List<string> PinnedIn(string bookmarks)
    {
        var list = new List<string>();
        try
        {
            foreach (var line in File.ReadLines(bookmarks))
            {
                var uri = line.Trim().Split(' ', 2)[0];
                if (!uri.StartsWith("file://")) continue;
                try { list.Add(new Uri(uri).LocalPath); } catch { }
            }
        }
        catch { }
        return list;
    }
}
