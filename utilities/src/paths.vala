// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

/// The folder the shell keeps its things in: ~/.config/redstaros (its internal name).
public string config_dir () {
    var d = Path.build_filename (Environment.get_user_config_dir (), "redstaros");
    DirUtils.create_with_parents (d, 0755);
    return d;
}

public string? on_path (string program) { return Environment.find_program_in_path (program); }

}
