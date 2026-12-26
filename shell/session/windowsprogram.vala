// SPDX-License-Identifier: GPL-3.0-or-later
// Windows programs (.exe) and installers (.msi): which program here opens them, if any does. Bottles and Wine say they
// do in their .desktop files, under whichever of the types' names they know.
namespace Session.WindowsProgram {

private const string[] PROGRAM_TYPES = { "application/vnd.microsoft.portable-executable", "application/x-msdownload",
                                         "application/x-ms-dos-executable", "application/x-msdos-program", "application/x-dosexec" };
private const string[] INSTALLER_TYPES = { "application/x-msi" };

public bool is_installer (string path) { return path.down ().has_suffix (".msi"); }

/// A Windows program or installer, by its extension.
public bool matches (string path) { return is_installer (path) || path.down ().has_suffix (".exe"); }

private unowned string[] types (string path) {
    if (is_installer (path)) return INSTALLER_TYPES;
    return PROGRAM_TYPES;
}

private bool claims (string[] supported, string path) {
    foreach (var t in types (path)) if (t in supported) return true;
    return false;
}

/// The program in Start's list that says it opens this file (null: none does).
public App? opener (Apps apps, string path) {
    foreach (var a in apps.all ()) if (claims (a.mime_types.split (";"), path)) return a;
    return null;
}

/// Opens it in the program chosen for its type, else in one that says it opens it. False when there is none.
/// GLib alone would hand it to a program for any executable or any data, and it misses the types' other names and
/// Flatpaks installed since signing in.
public bool open (Apps apps, string path) {
    AppInfo? app = null;
    foreach (var t in types (path)) if (app == null) app = AppInfo.get_recommended_for_type (t).nth_data (0);
    // Wine's own entry isn't in Start
    if (app == null) foreach (var a in AppInfo.get_all ()) if (app == null && claims (a.get_supported_types (), path)) app = a;
    if (app == null) {
        var ours = opener (apps, path);
        if (ours != null) app = new DesktopAppInfo.from_filename (ours.path);
    }
    if (app == null) return false;
    var files = new List<File> ();
    files.append (File.new_for_path (path));
    try { return app.launch (files, null); }
    catch (Error e) { warning ("could not start %s: %s", app.get_name (), e.message); return false; }
}

}
