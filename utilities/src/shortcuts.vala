// SPDX-License-Identifier: GPL-3.0-or-later
// Keyboard shortcuts shared by the Welcome tour and System Settings.
namespace Utility {
    public Gtk.Widget shortcut_grid () {
        var g = new Gtk.Grid ();
        g.column_spacing = 16;
        g.row_spacing = 8;
        g.margin_top = 6;
        string[,] rows = {
            { "Super", "Start menu and search everything" }, { "Alt + Tab", "Switch between windows" },
            { "Super + ← / →", "Snap a window to half the screen" }, { "Super + ↑ / ↓", "Maximise / minimise" },
            { "Super + V", "Clipboard history" }, { "Super + .", "Emoji" }, { "Super + E", "Files" }, { "Ctrl + Alt + T", "Terminal" },
            { "Super + Enter", "Terminal" }, { "Super + T", "Focus the taskbar" }, { "Super + B", "Focus the tray" },
            { "Shift + F10", "Actions for the focused app" }, { "Super + N", "Notifications and Quick Settings" },
            { "F6", "Switch between notifications and Quick Settings" }, { "Super + Alt + S", "Toggle the screen reader" },
            { "Super + D", "Show the desktop" }, { "Super + M", "Minimise every window" }, { "Super + L", "Lock the screen" },
            { "Super + I", "System Settings" }, { "Super + A", "Quick Settings" }, { "Super + P", "Display settings" },
            { "Super + X", "Start's menu: Settings, Task Manager, Disks, Terminal and power" },
            { "Super + R", "Start a program by its name" }, { "Super + Shift + S", "Screenshot of an area, copied and saved" },
            { "Print", "Screenshot of the whole screen" }, { "Ctrl + Shift + Esc", "Task Manager" },
            { "Ctrl + Alt + Delete", "Lock, log off, restart, shut down or the Task Manager" },
            { "F1 / Ctrl + ,", "Help and settings inside an app" }
        };
        for (int i = 0; i < rows.length[0]; i++) {
            var key = new Gtk.Label (rows[i, 0]);
            key.add_css_class ("key-cap");
            key.add_css_class ("monospace");
            key.halign = Gtk.Align.START;
            var what = new Gtk.Label (rows[i, 1]);
            what.xalign = 0;
            what.wrap = true;
            g.attach (key, 0, i);
            g.attach (what, 1, i);
        }
        return g;
    }
}
