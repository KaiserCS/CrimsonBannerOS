// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/terminal", () => {
        try {
            var dir = DirUtils.make_tmp ("term-XXXXXX");
            var file = Path.build_filename (dir, "terminal.json");
            // the shell's own file: read as it wrote it
            FileUtils.set_contents (file, """{ "Profiles": [ { "Name": "Default", "FontFamily": "", "FontSize": 13, "Scheme": "Red Star Dark", "CursorShape": "Bar",
                "CursorBlink": false, "Command": "", "StartIn": "Home", "CustomDir": "", "Scrollback": 5000, "VisualBell": true, "BoldIsBright": false },
                { "Name": "Server", "Command": "ssh -p 2222 'my host'", "StartIn": "Custom", "CustomDir": "/" } ], "Default": "Server", "Zoom": 2 }""");
            var s = TermSettings.load (file);
            yes (s.profiles.length == 2 && s.default_profile.name == "Server" && s.zoom == 2, "profiles, the default, the zoom");
            var d = s.find ("Default");
            yes (d.font_size == 13 && d.cursor_shape == "Bar" && !d.cursor_blink && d.scrollback == 5000 && !d.bold_is_bright, "a profile's settings");
            eq (term_scheme (d.scheme).name, "Crimson Dark", "a scheme's name from before the rename");
            yes (term_scheme ("Crimson Banner").follows_theme && term_scheme ("nothing").follows_theme, "the theme's own, and unknown names");
            eq (string.joinv ("|", term_argv (s.find ("Server"), "/bin/bash")), "ssh|-p|2222|my host", "a profile's command, split as a shell would");
            eq (string.joinv ("|", term_argv (d, "/usr/bin/fish")), "/usr/bin/fish", "the person's shell");
            eq (string.joinv ("|", term_argv (d, null)), "/bin/sh", "no $SHELL");
            eq (s.unique_name ("Server"), "Server 2", "a new profile's name");
            // written back the same way, and read again
            s.profiles.add (d.copy_as ("Copy"));
            s.save (file);
            var again = TermSettings.load (file);
            yes (again.profiles.length == 3 && again.find ("Copy").cursor_shape == "Bar" && again.default_name == "Server", "saved and read back");
            string text;
            FileUtils.get_contents (file, out text);
            yes (text.contains ("\"BoldIsBright\"") && text.contains ("\"Default\" : \"Server\""), "in the shell's form: %s".printf (text.substring (0, 80)));
            // an older file with only its font size, and none at all
            FileUtils.set_contents (file, """{ "fontSize": 99 }""");
            yes (TermSettings.load (file).default_profile.font_size == 40, "an older file's size, kept in range");
            yes (TermSettings.load (Path.build_filename (dir, "none.json")).profiles.length == 1, "no file: one default profile");
            yes (term_scheme (new TermProfile ().scheme).phosphor && term_scheme ("Green Phosphor").phosphor
                 && !term_scheme ("Crimson Banner").phosphor && !term_scheme ("Green on Black").phosphor,
                 "a new profile on the amber phosphor; the other schemes plain screens");
            yes (s.find ("Server").scheme == "Crimson Banner", "a saved profile without a scheme keeps the theme's");
            // where it opens
            var p = new TermProfile ();
            eq (term_start_dir (p, "/tmp", "/", "/home/x"), "/tmp", "the folder asked for");
            eq (term_start_dir (p, null, "/", "/home/x"), "/", "Current: the tab it opened from");
            eq (term_start_dir (p, "/not/there", null, "/home/x"), "/home/x", "else home");
            p.start_in = "Custom"; p.custom_dir = dir;
            eq (term_start_dir (p, null, "/", "/home/x"), dir, "Custom: the profile's folder");
            // a program running in the shell
            yes (!term_busy ("4242 (bash) S 4000 4242 4242 34816 4242 4194304 0 0"), "the shell waiting");
            yes (term_busy ("4242 (my (odd) shell) S 4000 4242 4242 34816 4300 4194304 0 0"), "something running in it");
            // its command line
            var a = TermArgs.parse ({ "crimson-terminal", "--dir", "/srv", "--profile", "Server", "--", "htop", "-d", "5" });
            yes (a.dir == "/srv" && a.profile == "Server" && string.joinv (" ", a.command) == "htop -d 5", "dir, profile and a command");
            a = TermArgs.parse ({ "crimson-terminal", "--working-directory=/x", "-e", "vim", "notes.txt" });
            yes (a.dir == "/x" && string.joinv (" ", a.command) == "vim notes.txt", "as other terminals take them");
            a = TermArgs.parse ({ "crimson-terminal", "--sample", "--light" });
            yes (a.sample == "window" && a.light, "a sample");
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error (e.message); }
    });

    return Test.run ();
}
