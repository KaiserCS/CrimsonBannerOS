// SPDX-License-Identifier: GPL-3.0-or-later
using Crimson.Core;

private string logged;

private void check (DocumentAction action, Error e, string hint) {
    logged = "";
    var message = action.report (e);
    assert (message.contains (hint));
    assert (!message.contains ("PRIVATE") && !message.contains ("\n"));
    assert (logged == message + "\n");
}

int main () {
    set_printerr_handler ((line) => { logged += line; });
    const string detail = "/PRIVATE/record.json\nPRIVATE content";
    check (DocumentAction.SAVE, new DocumentError.CHANGED (detail), "Save a copy");
    check (DocumentAction.SAVE, new FileError.NOSPC (detail), "Free some space");
    check (DocumentAction.SAVE, new IOError.NO_SPACE (detail), "Free some space");
    check (DocumentAction.SAVE, new FileError.ROFS (detail), "read-only");
    check (DocumentAction.SAVE, new FileError.ACCES (detail), "write access");
    check (DocumentAction.OPEN, new IOError.PERMISSION_DENIED (detail), "read access");
    check (DocumentAction.OPEN, new FileError.NOENT (detail), "file location");
    check (DocumentAction.OPEN, new FileError.ISDIR (detail), "Choose a file");
    check (DocumentAction.SAVE, new FileError.NOTDIR (detail), "folder path");
    check (DocumentAction.OPEN, new IOError.INVALID_DATA (detail), "UTF-8");
    check (DocumentAction.OPEN, new DocumentError.NEWER_VERSION (detail), "Update");
    check (DocumentAction.SAVE, new IOError.FAILED (detail), "Changes not saved");
    return 0;
}
