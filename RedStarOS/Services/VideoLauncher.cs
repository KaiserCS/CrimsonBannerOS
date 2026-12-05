// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Linq;
using LibVLCSharp.Shared;

namespace RedStarOS.Services;

/// <summary>
/// Video is its own program now (crimson-video, utilities/: Vala, GTK 4 and GStreamer); a running one takes the files
/// over and plays them.
/// </summary>
public static class VideoLauncher
{
    public static void Launch(params string[] files) =>
        Utilities.Launch("video", files.Where(f => !string.IsNullOrEmpty(f)).ToArray());
}

/// <summary>Loads libvlc once, for Music (audio files and CDs); null when it is not installed.</summary>
public static class VideoEngine
{
    private static LibVLC? _lib;
    private static bool _tried;
    public static string? Error { get; private set; }

    public static LibVLC? Get()
    {
        if (_tried) return _lib;
        _tried = true;
        try { Core.Initialize(); _lib = new LibVLC(); }
        catch (Exception e) { Error = e.Message; _lib = null; }
        return _lib;
    }
}
