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

}
