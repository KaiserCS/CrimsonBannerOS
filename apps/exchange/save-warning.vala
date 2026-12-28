// SPDX-License-Identifier: GPL-3.0-or-later
// GTK controls for opening and protecting working records.
namespace Exchange {

internal delegate void OpenRecent (string path);

internal void append_recent (Gtk.Box parent, Crimson.Core.RecentDocuments history, string? current, owned OpenRecent open_file) {
    if (!history.has_history ()) return;
    var panel = Crimson.panel ();
    panel.append (Crimson.kicker ("Recent documents"));
    foreach (var path in history.available ()) {
        var name = Filename.display_name (path).replace ("\n", "⏎").replace ("\r", "⏎");
        var button = Crimson.nav (name);
        var label = (Gtk.Label) button.child;
        label.ellipsize = Pango.EllipsizeMode.MIDDLE;
        label.max_width_chars = 56;
        button.tooltip_text = name;
        button.sensitive = current == null || !File.new_for_path (current).equal (File.new_for_path (path));
        button.clicked.connect (() => open_file (path));
        panel.append (button);
    }
    var clear = Crimson.pill ("Clear history");
    clear.tooltip_text = "Forget recent paths without deleting any documents.";
    clear.clicked.connect (() => {
        if (history.clear_history ()) parent.remove (panel);
        else clear.label = "Could not clear history. Try again";
    });
    panel.append (clear);
    parent.append (panel);
}

internal delegate Crimson.Core.WorkingFile CurrentRecord (out string destination, out string edits);

internal class SaveWarning : Gtk.Box {
    private Gtk.Label reason = new Gtk.Label ("");
    private Gtk.Button compare;
    public signal void review_requested ();
    public signal void replaced (string backup);
    public signal void retry ();
    public signal void copy_requested ();

    public Crimson.Core.Recovery recovery;

    public SaveWarning (string application) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
        recovery = new Crimson.Core.Recovery (application);
        visible = false;
        reason.wrap = true;
        reason.wrap_mode = Pango.WrapMode.WORD_CHAR;
        reason.max_width_chars = 24;
        reason.xalign = 0;
        append (reason);
        var button = Crimson.pill ("Retry save");
        button.clicked.connect (() => retry ());
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        button.hexpand = true;
        actions.append (button);
        var copy = Crimson.pill ("Save a copy");
        copy.clicked.connect (() => copy_requested ());
        copy.hexpand = true;
        actions.append (copy);
        append (actions);
        compare = Crimson.pill ("Review changes…");
        compare.clicked.connect (() => review_requested ());
        append (compare);
    }

    private static string changed_sections (string disk, string local) throws Error {
        var names = Crimson.Core.changed_fields (disk, local);
        if (names.length == 0) return "The parsed fields match. The file layout may differ.";
        return "Changed sections\n• " + string.joinv ("\n• ", names);
    }

    public async void resolve (Gtk.Window parent, owned CurrentRecord current, owned DescribeCopy describe) {
        string path, local, details;
        Crimson.Core.Replacement change;
        try {
            var working = current (out path, out local);
            change = working.review (path, local);
            details = "On disk\n" + describe (change.disk) + "\n\nIn this window\n" + describe (local) +
                "\n\n" + changed_sections (change.disk, local);
        } catch (Error e) {
            yield review (parent, "Cannot replace this file", "The original is unchanged.",
                Crimson.Core.DocumentAction.OPEN.report (e) + "\nYou can still save a separate copy.");
            return;
        }
        if (!(yield review (parent, "Review changes", Path.get_basename (path) +
            " changed outside this window. Replacing it keeps only your edits in the working file. To keep both working files, cancel and choose Save a copy.",
            details, "Replace file…"))) return;
        var detail = "The previous version will be saved beside the file as " +
            Path.get_basename (change.backup) + ". The two versions will not be merged.";
        if ((yield Crimson.ask (parent, "Replace the file on disk?", detail,
                { "Cancel", "Replace file" }, 0, 1, true)) != 1) return;
        try {
            var working = current (out path, out local);
            change.confirm (working, path, local, recovery);
            visible = false;
            replaced (Path.get_basename (change.backup));
        } catch (Error e) {
            failed (e);
        }
    }

    public void failed (Error e) {
        compare.visible = e is Crimson.Core.DocumentError.CHANGED;
        reason.label = Crimson.Core.DocumentAction.SAVE.report (e);
        reason.label += recovery.protected_copy ? " Recovery copy kept." : " No current recovery copy. Keep this window open.";
        visible = true;
    }
}

internal delegate string DescribeCopy (string text) throws Error;
internal delegate void OpenCopy (string path) throws Error;

// Only an ordinary interactive launch asks about interruptions. The model
// validates the exact bytes before a new, independent working file is created.
internal async void offer_recovery (Gtk.Window parent, string application, string folder,
                                              string suffix, owned DescribeCopy describe, owned OpenCopy open_copy) {
    var recovery = new Crimson.Core.Recovery (application);
    foreach (var snapshot in recovery.pending ()) {
        string? text = null;
        string detail;
        try {
            var contents = snapshot.read ();
            var name = describe (contents);
            detail = "%s\n%s\n\nA save may have been interrupted. Open a separate copy in %s and compare it with the original.".printf (
                name, snapshot.saved_at (), folder);
            text = contents;
        } catch (Error e) {
            detail = Crimson.Core.DocumentAction.OPEN.report (e) + "\nThe recovery file is still available.";
        }
        var dialog = new Gtk.AlertDialog ("Recover an interrupted save?");
        dialog.detail = detail;
        if (text == null) dialog.buttons = { "Later", "Discard…" };
        else dialog.buttons = { "Later", "Discard…", "Recover a copy" };
        dialog.cancel_button = dialog.default_button = 0;
        try {
            int choice = yield dialog.choose (parent, null);
            if (choice == 1) {
                var confirm = new Gtk.AlertDialog ("Discard this recovery copy?");
                confirm.detail = "Unsaved changes in this copy will be lost. The original file will stay unchanged.";
                confirm.buttons = { "Keep", "Discard" };
                confirm.cancel_button = confirm.default_button = 0;
                if ((yield confirm.choose (parent, null)) != 1) continue;
            } else if (choice == 2 && text != null) {
                var path = snapshot.restore (folder, suffix, text);
                open_copy (path);
            } else continue;
            if (!snapshot.discard ()) {
                var warning = new Gtk.AlertDialog ("The recovery file could not be removed. It may appear again.");
                yield warning.choose (parent, null);
            }
        } catch (Error e) {
            if (e is Gtk.DialogError) return;
            var failure = new Gtk.AlertDialog ("The recovery copy was kept.");
            failure.detail = "Check the destination folder and free space, then reopen the application to try again.";
            failure.show (parent);
            return;
        }
    }
}

}
