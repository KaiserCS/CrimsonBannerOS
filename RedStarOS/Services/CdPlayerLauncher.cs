// SPDX-License-Identifier: GPL-3.0-or-later
using System.Linq;

namespace RedStarOS.Services;

/// <summary>
/// Music (internally cdplayer) is its own program now (crimson-music, utilities/: Vala, GTK 4 and GStreamer); a running
/// one takes the files over and plays them.
/// </summary>
public static class CdPlayerLauncher
{
    public static void Launch(params string[] files) =>
        Utilities.Launch("cdplayer", files.Where(f => !string.IsNullOrEmpty(f)).ToArray());
}
