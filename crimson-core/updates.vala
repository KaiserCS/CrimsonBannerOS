// SPDX-License-Identifier: GPL-3.0-or-later
namespace Crimson.Core {

public class PackageUpdate : Object {
    public string id = "";
    public string name = "";
    public string installed = "";
    public string version = "";
    public string summary = "";
    public bool security;
}

public enum UpdateState {
    FRESH,
    CACHED,
    FAILED,
    OFFLINE,
    UNAVAILABLE
}

/// Only an empty FRESH result establishes that there are no updates.
public class UpdateReport : Object {
    public UpdateState state { get; internal set; }
    public DateTime? last_verified { get; internal set; }
    public PackageUpdate[] packages = {};

    internal UpdateReport (UpdateState state) {
        this.state = state;
    }
}

/// Separate from the shell's LastSystemUpdateCheck scheduling preference.
/// Only store the time, never package names, repository addresses or diagnostics.
private class UpdateHistory : Preferences {
    private const string KEY = "updates-verified";

    public UpdateHistory () {
        base ("redstaros");
    }

    public DateTime? last () {
        var stamp = read (KEY);
        if (stamp == null) return null;
        var time = new DateTime.from_iso8601 (stamp, null);
        return time != null && time.compare (new DateTime.now_utc ()) <= 0 ? time : null;
    }

    public DateTime verified () {
        var lease = begin_update ();
        var now = new DateTime.now_utc ();
        if (lease != null) write (KEY, now.format_iso8601 ());
        return now;
    }
}

/// Settings and the session use the same provider selection and freshness rules.
public class UpdateDiscovery : Object {
    public ArchUpdates arch { get; private set; default = new ArchUpdates (); }
    private UpdateHistory history = new UpdateHistory ();

    public DateTime? last_verified () { return history.last (); }

    public async UpdateReport check (uint timeout_ms = 120000, Cancellable? cancellable = null) throws IOError {
        UpdateReport report;
        try {
            if (arch.available) report = yield arch.check (timeout_ms, cancellable);
            else report = yield PackageKitUpdates.check (timeout_ms, cancellable);
        } catch (DBusError.SERVICE_UNKNOWN e) {
            report = new UpdateReport (UpdateState.UNAVAILABLE);
        } catch (Error e) {
            // Never expose remote messages, command arguments or private paths.
            report = new UpdateReport (UpdateState.FAILED);
        }
        if (cancellable != null) cancellable.set_error_if_cancelled ();
        report.last_verified = report.state == UpdateState.FRESH ? history.verified () : history.last ();
        return report;
    }
}

/// Read-only Arch adapter. No installation, privilege prompt or system database refresh.
public class ArchUpdates : Object {
    private string? pacman = Environment.find_program_in_path ("pacman");
    private string? refresh = Environment.find_program_in_path ("checkupdates");

    public bool available { get { return pacman != null; } }
    public bool can_install {
        get { return available && Environment.find_program_in_path ("pkexec") != null; }
    }
    public bool can_refresh { get { return refresh != null; } }

    private UpdateReport parse (CommandResult result) throws Error {
        var report = new UpdateReport (can_refresh ? UpdateState.FRESH : UpdateState.CACHED);
        int code = result.exit_code;
        var diagnostic = result.diagnostics.strip ();
        // checkupdates exits 2 for no updates. pacman -Qu exits 1, also used for errors.
        if (code == (can_refresh ? 2 : 1) && result.output.strip () == "" && diagnostic == "")
            return report;
        // A partial list accompanied by an error is never a successful verification.
        if (code != 0 || diagnostic != "") {
            // A generic failure could also be a locked database or a broken mirror.
            if (can_refresh && (diagnostic.contains ("Network is unreachable") ||
                                diagnostic.contains ("Network is down") ||
                                (diagnostic.contains ("Cannot fetch updates") && !NetworkMonitor.get_default ().network_available)))
                return new UpdateReport (UpdateState.OFFLINE);
            return new UpdateReport (UpdateState.FAILED);
        }

        var list = new GenericArray<PackageUpdate> ();
        // Match one complete row without building an array for every whitespace token.
        var row = new Regex ("""^([a-zA-Z0-9@._+-]+)[ \t]+(\S+)[ \t]+->[ \t]+(\S+)(?:[ \t]+\[ignored\])?$""");
        foreach (var raw in result.output.split ("\n")) {
            var line = raw.strip ();
            if (line == "") continue;
            MatchInfo fields;
            if (!row.match (line, 0, out fields))
                throw new IOError.INVALID_DATA ("Unrecognised package update list.");
            var update = new PackageUpdate ();
            update.id = update.name = fields.fetch (1);
            update.installed = fields.fetch (2);
            update.version = fields.fetch (3);
            list.add (update);
        }
        if (list.length == 0) throw new IOError.INVALID_DATA ("Missing package update list.");
        list.sort ((a, b) => strcmp (a.name, b.name));
        report.packages = list.data;
        return report;
    }

    internal async UpdateReport check (uint timeout_ms, Cancellable? cancellable) throws Error {
        string[] argv = can_refresh ? new string[] { refresh } : new string[] { pacman, "-Qu" };
        var flags = CommandFlags.C_LOCALE;
        // checkupdates is a wrapper around several processes, including the sync.
        if (can_refresh) flags |= CommandFlags.NEW_PROCESS_GROUP;
        return parse (yield run_command (argv, timeout_ms, flags, cancellable));
    }
}

}
