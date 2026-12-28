// SPDX-License-Identifier: GPL-3.0-or-later
namespace Crimson.Core {

public errordomain DocumentError {
    CHANGED,
    INVALID_FORMAT,
    INVALID_VERSION,
    NEWER_VERSION
}

/// The same advice can appear in a window or on stderr. Never interpolate
/// the exception message, path, document contents or command line.
public enum DocumentAction {
    OPEN,
    SAVE;

    private string advice (Error e) {
        if (e is DocumentError.CHANGED)
            return "The file changed or disappeared. Save a copy to keep your edits.";
        if (e is IOError.BUSY)
            return "The folder is busy. Try again.";
        if (e is DocumentError.INVALID_VERSION)
            return "The document version is invalid. Check the original or try a backup copy.";
        if (e is DocumentError.NEWER_VERSION)
            return "A newer version wrote this file. Update the application to open it.";
        if (e is FileError.NOSPC || e is IOError.NO_SPACE)
            return "Free some space on the drive and try again.";
        if (e is FileError.ROFS || e is IOError.READ_ONLY)
            return "The drive is read-only. Make it writable and try again.";
        if (e is FileError.ACCES || e is FileError.PERM || e is IOError.PERMISSION_DENIED)
            return this == SAVE ? "Check write access to the file and folder." : "Check read access to the file.";
        if (e is FileError.NOENT || e is IOError.NOT_FOUND)
            return "Check the file location and reconnect the drive if needed.";
        if (e is FileError.ISDIR || e is IOError.IS_DIRECTORY)
            return "The file location points to a folder. Choose a file.";
        if (e is FileError.NOTDIR || e is IOError.NOT_DIRECTORY)
            return "Part of the folder path is a file. Check the location.";
        if (e is IOError.INVALID_DATA)
            return this == SAVE ? "Check the text encoding." : "Choose a UTF-8 file without embedded zero bytes.";
        if (this == OPEN && !(e is FileError) && !(e is IOError))
            return "Check the document format or try a backup copy.";
        return "Check the drive and try again.";
    }

    public string report (Error e) {
        var message = (this == SAVE ? "Changes not saved. " : "Couldn't open the document. ") + advice (e);
        printerr ("%s\n", message);
        return message;
    }
}

}
