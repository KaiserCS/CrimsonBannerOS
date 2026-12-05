// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Linq;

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
