// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.IO;

namespace RedStarOS.Services;

/// <summary>
/// Writer is its own program now (crimson-writer, utilities/: Vala, GTK 4); a running one takes the files over, each
/// in a window of its own.
/// </summary>
public static class WriterLauncher
{
    public static void Launch(string? file = null) =>
        Utilities.Launch("writer", string.IsNullOrEmpty(file) ? Array.Empty<string>() : new[] { file });

    /// <summary>A page shared to Writer (from Crimson Online): kept as a web page in the cache, and opened.</summary>
    public static void OpenHtml(string title, string html)
    {
        try
        {
            var dir = Path.Combine(AppPaths.DataHome, "redstaros", "shared-to-writer");
            Directory.CreateDirectory(dir);
            var safe = string.Concat(title.Split(Path.GetInvalidFileNameChars())).Trim();
            if (safe.Length == 0) safe = "Shared page";
            if (safe.Length > 80) safe = safe[..80];
            var file = Path.Combine(dir, safe + ".html");
            File.WriteAllText(file, html);
            Launch(file);
        }
        catch (Exception) { Launch(); }
    }
}
