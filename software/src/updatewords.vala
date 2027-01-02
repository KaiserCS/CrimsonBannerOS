// SPDX-License-Identifier: GPL-3.0-or-later
// What the Updates page says about the system's check (crimson-core's UpdateDiscovery). Only a fresh, empty list means
// the system is up to date: a failed check, no connection and an old list each say so.
namespace Software {

using Crimson.Core;

/// The system row's note. STATE is null until the first check ends; VERIFIED is the last successful check, here or in Settings.
public string system_note (bool arch, UpdateState? state, int waiting, DateTime? verified) {
    if (!arch) return "This system doesn't use pacman: its own update tool keeps it up to date.";
    if (state == null) return "Arch's packages, the kernel and Crimson Banner OS itself: not checked yet.";
    var last = verified == null ? "No successful check recorded." : "Last verified " + verified.to_local ().format ("%x %X") + ".";
    switch (state) {
    case UpdateState.FRESH:
        if (waiting == 0) return "Arch's packages, the kernel and Crimson Banner OS itself: up to date.";
        return "Arch updates everything together, so these %d packages are installed as one.".printf (waiting);
    case UpdateState.CACHED:
        return "Last sync: %d pending. Install pacman-contrib for a fresh check. ".printf (waiting) + last;
    case UpdateState.OFFLINE:
        return "You're offline. Check again when connected. " + last;
    default:
        return "Couldn't check for updates. Try again later. If this continues, ask the administrator to check the repository mirrors. " + last;
    }
}

/// The page's line under its title. WHEN is the time of the last look, null before the first one ends; WAITING counts every source.
public string updates_summary (string? when, bool checking, int waiting, bool arch, UpdateState? state) {
    if (when == null) return checking ? "Looking for updates…" : "Not looked yet.";
    string found;
    if (waiting > 0) found = "%d waiting".printf (waiting);
    else if (!arch || state == UpdateState.FRESH) found = "everything is up to date";
    else if (state == UpdateState.CACHED) found = "nothing was waiting at the last sync";
    else found = "the system couldn't be checked";
    return "Last looked at %s · %s.".printf (when, found);
}

}
