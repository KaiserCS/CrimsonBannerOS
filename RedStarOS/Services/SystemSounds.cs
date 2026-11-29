using System;
using System.IO;

namespace RedStarOS.Services;

/// <summary>
/// Crimson Banner's system sounds: start-up, sign-in, notification, error and the camera. They're synthesised by
/// tools/make-sounds.py into Assets/Sounds (built in), copied once into the config folder and played with paplay /
/// pw-play / aplay. The Arch package also installs them as the "crimson-banner" sound theme. Off by default.
/// </summary>
public static class SystemSounds
{
    private static string Dir => Path.Combine(AppPaths.ConfigDir, "sounds");

    public static readonly string[] Names = { "startup", "login", "notify", "error", "camera" };

    public static bool Enabled
    {
        get => File.Exists(Path.Combine(AppPaths.ConfigDir, "sounds-on"));
        set
        {
            var f = Path.Combine(AppPaths.ConfigDir, "sounds-on");
            try { if (value) File.WriteAllText(f, "1"); else if (File.Exists(f)) File.Delete(f); } catch { }
        }
    }

    /// <summary>Plays a sound (when sounds are on, unless <paramref name="force"/>).</summary>
    public static void Play(string name, bool force = false)
    {
        if (!force && !Enabled) return;
        if (Array.IndexOf(Names, name) < 0) return;
        try
        {
            var file = Extract(name);
            if (file == null) return;
            foreach (var player in new[] { "paplay", "pw-play", "aplay" })
                if (ProcessUtil.Which(player) is { } p)
                {
                    ProcessUtil.StartDetached(p, player == "aplay" ? new[] { "-q", file } : new[] { file });
                    return;
                }
        }
        catch { }
    }

    /// <summary>The sound as a file a player can open: the built-in one, copied out when it's new or has changed.</summary>
    private static string? Extract(string name)
    {
        using var src = Avalonia.Platform.AssetLoader.Open(new Uri($"avares://RedStarOS/Assets/Sounds/{name}.wav"));
        using var ms = new MemoryStream();
        src.CopyTo(ms);
        var bytes = ms.ToArray();
        Directory.CreateDirectory(Dir);
        var file = Path.Combine(Dir, name + ".wav");
        if (!File.Exists(file) || new FileInfo(file).Length != bytes.Length || !File.ReadAllBytes(file).AsSpan().SequenceEqual(bytes))
            File.WriteAllBytes(file, bytes);
        return file;
    }
}
