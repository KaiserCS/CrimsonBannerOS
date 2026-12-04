// SPDX-License-Identifier: GPL-3.0-or-later
namespace RedStarOS.Services;

/// <summary>
/// Files is a program of its own (utilities/, crimson-files, on GIO): one window with tabs. Starting it again opens
/// the folder in a new tab of the running window; given a file, it opens its folder with the file chosen.
/// </summary>
public static class FilesLauncher
{
    public static void Open(string? path = null) =>
        Utilities.Launch("files", path != null ? new[] { path } : System.Array.Empty<string>());
}
