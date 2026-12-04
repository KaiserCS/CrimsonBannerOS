// SPDX-License-Identifier: GPL-3.0-or-later
using System.Collections.Generic;
using System.Linq;

namespace RedStarOS.Services;

/// <summary>
/// Terminal is a program of its own (utilities/, crimson-terminal, on VTE): one window with tabs. Starting it again
/// opens a new tab in the running window: in a folder ("Open in Terminal"), or running a program (desktop entries
/// with Terminal=true).
/// </summary>
public static class TerminalLauncher
{
    public static void Launch(string? dir = null) =>
        Utilities.Launch("terminal", dir != null ? new[] { "--dir", dir } : System.Array.Empty<string>());

    /// <summary>Runs a program in a new tab.</summary>
    public static void Run(IList<string> command, string? dir = null) =>
        Utilities.Launch("terminal", Arguments(command, dir ?? AppPaths.Home));

    /// <summary>crimson-terminal's arguments for a program in a folder (public for the tests).</summary>
    public static string[] Arguments(IList<string> command, string dir) =>
        new[] { "--dir", dir, "--" }.Concat(command).ToArray();
}
