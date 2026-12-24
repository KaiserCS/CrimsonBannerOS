// SPDX-License-Identifier: GPL-3.0-or-later
// Where the desktop keeps its files: ~/.config/redstaros (XDG_CONFIG_HOME), as the C# shell did, so nothing anyone
// has set up is lost when the desktop moves to Vala (DESKTOP-PLAN.md).
namespace Session.Paths {

public string config_dir () {
    var b = Environment.get_variable ("XDG_CONFIG_HOME");
    if (b == null || b == "") b = Path.build_filename (Environment.get_home_dir (), ".config");
    return Path.build_filename (b, "redstaros");
}

public string config_file (string name) {
    return Path.build_filename (config_dir (), name);
}

[CCode (cname = "CRIMSON_DATADIR")]
extern const string DATADIR;

/// Crimson Banner's own wallpapers (assets/wallpapers), installed with the desktop: Wallpapers' collection.
/// CRIMSON_WALLPAPERS points elsewhere (the tests, a build that isn't installed).
public string wallpapers_dir () {
    var d = Environment.get_variable ("CRIMSON_WALLPAPERS");
    return d != null && d != "" ? d : Path.build_filename (DATADIR, "backgrounds", "crimson-banner");
}

/// The account pictures to choose from (assets/avatars), installed with the desktop: Settings → Account.
/// CRIMSON_AVATARS points elsewhere (the tests, a build that isn't installed).
public string avatars_dir () {
    var d = Environment.get_variable ("CRIMSON_AVATARS");
    return d != null && d != "" ? d : Path.build_filename (DATADIR, "crimson-banner", "avatars");
}

/// The wallpaper until one is chosen: the Cone Nebula in crimson and graphite.
public string default_wallpaper () {
    return Path.build_filename (wallpapers_dir (), "cone-nebula-4k.jpg");
}

}
