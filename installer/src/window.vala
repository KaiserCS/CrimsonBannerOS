// SPDX-License-Identifier: GPL-3.0-or-later
// The installer's window: the banner of steps on the left, a page on the right and the buttons at its foot.
// Language and region, Disk, Your account and Review only gather choices into a Plan; nothing is touched until
// Install, which hands the Plan to crimson-install-system (through sudo, on its standard input) and follows what it
// says on its standard output.
namespace Installer {

public enum Mode { NORMAL, SAMPLE, TEST }

delegate string? RoleProblem (out string role, out string mode);
delegate void RoleRefresh ();

public class InstallerWindow : Gtk.ApplicationWindow {
    public const string BACKEND = "/usr/lib/crimson-installer/crimson-install-system";
    public const string ADVANCED = "crimson-install-advanced";
    public const string LOG = "/var/log/crimson-install.log";

    public const string CSS = """
window.installer { background: linear-gradient(180deg, #1C1C1F 0%, #111113 100%); color: #FFFFFF; }
window.installer, window.installer label, window.installer entry, window.installer button { font-family: "Noto Sans", "DejaVu Sans", sans-serif; }
.rail-step { font-size: 14px; color: #A2A5AB; }
.rail-step.done { color: rgba(255, 255, 255, 0.82); }
.rail-step.current { color: #FFFFFF; font-weight: 700; }
.h1 { font-size: 26px; font-weight: 600; }
.h1.big { font-size: 30px; }
.h2 { font-size: 18px; font-weight: 600; }
.lead { font-size: 15px; color: #C9CBD0; }
.sub { font-size: 14px; color: #A2A5AB; }
.field-label { font-size: 13px; color: #B4B7BD; }
.note { font-size: 12px; color: #A2A5AB; }
.note.bad { color: #FF8A95; }
.note.good { color: #8FD3A9; }
.body { font-size: 14px; color: #C9CBD0; }
.foot { min-height: 40px; border-top: 1px solid rgba(255, 255, 255, 0.086); background: rgba(0, 0, 0, 0.18); padding: 16px 40px; }
.foot-note { font-size: 13px; color: #A2A5AB; }
button.primary, button.second { min-height: 40px; padding: 0 22px; border-radius: 8px; font-size: 14px; font-weight: 600; box-shadow: none; }
button.primary { background: #C8102E; color: #FFFFFF; border: none; min-width: 68px; }
button.primary:hover { background: #D42340; }
button.primary:disabled { background: rgba(200, 16, 46, 0.35); color: rgba(255, 255, 255, 0.5); }
button.second { background: rgba(255, 255, 255, 0.09); border: 1px solid rgba(255, 255, 255, 0.133); color: #FFFFFF; }
button.second:hover { background: rgba(255, 255, 255, 0.14); }
button.link-like { background: none; border: none; box-shadow: none; color: #F08A99; padding: 2px 4px; min-height: 0; font-size: 13px; }
button.link-like:hover { color: #FFFFFF; }
entry.field, dropdown.field > button, .field-box { min-height: 38px; border-radius: 8px; border: 1px solid rgba(255, 255, 255, 0.165); background: rgba(0, 0, 0, 0.25); color: #FFFFFF; font-size: 14px; box-shadow: none; }
entry.field { padding: 0 12px; }
dropdown.field > button { padding: 0 12px; }
entry.field:focus-within { border-color: #F08A99; }
checkbutton.choice { padding: 10px 14px; border-radius: 10px; border: 1px solid rgba(255, 255, 255, 0.12); background: rgba(255, 255, 255, 0.04); }
checkbutton.choice:checked { border-color: #C8102E; background: rgba(200, 16, 46, 0.12); }
checkbutton.choice:disabled { opacity: 0.55; }
.choice-title { font-size: 14px; font-weight: 600; }
.choice-text { font-size: 13px; color: #A2A5AB; }
.segments { padding: 3px; border-radius: 9px; background: rgba(0, 0, 0, 0.3); border: 1px solid rgba(255, 255, 255, 0.1); }
.segments button { min-height: 34px; padding: 0 14px; border-radius: 7px; background: none; border: none; box-shadow: none; color: #C9CBD0; font-size: 13px; }
.segments button:checked { background: #C8102E; color: #FFFFFF; font-weight: 600; }
.diskbar { border-radius: 6px; font-size: 11px; font-weight: 600; }
.diskbar .boot { background: #3A3B40; color: #E8E9EC; }
.diskbar .swap { background: #55565C; color: #E8E9EC; }
.diskbar .root { background: linear-gradient(90deg, #D42340, #C8102E); color: #FFFFFF; padding: 0 10px; }
.parts { border-top: 1px solid rgba(255, 255, 255, 0.086); }
.parts > label { padding: 8px 14px 8px 0; border-bottom: 1px solid rgba(255, 255, 255, 0.086); }
.parts > button { border-bottom: 1px solid rgba(255, 255, 255, 0.086); border-radius: 0; }
.table-head { font-size: 12px; color: #A2A5AB; }
.table-cell { font-size: 13px; color: #C9CBD0; }
.table-cell-on { font-size: 13px; color: #FFFFFF; font-weight: 600; }
.review-row { border-bottom: 1px solid rgba(255, 255, 255, 0.086); padding: 11px 0; }
.review-key { font-size: 13px; color: #A2A5AB; }
.review-value { font-size: 14px; }
.warning { padding: 12px 14px; border-radius: 10px; background: rgba(232, 17, 35, 0.12); border: 1px solid rgba(232, 17, 35, 0.45); }
.warning label { font-size: 13px; color: #FFD7DB; }
.warning image { color: #FF8A95; }
.tip { padding: 24px 26px; border-radius: 12px; background: rgba(255, 255, 255, 0.045); border: 1px solid rgba(255, 255, 255, 0.08); }
.tip-dot { min-width: 8px; min-height: 4px; border-radius: 2px; background: #4A4B50; }
.tip-dot.on { min-width: 18px; background: #C8102E; }
progressbar.install trough { min-height: 8px; border-radius: 4px; background: rgba(255, 255, 255, 0.1); border: none; }
progressbar.install progress { min-height: 8px; border-radius: 4px; background: #C8102E; border: none; }
levelbar.strength trough { min-height: 6px; border-radius: 3px; background: rgba(255, 255, 255, 0.1); border: none; }
levelbar.strength block.filled { background: #3FA66B; border-radius: 3px; }
levelbar.strength.weak block.filled { background: #E8A33D; }
levelbar.strength block.empty { background: none; }
.step-line { font-size: 13px; color: #A2A5AB; }
.step-line.done { color: rgba(255, 255, 255, 0.82); }
.step-line.now { color: #FFFFFF; font-weight: 600; }

/* On the deck, as the desktop and the login screen are (DESIGN.md, "Deck keys"): Next the glossy accent key, Back and
   the other buttons raised dark keys that press in, the fields sunk, the menus raised keys, the choices raised panels
   (the chosen one pressed in with an accent edge), the file systems keys in a sunk tray, the partition bar, the progress
   and the strength gauge glossy in sunk troughs, the tips a raised panel, and the foot a raised bar. */
button.primary { border-radius: 999px;
    background-image: radial-gradient(ellipse at 50% 0%, rgba(255, 255, 255, 0.45), rgba(255, 255, 255, 0.0) 60%), linear-gradient(to bottom, rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.22));
    box-shadow: inset 0 1px rgba(255, 255, 255, 0.35), inset 0 -1px 2px rgba(0, 0, 0, 0.30), 0 0 0 1px #6E0818, 0 2px 8px rgba(200, 16, 46, 0.45); }
button.primary:active { box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.45), 0 0 0 1px #6E0818; }
button.primary:disabled { background-image: none; box-shadow: 0 0 0 1px rgba(0, 0, 0, 0.40); }
button.second, dropdown.field > button { border: none; background-color: #2C2C31;
    background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.12), rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.12));
    box-shadow: inset 0 1px rgba(255, 255, 255, 0.16), 0 0 0 1px rgba(0, 0, 0, 0.55), 0 2px 2px rgba(0, 0, 0, 0.35); }
button.second { border-radius: 999px; }
button.second:hover, dropdown.field > button:hover { background-color: #36363C; }
button.second:active, dropdown.field > button:checked { background-color: #1E1E22;
    background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.30), rgba(255, 255, 255, 0.04));
    box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.55), inset 0 0 0 1px rgba(200, 16, 46, 0.60); }
entry.field { border: none; background-color: rgba(0, 0, 0, 0.35);
    background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.25), rgba(255, 255, 255, 0.02));
    box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.55), inset 0 0 0 1px rgba(0, 0, 0, 0.55), 0 1px rgba(255, 255, 255, 0.08); }
entry.field:focus-within { box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.55), inset 0 0 0 1px #F08A99, 0 1px rgba(255, 255, 255, 0.08); }
checkbutton.choice { border: none; background-color: rgba(255, 255, 255, 0.05);
    background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.06), rgba(255, 255, 255, 0.0) 40%, rgba(0, 0, 0, 0.06));
    box-shadow: inset 0 1px rgba(255, 255, 255, 0.10), 0 0 0 1px rgba(0, 0, 0, 0.50), 0 2px 3px rgba(0, 0, 0, 0.30); }
checkbutton.choice:checked { background-color: rgba(200, 16, 46, 0.10);
    background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.22), rgba(0, 0, 0, 0.04));
    box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.45), inset 0 0 0 1px rgba(200, 16, 46, 0.80), 0 1px rgba(255, 255, 255, 0.06); }
.segments { border: none; background-color: rgba(0, 0, 0, 0.35);
    box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.50), inset 0 0 0 1px rgba(0, 0, 0, 0.45), 0 1px rgba(255, 255, 255, 0.07); }
.segments button:checked {
    background-image: radial-gradient(ellipse at 50% 0%, rgba(255, 255, 255, 0.40), rgba(255, 255, 255, 0.0) 60%), linear-gradient(to bottom, rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.22));
    box-shadow: inset 0 1px rgba(255, 255, 255, 0.30), 0 0 0 1px #6E0818, 0 1px 3px rgba(0, 0, 0, 0.45); }
.diskbar { box-shadow: inset 0 0 0 1px rgba(0, 0, 0, 0.45), 0 1px rgba(255, 255, 255, 0.07); }
.diskbar .boot, .diskbar .swap, .diskbar .root { background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.18)); }
.diskbar .root { background-color: #C8102E; }
progressbar.install trough, levelbar.strength trough { background-color: rgba(0, 0, 0, 0.40);
    box-shadow: inset 0 1px 3px rgba(0, 0, 0, 0.70), 0 1px rgba(255, 255, 255, 0.08); }
progressbar.install progress, levelbar.strength block.filled {
    background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.40), rgba(255, 255, 255, 0.0) 55%, rgba(0, 0, 0, 0.15)); }
progressbar.install progress { box-shadow: 0 0 6px rgba(200, 16, 46, 0.60); }
.tip { border: none; background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.06), rgba(255, 255, 255, 0.0) 35%);
    box-shadow: inset 0 1px rgba(255, 255, 255, 0.12), 0 0 0 1px rgba(0, 0, 0, 0.50), 0 4px 12px rgba(0, 0, 0, 0.35); }
.tip-dot { min-height: 6px; min-width: 6px; border-radius: 999px; box-shadow: inset 0 1px 2px rgba(0, 0, 0, 0.60); }
.tip-dot.on { min-width: 18px; box-shadow: 0 0 5px 1px rgba(200, 16, 46, 0.60);
    background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.45), rgba(255, 255, 255, 0.0) 60%); }
.warning { box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.35); }
.foot { border-top: none; background-color: rgba(255, 255, 255, 0.03);
    background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.05), rgba(0, 0, 0, 0.0));
    box-shadow: inset 0 1px rgba(0, 0, 0, 0.60), inset 0 2px rgba(255, 255, 255, 0.07); }
.high-contrast button.primary, .high-contrast button.second, .high-contrast dropdown.field > button, .high-contrast entry.field,
.high-contrast checkbutton.choice, .high-contrast .segments, .high-contrast .segments button:checked, .high-contrast .diskbar,
.high-contrast .diskbar .boot, .high-contrast .diskbar .swap, .high-contrast .diskbar .root, .high-contrast progressbar.install trough,
.high-contrast progressbar.install progress, .high-contrast levelbar.strength trough, .high-contrast levelbar.strength block.filled,
.high-contrast .tip, .high-contrast .tip-dot, .high-contrast .warning, .high-contrast .foot { background-image: none; box-shadow: none; }
.high-contrast checkbutton.choice, .high-contrast entry.field, .high-contrast button.second { border: 1px solid #FFFFFF; }
.high-contrast checkbutton.choice:checked { border: 2px solid #FFD700; }
""";

    // what the tips say while it copies
    const string[,] TIPS = {
        { "Every update can be undone", "Before each update a snapshot of the system is taken. If something goes wrong, choose an earlier snapshot from the menu when the computer starts, and carry on from there." },
        { "Software, from people you can trust", "Software installs programs from Crimson Banner OS's own collection, signed so you know where they came from. Nothing in it asks you to make an account." },
        { "Nothing is sent home", "Crimson Banner OS has no telemetry and no analytics. What you do on this computer stays on it." },
        { "Free software, under the GPL", "You can read how every part of Crimson Banner OS works, change it, and share it, on the same terms it came to you." }
    };

    private Plan plan = new Plan ();
    private Mode mode;
    private Gtk.Stack pages;
    private Rail rail;
    private Gtk.Label foot_note;
    private Gtk.Button back;
    private Gtk.Button next;
    private Gtk.Button extra;

    // Language and region
    private GenericArray<Choice> keyboards;
    private GenericArray<Choice> zones;
    private Gtk.DropDown keyboard_drop;
    private Gtk.DropDown zone_drop;
    private Gtk.DropDown locale_drop;
    private GenericArray<Choice> locales;
    private Gtk.CheckButton separate;
    private Gtk.PasswordEntry root_password;
    private Gtk.PasswordEntry root_again;
    private Gtk.Box requirement_box;
    private Gtk.Label requirement_text;

    // Disk
    private GenericArray<Disk> disks = new GenericArray<Disk> ();
    private Gtk.DropDown disk_drop;
    private Gtk.Label disk_holds;
    private Gtk.CheckButton erase_choice;
    private Gtk.CheckButton beside_choice;
    private Gtk.CheckButton advanced_choice;
    private Gtk.CheckButton manual_choice;
    private Gtk.Grid part_table;
    private string[] roles = {};   // per chosen_disk ().parts: "", "/boot/efi", "/", "/home", "/srv", "/data" or "/mnt/name"
    private string[] modes = {};   // and for a data mount: "keep", "ext4", "btrfs" or "xfs"
    private string manual_review = "";
    public Gtk.Window? sample_dialog;   // the Change dialog a --sample page opened, drawn in place of the window
    private bool rebuilding;
    private Gtk.Label beside_title;
    private Gtk.Label beside_text;
    private Gtk.Label erase_text;
    private Gtk.ToggleButton[] fs_buttons = {};
    private Gtk.Label fs_note;
    private Gtk.DropDown swap_drop;
    private Gtk.CheckButton enc;
    private Gtk.PasswordEntry key_entry;
    private Gtk.PasswordEntry key_confirm;
    private Gtk.Box disk_bar;
    private Gtk.Label disk_bar_note;

    // Your account
    private Gtk.Entry name_entry;
    private Gtk.Entry user_entry;
    private Gtk.PasswordEntry password_entry;
    private Gtk.PasswordEntry again_entry;
    private Gtk.Entry host_entry;
    private Gtk.CheckButton autologin_check;
    private Gtk.LevelBar strength;
    private Gtk.Label account_note;
    private bool user_typed = false;
    private bool host_typed = false;
    private bool filling = false;
    private bool touched = false;
    private bool laptop;

    // Review
    private Gtk.Label[] review_values = {};
    private Gtk.Label review_warning;

    // Installing, done, failed
    private Gtk.ProgressBar bar;
    private Gtk.Label time_note;
    private Gtk.Label step_note;
    private Gtk.Stack wait_stack;
    private Gtk.Label tip_title;
    private Gtk.Label tip_text;
    private Gtk.Widget[] tip_dots = {};
    private int tip = 0;
    private Gtk.Label[] step_lines = {};
    private Gtk.Label done_text;
    private Gtk.Label failed_text;
    private bool installing = false;
    private int64 started = 0;
    private int percent = 0;
    private string last_error = "";
    private int64 finished_in = 0;

    /// Called once installing has ended: true when the system is in.
    public signal void finished (bool ok, string why);

    public InstallerWindow (Gtk.Application app, Mode mode) {
        Object (application: app, title: "Install Crimson Banner OS", default_width: 970, default_height: 650);
        this.mode = mode;
        add_css_class ("installer");
        laptop = is_laptop ();

        if (mode == Mode.SAMPLE) {
            keyboards = Regions.keyboards ("! layout\n  us  English (US)\n  gb  English (UK)\n  de  German\n");
            zones = Regions.timezones ("US\t+4151-08739\tAmerica/Chicago\nUS\t+4042-07400\tAmerica/New_York\n");
        } else {
            keyboards = Regions.read_keyboards ();
            zones = Regions.read_timezones ();
        }

        var whole = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        rail = new Rail ();
        whole.append (rail);
        var main = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        main.hexpand = true;
        pages = new Gtk.Stack ();
        pages.transition_type = Gtk.StackTransitionType.CROSSFADE;
        pages.transition_duration = 180;
        pages.vexpand = true;
        pages.add_named (region_page (), "region");
        pages.add_named (scroll_page (disk_page ()), "disk");
        pages.add_named (scroll_page (account_page ()), "account");
        pages.add_named (scroll_page (review_page ()), "review");
        pages.add_named (installing_page (), "installing");
        pages.add_named (done_page (), "done");
        pages.add_named (failed_page (), "failed");
        main.append (pages);

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        foot.add_css_class ("foot");
        foot_note = new Gtk.Label ("");
        foot_note.add_css_class ("foot-note");
        foot_note.xalign = 0;
        foot_note.hexpand = true;
        foot_note.wrap = true;
        extra = new Gtk.Button.with_label ("Show each step");
        extra.add_css_class ("second");
        extra.clicked.connect (on_extra);
        back = new Gtk.Button.with_label ("Back");
        back.add_css_class ("second");
        back.clicked.connect (go_back);
        next = new Gtk.Button.with_label ("Next");
        next.add_css_class ("primary");
        next.clicked.connect (go_next);
        foot.append (foot_note);
        foot.append (extra);
        foot.append (back);
        foot.append (next);
        main.append (foot);
        whole.append (main);
        child = whole;
        default_widget = next;

        if (mode == Mode.SAMPLE) {
            disks = Disks.parse (SAMPLE_DISKS, "/dev/sdb1");
        } else {
            var found = Disks.read ();
            if (found != null) disks = found;
        }
        fill_disks ();
        check_requirements ();

        close_request.connect (() => {
            if (!installing) return false;
            foot_note.label = "It can't be stopped safely now. Wait for it to finish.";
            return true;
        });
        show_page ("region");
    }

    const string SAMPLE_DISKS = """{"blockdevices": [
      {"name":"sda", "path":"/dev/sda", "size":500107862016, "model":"Samsung SSD 870", "type":"disk", "rm":false, "ro":false, "tran":"sata", "fstype":null, "label":null, "mountpoints":[null],
       "children": [ {"name":"sda1", "path":"/dev/sda1", "size":536870912, "parttype":"c12a7328-f81f-11d2-ba4b-00a0c93ec93b", "partuuid":"11111111-1234-1234-1234-123456789abc", "type":"part", "fstype":"vfat", "label":"SYSTEM", "mountpoints":[null]},
                     {"name":"sda2", "path":"/dev/sda2", "size":199000000000, "type":"part", "fstype":"ntfs", "label":"Windows", "mountpoints":[null]},
                     {"name":"sda3", "path":"/dev/sda3", "size":100000000000, "type":"part", "parttype":"4f68bce3-e8cd-4db1-96e7-fbcaf984b709", "partuuid":"33333333-1234-1234-1234-123456789abc", "fstype":"ext4"},
                     {"name":"sda4", "path":"/dev/sda4", "size":100000000000, "type":"part", "parttype":"933ac7e1-2eb4-4f13-b844-0e14e2aef915", "partuuid":"44444444-1234-1234-1234-123456789abc"},
                     {"name":"sda5", "path":"/dev/sda5", "size":100000000000, "type":"part", "parttype":"0fc63daf-8483-4772-8e79-3d69d8477de4", "partuuid":"55555555-1234-1234-1234-123456789abc", "fstype":"xfs"} ]},
      {"name":"sdb", "path":"/dev/sdb", "size":16008609792, "model":"USB stick", "type":"disk", "rm":true, "ro":false, "tran":"usb", "fstype":"iso9660", "label":"CRIMSON_202612", "mountpoints":[null],
       "children": [ {"name":"sdb1", "path":"/dev/sdb1", "size":1600000000, "type":"part", "fstype":"iso9660", "label":"CRIMSON_202612", "mountpoints":["/run/archiso/bootmnt"]} ]}
    ]}""";

    // ── the parts every page uses ──

    private Gtk.Box page_box () {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        b.margin_top = 36;
        b.margin_start = 40;
        b.margin_end = 40;
        b.margin_bottom = 16;
        return b;
    }

    private static Gtk.Label text (string s, string css, int max_chars = 70) {
        var l = new Gtk.Label (s);
        l.add_css_class (css);
        l.xalign = 0;
        l.wrap = true;
        l.max_width_chars = max_chars;
        return l;
    }

    private static Gtk.Box labelled (string label, Gtk.Widget field, Gtk.Label? note = null) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var l = text (label, "field-label");
        l.mnemonic_widget = field;
        field.update_relation (Gtk.AccessibleRelation.LABELLED_BY, l, null, -1);
        b.append (l);
        b.append (field);
        if (note != null) b.append (note);
        return b;
    }

    private static Gtk.Entry entry () {
        var e = new Gtk.Entry ();
        e.add_css_class ("field");
        e.hexpand = true;
        return e;
    }

    private static Gtk.PasswordEntry password () {
        var e = new Gtk.PasswordEntry ();
        e.add_css_class ("field");
        e.show_peek_icon = true;
        e.hexpand = true;
        return e;
    }

    private static Gtk.DropDown choice_drop (GenericArray<Choice> list) {
        var names = new Gtk.StringList (null);
        foreach (var c in list) names.append (c.label);
        var d = new Gtk.DropDown (names, new Gtk.PropertyExpression (typeof (Gtk.StringObject), null, "string"));
        d.enable_search = true;
        d.add_css_class ("field");
        d.hexpand = true;
        return d;
    }

    private Gtk.Widget scroll_page (Gtk.Widget content) {
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = content;
        return scroll;
    }

    private Gtk.Grid two_columns () {
        var g = new Gtk.Grid ();
        g.column_spacing = 20;
        g.row_spacing = 18;
        g.column_homogeneous = true;
        g.width_request = 600;
        g.halign = Gtk.Align.START;
        return g;
    }

    // ── 1. Language and region ──

    private Gtk.Widget region_page () {
        var p = page_box ();
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
        head.margin_bottom = 22;
        var logo = new Gtk.Image.from_resource ("/org/redstaros/installer/logo.png");
        logo.pixel_size = 64;
        logo.update_property (Gtk.AccessibleProperty.LABEL, "", -1);
        head.append (logo);
        var titles = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        titles.valign = Gtk.Align.CENTER;
        titles.append (text ("Install Crimson Banner OS", "h1"));
        var version = Environment.get_os_info ("VERSION");
        if (mode == Mode.SAMPLE) version = "26.12.5";
        titles.append (text (version != null && version != "" ? "Version %s, free software under the GPL".printf (version)
                                                                : "Free software under the GPL", "sub"));
        head.append (titles);
        p.append (head);
        var lead = text ("This puts Crimson Banner OS on this computer's disk. Nothing changes until you press Install on the last step, and the system you're trying now stays as it is until you restart.", "lead", 72);
        lead.margin_bottom = 26;
        p.append (lead);

        var g = two_columns ();
        string definitions;
        try { FileUtils.get_contents ("/etc/locale.gen", out definitions); }
        catch (FileError e) { definitions = ""; }
        locales = Regions.locales (definitions);
        locale_drop = choice_drop (locales);
        locale_drop.notify["selected"].connect (() => plan.locale = locales[(int) locale_drop.selected].id);
        g.attach (labelled ("System locale", locale_drop, text ("This installer stays in English.", "note")), 0, 0);

        keyboard_drop = choice_drop (keyboards);
        int k = Regions.find (keyboards, plan.keyboard);
        if (k >= 0) keyboard_drop.selected = k;
        keyboard_drop.notify["selected"].connect (() => {
            var c = keyboards[(int) keyboard_drop.selected];
            plan.keyboard = c.id;
            plan.keyboard_label = c.label;
            if (mode == Mode.NORMAL) try_keyboard (c.id);
        });
        g.attach (labelled ("Keyboard", keyboard_drop), 1, 0);

        var trial = entry ();
        trial.placeholder_text = "Type here to check the layout";
        g.attach (labelled ("Try your keyboard", trial), 0, 1);

        zone_drop = choice_drop (zones);
        plan.timezone = mode == Mode.SAMPLE ? "America/Chicago" : Regions.current_timezone ();
        int z = Regions.find (zones, plan.timezone);
        if (z < 0) { z = 0; plan.timezone = zones[0].id; }
        zone_drop.selected = z;
        zone_drop.notify["selected"].connect (() => plan.timezone = zones[(int) zone_drop.selected].id);
        g.attach (labelled ("Time zone", zone_drop, text ("Chosen here, never looked up online.", "note")), 1, 1);
        p.append (g);

        requirement_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        requirement_box.add_css_class ("warning");
        requirement_box.margin_top = 22;
        requirement_box.width_request = 600;
        requirement_box.halign = Gtk.Align.START;
        requirement_box.append (new Gtk.Image.from_icon_name ("dialog-warning-symbolic"));
        requirement_text = text ("", "body", 70);
        requirement_box.append (requirement_text);
        requirement_box.visible = false;
        p.append (requirement_box);
        return p;
    }

    // the live desktop's keyboard follows the choice, so the trial field shows it (the shell's own setting)
    private void try_keyboard (string id) {
        try {
            var bus = Bus.get_sync (BusType.SESSION);
            bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "SetKeyboardLayouts",
                           new Variant ("(as)", new string[] { id }), null, DBusCallFlags.NO_AUTO_START, 3000);
        } catch (Error e) { }
    }

    private void check_requirements () {
        string[] said = {};
        uint64 ram = memory_bytes ();
        if (ram > 0 && ram < 1900ULL * 1024 * 1024) said += "This computer has %s of memory: Crimson Banner OS wants at least 2 GB, and will be slow with less.".printf (Disk.human_size (ram));
        bool any = false;
        foreach (var d in disks) if (Disks.problem (d) == null) any = true;
        if (!any) said += "There's no disk here it can go on: it needs one of at least 20 GiB that isn't the installer's own.";
        requirement_text.label = string.joinv ("\n", said);
        requirement_box.visible = said.length > 0;
    }

    private static uint64 memory_bytes () {
        string info;
        try { FileUtils.get_contents ("/proc/meminfo", out info); } catch (FileError e) { return 0; }
        foreach (var line in info.split ("\n")) {
            if (line.has_prefix ("MemTotal:")) return uint64.parse (line.substring (9).strip ().split (" ")[0]) * 1024;
        }
        return 0;
    }

    private static bool is_laptop () {
        string chassis;
        try {
            FileUtils.get_contents ("/sys/class/dmi/id/chassis_type", out chassis);
            int t = int.parse (chassis.strip ());
            if (t == 8 || t == 9 || t == 10 || t == 14 || t == 30 || t == 31 || t == 32) return true;
        } catch (FileError e) { }
        return FileUtils.test ("/sys/class/power_supply/BAT0", FileTest.EXISTS)
            || FileUtils.test ("/sys/class/power_supply/BAT1", FileTest.EXISTS);
    }

    // ── 2. Disk ──

    private Gtk.Widget disk_page () {
        var p = page_box ();
        var h = text ("Where should it go?", "h1");
        h.margin_bottom = 8;
        p.append (h);

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.margin_bottom = 4;
        var dl = text ("Disk", "field-label");
        dl.valign = Gtk.Align.CENTER;
        disk_drop = new Gtk.DropDown (new Gtk.StringList (null), null);
        disk_drop.add_css_class ("field");
        disk_drop.width_request = 380;
        dl.mnemonic_widget = disk_drop;
        disk_drop.update_relation (Gtk.AccessibleRelation.LABELLED_BY, dl, null, -1);
        disk_drop.notify["selected"].connect (on_disk);
        row.append (dl);
        row.append (disk_drop);
        p.append (row);
        disk_holds = text ("", "note");
        disk_holds.margin_bottom = 12;
        disk_holds.margin_start = 40;
        p.append (disk_holds);

        var how = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        how.width_request = 640;
        how.halign = Gtk.Align.START;
        Gtk.Label t;
        erase_choice = choice ("Erase the disk and use all of it", "", null, out t, out erase_text);
        beside_choice = choice ("Next to the system already there", "", erase_choice, out beside_title, out beside_text);
        manual_choice = choice ("Manual partitioning", "Choose existing partitions. The system partition will be erased. The EFI partition is reused.", erase_choice, out t, out t);
        advanced_choice = choice ("Advanced partitioning", "Open Calamares to create, resize or delete partitions, or encrypt a shared disk.", erase_choice, out t, out t);
        erase_choice.active = true;
        var editor = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        editor.margin_start = 32;
        editor.margin_top = 4;
        part_table = new Gtk.Grid ();
        part_table.add_css_class ("parts");
        part_table.update_property (Gtk.AccessibleProperty.LABEL, "Partitions", -1);
        editor.append (part_table);
        var tools = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var start_over = new Gtk.Button.with_label ("Start over");
        start_over.add_css_class ("link-like");
        start_over.clicked.connect (() => { var d = chosen_disk (); if (d != null) reset_roles (d); });
        tools.append (start_over);
        tools.append (text ("Other partitions are left as they are. To create, delete or resize partitions, use Advanced partitioning.", "note", 70));
        editor.append (tools);
        manual_choice.bind_property ("active", editor, "visible", BindingFlags.SYNC_CREATE);
        foreach (var c in new Gtk.CheckButton[] { erase_choice, beside_choice, manual_choice, advanced_choice }) {
            c.notify["active"].connect (update_disk_foot);
            how.append (c);
            if (c == manual_choice) how.append (editor);
        }
        p.append (how);

        var fsrow = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        fsrow.margin_top = 18;
        var fl = text ("File system", "field-label");
        fl.width_request = 86;
        fl.valign = Gtk.Align.CENTER;
        fsrow.append (fl);
        var seg = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        seg.add_css_class ("segments");
        seg.update_relation (Gtk.AccessibleRelation.LABELLED_BY, fl, null, -1);
        Gtk.ToggleButton? first = null;
        foreach (var f in new FileSystem[] { FileSystem.BTRFS, FileSystem.EXT4, FileSystem.XFS }) {
            var b = new Gtk.ToggleButton.with_label (f.label ());
            if (first == null) first = b; else b.group = first;
            var fs = f;
            b.toggled.connect (() => {
                if (!b.active) return;
                plan.fs = fs;
                update_fs ();
                var d = chosen_disk ();     // the table says what / is formatted as
                if (d != null && part_table != null && roles.length == d.parts.length) fill_part_table (d);
            });
            seg.append (b);
            fs_buttons += b;
        }
        fs_buttons[0].active = true;
        seg.valign = Gtk.Align.CENTER;
        fsrow.append (seg);
        fs_note = text ("", "note");
        fs_note.valign = Gtk.Align.CENTER;
        fs_note.hexpand = true;
        fsrow.append (fs_note);
        p.append (fsrow);

        var swap_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        swap_row.margin_top = 12;
        var swap_label = text ("Swap", "field-label");
        swap_label.width_request = 86;
        swap_row.append (swap_label);
        swap_drop = new Gtk.DropDown.from_strings ({"Automatic", "No swap", "Swap partition", "Swap file"});
        swap_drop.update_property (Gtk.AccessibleProperty.LABEL, "Swap", -1);
        swap_drop.notify["selected"].connect (() => {
            plan.swap = Plan.SWAP[swap_drop.selected];
            update_disk_foot ();
            update_fs ();
        });
        swap_row.append (swap_drop);
        swap_row.append (text ("Automatic adds a partition on disks of 32 GiB or more.", "note", 52));
        p.append (swap_row);
        foreach (var option_row in new Gtk.Widget[] {fsrow, swap_row})
            advanced_choice.bind_property ("active", option_row, "sensitive", BindingFlags.SYNC_CREATE | BindingFlags.INVERT_BOOLEAN);

        var encrow = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        encrow.margin_top = 12;
        var el = text ("Encryption", "field-label");
        el.width_request = 86;
        el.valign = Gtk.Align.CENTER;
        encrow.append (el);
        enc = new Gtk.CheckButton.with_label ("Encrypt the system and home with LUKS2");
        encrow.append (enc);
        p.append (encrow);
        var keys = two_columns ();
        key_entry = new Gtk.PasswordEntry ();
        key_confirm = new Gtk.PasswordEntry ();
        keys.attach (labelled ("Disk passphrase", key_entry), 0, 0);
        keys.attach (labelled ("Confirm passphrase", key_confirm), 1, 0);
        keys.attach (text ("Required at startup. Lost passphrases cannot be recovered. Boot files stay unencrypted. Swap stays inside the encrypted system. Separate /boot disables GRUB snapshot boots.", "note", 80), 0, 1, 2, 1);
        keys.visible = false;
        p.append (keys);
        erase_choice.bind_property ("active", encrow, "sensitive", BindingFlags.SYNC_CREATE);
        erase_choice.bind_property ("active", keys, "sensitive", BindingFlags.SYNC_CREATE);
        enc.toggled.connect (() => {
            keys.visible = plan.encrypt = enc.active;
            if (!enc.active) { key_entry.text = ""; key_confirm.text = ""; }
            update_disk_foot ();
            update_fs ();
        });
        key_entry.changed.connect (() => { plan.passphrase = key_entry.text; update_disk_foot (); });
        key_confirm.changed.connect (() => { plan.confirm = key_confirm.text; update_disk_foot (); });

        disk_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        disk_bar.add_css_class ("diskbar");
        disk_bar.overflow = Gtk.Overflow.HIDDEN;
        disk_bar.height_request = 26;
        disk_bar.width_request = 640;
        disk_bar.halign = Gtk.Align.START;
        disk_bar.margin_top = 18;
        disk_bar.update_property (Gtk.AccessibleProperty.LABEL, "How the disk will be divided", -1);
        p.append (disk_bar);
        disk_bar_note = text ("", "note", 100);
        disk_bar_note.margin_top = 6;
        p.append (disk_bar_note);
        update_fs ();
        return p;
    }

    private Gtk.CheckButton choice (string title, string body, Gtk.CheckButton? group, out Gtk.Label title_label, out Gtk.Label body_label) {
        var c = new Gtk.CheckButton ();
        c.add_css_class ("choice");
        if (group != null) c.group = group;
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        b.margin_start = 6;
        title_label = text (title, "choice-title");
        body_label = text (body, "choice-text", 76);
        b.append (title_label);
        b.append (body_label);
        c.child = b;
        return c;
    }

    private void fill_disks () {
        var names = new Gtk.StringList (null);
        int pick = -1;
        for (int i = 0; i < disks.length; i++) {
            var d = disks[i];
            var problem = Disks.problem (d);
            names.append (problem == null ? d.label () : d.live ? d.label () + ": this installer" : d.label () + ": can't be used");
            if (pick < 0 && problem == null) pick = i;
        }
        if (disks.length == 0) names.append ("No disks found");
        disk_drop.model = names;
        disk_drop.selected = pick >= 0 ? pick : 0;
        on_disk ();
    }

    private Disk? chosen_disk () {
        var i = (int) disk_drop.selected;
        return i >= 0 && i < disks.length ? disks[i] : null;
    }

    // what a role does, as the table and the review say it
    private string role_text (int i) {
        if (roles[i] == "") return "Not used";
        if (roles[i] == "/boot/efi") return "/boot/efi, keep files";
        if (roles[i] == "/") return "/, format as " + plan.fs.label ();
        return roles[i] + (modes[i] == "keep" ? ", keep files" : ", format as " + FileSystem.label_of (modes[i]));
    }

    private void reset_roles (Disk d) {
        roles = new string[d.parts.length];
        modes = new string[d.parts.length];
        int esps = 0;
        foreach (var part in d.parts) if (part.esp) esps++;
        for (int i = 0; i < d.parts.length; i++) {
            roles[i] = esps == 1 && d.parts[i].esp ? "/boot/efi" : "";
            modes[i] = "keep";
        }
        fill_part_table (d);
    }

    // Partition, Size, Now, Use as, and a Change… button: the plain table of the 15 Dec design
    private void fill_part_table (Disk d) {
        Gtk.Widget? w;
        while ((w = part_table.get_first_child ()) != null) part_table.remove (w);
        string[] heads = { "Partition", "Size", "Now", "Use as" };
        for (int c = 0; c < heads.length; c++) {
            var h = text (heads[c], "table-head");
            part_table.attach (h, c, 0);
        }
        for (int i = 0; i < d.parts.length; i++) {
            var part = d.parts[i];
            string[] cells = { part.path, Disk.human_size (part.size), part.fstype == "" ? "unformatted" : part.fstype, role_text (i) };
            for (int c = 0; c < cells.length; c++) {
                var l = text (cells[c], c == 3 && roles[i] != "" ? "table-cell-on" : "table-cell");
                if (c == 3) l.hexpand = true;
                part_table.attach (l, c, i + 1);
            }
            var change = new Gtk.Button.with_label ("Change…");
            change.add_css_class ("link-like");
            change.update_property (Gtk.AccessibleProperty.LABEL, "Change " + part.path, -1);
            int row = i;
            change.clicked.connect (() => change_part (d, row));
            part_table.attach (change, 4, i + 1);
        }
        update_disk_foot ();
    }

    // The Change dialog: what one partition is used as, and whether it is formatted.
    private void change_part (Disk d, int i) {
        var part = d.parts[i];
        var dialog = new Gtk.Window ();
        dialog.title = "Change " + part.path;
        dialog.modal = true;
        dialog.transient_for = this;
        dialog.resizable = false;
        dialog.add_css_class ("installer");
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        box.margin_top = box.margin_bottom = 24;
        box.margin_start = box.margin_end = 28;
        box.width_request = 420;
        box.append (text ("Change " + part.path, "h2"));
        box.append (text (part.label, "note"));

        string[] uses = { "" };
        string[] names = { "Not used" };
        if (part.esp) { uses += "/boot/efi"; names += "/boot/efi: keep its files and add the boot entry"; }
        if (part.system) { uses += "/"; names += "/: the system, formatted as " + plan.fs.label (); }
        if (part.data) {
            foreach (var u in new string[] { "/home", "/srv", "/data" }) { uses += u; names += u; }
            uses += "/mnt/"; names += "A folder under /mnt";
        }
        var use = new Gtk.DropDown.from_strings (names);
        use.add_css_class ("field");
        box.append (labelled ("Use as", use));
        var folder = entry ();
        folder.placeholder_text = "projects";
        var folder_box = labelled ("Folder name under /mnt", folder);
        box.append (folder_box);
        var format = new Gtk.DropDown.from_strings ({ "Keep its files", "Format as ext4", "Format as Btrfs", "Format as XFS" });
        format.add_css_class ("field");
        var format_box = labelled ("Format", format);
        box.append (format_box);
        var note = text ("", "note", 56);
        box.append (note);
        string[] mode_ids = { "keep", "ext4", "btrfs", "xfs" };

        uint pick = 0;
        for (int u = 0; u < uses.length; u++) if (roles[i] == uses[u]) pick = u;
        if (roles[i].has_prefix ("/mnt/") && part.data) { pick = uses.length - 1; folder.text = roles[i].substring (5); }
        use.selected = pick;
        for (int m = 0; m < mode_ids.length; m++) if (modes[i] == mode_ids[m]) format.selected = m;

        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        buttons.halign = Gtk.Align.END;
        buttons.margin_top = 6;
        var cancel = new Gtk.Button.with_label ("Cancel");
        cancel.add_css_class ("second");
        var apply = new Gtk.Button.with_label ("Apply");
        apply.add_css_class ("primary");
        buttons.append (cancel);
        buttons.append (apply);
        box.append (buttons);
        dialog.child = box;
        dialog.default_widget = apply;

        // the role chosen, or why it can't be
        RoleProblem problem = (out role, out mode) => {
            role = uses[use.selected];
            mode = role == "/" ? plan.fs.id () : role == "/boot/efi" || role == "" ? "keep" : mode_ids[format.selected];
            if (role == "/mnt/") {
                role += folder.text.strip ();
                if (!Regex.match_simple ("^/mnt/[A-Za-z0-9_-][A-Za-z0-9_.-]{0,62}\\z", role))
                    return "Name the folder with letters, digits, -, _ and dots, such as projects.";
            }
            if (role == "/home" && mode == "keep") return "A new /home must be formatted, so it holds only the new account.";
            if (mode == "keep" && role != "" && role != "/boot/efi" && !part.reusable ())
                return "This partition has no ext4, Btrfs or XFS files to keep: choose a format.";
            for (int j = 0; j < roles.length; j++)
                if (j != i && role != "" && roles[j] == role) return "%s is already used as %s. Change that one first.".printf (d.parts[j].path, role);
            return null;
        };
        RoleRefresh refresh = () => {
            string role, mode;
            var why = problem (out role, out mode);
            var u = uses[use.selected];
            folder_box.visible = u == "/mnt/";
            format_box.visible = u != "" && u != "/" && u != "/boot/efi";
            note.label = why ?? (mode == "keep" || u == "" ? "Nothing on it is erased." : "Everything on it is erased when you press Install.");
            note.remove_css_class ("bad");
            if (why != null) note.add_css_class ("bad");
            apply.sensitive = why == null;
        };
        use.notify["selected"].connect (() => refresh ());
        format.notify["selected"].connect (() => refresh ());
        folder.changed.connect (() => refresh ());
        cancel.clicked.connect (() => dialog.close ());
        apply.clicked.connect (() => {
            string role, mode;
            if (problem (out role, out mode) != null) return;
            roles[i] = role;
            modes[i] = mode;
            dialog.close ();
            fill_part_table (d);
        });
        refresh ();
        if (mode == Mode.SAMPLE) sample_dialog = dialog;
        dialog.present ();
    }

    private void on_disk () {
        var d = chosen_disk ();
        if (d == null) {
            plan.disk = ""; plan.disk_label = "";
            disk_holds.label = "Connect a disk, then start the installer again.";
            update_disk_foot ();
            return;
        }
        plan.disk = d.path;
        plan.sequence = d.sequence;
        plan.disk_label = d.label ();
        var problem = Disks.problem (d);
        disk_holds.label = problem ?? d.holds_text ();
        disk_holds.remove_css_class ("bad");
        if (problem != null) disk_holds.add_css_class ("bad");
        erase_text.label = "Everything on this disk is deleted. Crimson Banner OS gets all %s.".printf (Disk.human_size (d.size));
        bool uefi = mode == Mode.SAMPLE || FileUtils.test ("/sys/firmware/efi", FileTest.IS_DIR);
        bool shared = d.esp.length == 1 && uefi;
        beside_title.label = "Install alongside in unallocated space";
        beside_text.label = shared ? "Use the largest free area (at least 20 GiB). Existing partitions keep their sizes." :
            "Requires UEFI and one FAT EFI partition. Use Advanced partitioning for other layouts.";
        beside_choice.sensitive = shared;
        manual_choice.sensitive = d.esp.length > 0 && d.roots.length > 0 && uefi;
        rebuilding = true;
        reset_roles (d);
        rebuilding = false;
        if ((!shared && beside_choice.active) || (!manual_choice.sensitive && manual_choice.active))
            advanced_choice.active = true;
        update_fs ();
        update_disk_foot ();
    }

    private void update_fs () {
        fs_note.label = plan.fs == FileSystem.BTRFS ? "Btrfs takes a system snapshot before updates."
                      : plan.fs == FileSystem.EXT4 ? "The long-standing choice, without snapshots."
                      : "Fast with large files, without snapshots.";
        if (disk_bar == null) return;
        Gtk.Widget? w;
        while ((w = disk_bar.get_first_child ()) != null) disk_bar.remove (w);
        var d = chosen_disk ();
        uint64 size = d != null ? d.size : 0;
        uint64 swap = swap_bytes (size);
        var boot = new Gtk.Label ("Boot");
        boot.add_css_class ("boot");
        boot.width_request = 46;
        disk_bar.append (boot);
        if (swap > 0 && plan.swap != "file" && !plan.encrypt) {
            var s = new Gtk.Label ("Swap");
            s.add_css_class ("swap");
            s.width_request = 52;
            disk_bar.append (s);
        }
        uint64 reserved = (plan.swap == "file" || plan.encrypt ? 0ULL : swap) + (plan.encrypt ? 2561ULL : 513ULL) * 1024 * 1024;
        uint64 root = size > reserved ? size - reserved : 0;
        var r = new Gtk.Label ("Crimson Banner OS, %s, %s".printf (Disk.human_size (root), plan.fs.label ()));
        r.add_css_class ("root");
        r.xalign = 0;
        r.hexpand = true;
        r.ellipsize = Pango.EllipsizeMode.END;
        disk_bar.append (r);
        disk_bar_note.label = (plan.swap == "file" || (plan.encrypt && swap > 0)) ? "Swap file inside the system: " + Disk.human_size (swap) : swap > 0
            ? "After installing: a small boot partition, %s of swap for when memory runs short, and the rest for the system and your files.".printf (Disk.human_size (swap))
            : "After installing: a small boot partition, and the rest for the system and your files.";
    }

    // as crimson-install-system does: as large as the memory, 1 to 8 GiB, on disks of 32 GiB or more
    private uint64 swap_bytes (uint64 disk) {
        if (plan.swap == "none" || disk == 0) return 0;
        if (disk < 32ULL << 30) return plan.swap == "auto" ? 0ULL : 1ULL << 30;
        uint64 ram = memory_bytes ();
        uint64 mib = ram / (1024 * 1024);
        mib = mib < 1024 ? 1024 : mib > 8192 ? 8192 : mib;
        return mib * 1024 * 1024;
    }

    private void update_disk_foot () {
        if (rebuilding || pages == null || pages.visible_child_name != "disk") return;
        plan.mounts = plan.mount_review = "";
        var d = chosen_disk ();
        bool advanced = advanced_choice.active;
        bool shared = beside_choice.active || manual_choice.active;
        disk_bar.visible = disk_bar_note.visible = erase_choice.active;
        if (shared) {
            next.label = "Next";
            next.sensitive = false;
            foot_note.label = "Choose a partition and use file swap, automatic or no swap. Turn off whole-disk encryption first.";
            if (d == null || d.esp.length == 0 || plan.encrypt || plan.swap == "small" || Disks.problem (d) != null) return;
            plan.layout = beside_choice.active ? "free" : "manual";
            plan.esp_id = plan.root_id = "";
            string esp_label = d.esp[0].label;
            if (manual_choice.active) {
                foot_note.label = "Use one partition as /boot/efi and one as /: press Change… beside each.";
                manual_review = "";
                int esp = -1, root = -1;
                for (int i = 0; i < roles.length; i++) {
                    if (roles[i] == "/boot/efi") esp = i;
                    if (roles[i] == "/") root = i;
                }
                if (esp < 0 || root < 0 || roles.length != d.parts.length) return;
                plan.esp_id = d.parts[esp].id;
                plan.root_id = d.parts[root].id;
                esp_label = d.parts[esp].label;
                manual_review = "\n" + d.parts[root].label + " → / (erase and format as " + plan.fs.label () + ")" +
                                "\n" + esp_label + " → /boot/efi (keep files and add boot loader)";
                for (int i = 0; i < roles.length; i++) {
                    if (roles[i] == "" || i == esp || i == root) continue;
                    var error = plan.add_mount (d.parts[i], roles[i], modes[i]);
                    if (error != null) { foot_note.label = error; return; }
                }
            } else {
                plan.esp_id = d.esp[0].id;
            }
            next.sensitive = true;
            foot_note.label = "The installer adds its own boot entry to " + esp_label;
            return;
        }
        plan.layout = "erase";
        plan.esp_id = plan.root_id = "";
        next.label = advanced ? "Open the advanced installer" : "Next";
        next.sensitive = advanced || (d != null && Disks.problem (d) == null && plan.encryption_ready ());
        if (!advanced && !plan.encryption_ready ()) {
            foot_note.label = plan.swap == "small" ? "Choose a swap file, automatic or no swap for encryption." : "Enter the same disk passphrase twice.";
            return;
        }
        foot_note.label = advanced ? "The advanced installer takes it from here, with the choices it offers."
                                   : "Nothing is erased yet: that happens when you press Install.";
    }

    // ── 3. Your account ──

    private Gtk.Widget account_page () {
        var p = page_box ();
        var h = text ("Your account", "h1");
        h.margin_bottom = 8;
        p.append (h);
        var lead = text ("The account you'll sign in with. It can also install updates and change system settings.", "lead");
        lead.margin_bottom = 22;
        p.append (lead);
        var g = two_columns ();
        g.row_spacing = 16;
        name_entry = entry ();
        user_entry = entry ();
        password_entry = password ();
        again_entry = password ();
        host_entry = entry ();
        g.attach (labelled ("Your name", name_entry), 0, 0);
        g.attach (labelled ("User name", user_entry, text ("Lower case, for signing in and your home folder.", "note")), 1, 0);
        g.attach (labelled ("Password", password_entry), 0, 1);
        g.attach (labelled ("Password again", again_entry), 1, 1);
        g.attach (labelled ("This computer's name", host_entry, text ("How it shows on your network and in Messenger.", "note")), 0, 2);
        p.append (g);

        var meter = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        meter.margin_top = 14;
        strength = new Gtk.LevelBar.for_interval (0, 4);
        strength.mode = Gtk.LevelBarMode.CONTINUOUS;
        strength.add_css_class ("strength");
        strength.width_request = 120;
        strength.valign = Gtk.Align.CENTER;
        strength.remove_offset_value (Gtk.LEVEL_BAR_OFFSET_LOW);
        strength.remove_offset_value (Gtk.LEVEL_BAR_OFFSET_HIGH);
        strength.remove_offset_value (Gtk.LEVEL_BAR_OFFSET_FULL);
        strength.update_property (Gtk.AccessibleProperty.LABEL, "Password strength", -1);
        meter.append (strength);
        account_note = text ("", "note");
        account_note.valign = Gtk.Align.CENTER;
        meter.append (account_note);
        p.append (meter);

        autologin_check = new Gtk.CheckButton.with_label ("Sign in without a password when the computer starts");
        autologin_check.margin_top = 16;
        autologin_check.add_css_class ("body");
        autologin_check.toggled.connect (() => plan.autologin = autologin_check.active);
        p.append (autologin_check);
        separate = new Gtk.CheckButton.with_label ("Use a separate password for root");
        p.append (separate);
        root_password = new Gtk.PasswordEntry ();
        root_again = new Gtk.PasswordEntry ();
        var admin = two_columns ();
        admin.attach (labelled ("Root password", root_password), 0, 0);
        admin.attach (labelled ("Root password again", root_again), 1, 0);
        admin.visible = false;
        p.append (admin);
        separate.toggled.connect (() => {
            admin.visible = plan.separate_root = separate.active;
            if (!separate.active) { root_password.text = ""; root_again.text = ""; }
            changed_account ();
        });
        root_password.changed.connect (() => { plan.root_password = root_password.text; changed_account (); });
        root_again.changed.connect (() => { plan.root_again = root_again.text; changed_account (); });

        name_entry.changed.connect (() => {
            plan.full_name = name_entry.text.replace ("\n", " ");
            if (!user_typed) set_quietly (user_entry, Plan.suggest_user (plan.full_name));
            changed_account ();
        });
        user_entry.changed.connect (() => {
            if (!filling) user_typed = user_entry.text != "";
            plan.user = user_entry.text;
            if (!host_typed) set_quietly (host_entry, Plan.suggest_hostname (plan.user, laptop));
            changed_account ();
        });
        password_entry.changed.connect (() => { plan.password = password_entry.text; changed_account (); });
        again_entry.changed.connect (() => { plan.password_again = again_entry.text; changed_account (); });
        host_entry.changed.connect (() => {
            if (!filling) host_typed = host_entry.text != "";
            plan.hostname = host_entry.text;
            changed_account ();
        });
        name_entry.activates_default = true;
        user_entry.activates_default = true;
        host_entry.activates_default = true;
        password_entry.activates_default = true;
        again_entry.activates_default = true;
        return p;
    }

    private void set_quietly (Gtk.Editable e, string value) {
        filling = true;
        e.text = value;
        filling = false;
    }

    private void changed_account () {
        if (!filling) touched = true;
        var s = Plan.strength (plan.password);
        strength.value = s;
        strength.remove_css_class ("weak");
        if (s <= 1) strength.add_css_class ("weak");
        string? problem = null;
        if (plan.full_name.strip () == "") problem = "Type your name.";
        problem = problem ?? plan.user_problem () ?? plan.password_problem () ?? plan.hostname_problem ();
        account_note.remove_css_class ("bad");
        account_note.remove_css_class ("good");
        if (problem != null && plan.password != "" && plan.password_again != "" && plan.password != plan.password_again) problem = "The two passwords don't match.";
        if (problem == null) {
            account_note.label = Plan.strength_text (s) + " The two match.";
            account_note.add_css_class ("good");
        } else if (plan.password != "" && plan.password_problem () == null) {
            account_note.label = Plan.strength_text (s) + " " + problem;
            if (touched) account_note.add_css_class ("bad");
        } else {
            account_note.label = touched ? problem : "";
            if (touched) account_note.add_css_class ("bad");
        }
        if (pages != null && pages.visible_child_name == "account") next.sensitive = plan.account_ready ();
    }

    // ── 4. Review ──

    private Gtk.Widget review_page () {
        var p = page_box ();
        var h = text ("Ready to install", "h1");
        h.margin_bottom = 8;
        p.append (h);
        var lead = text ("Check these, then press Install. It takes about ten minutes.", "lead");
        lead.margin_bottom = 12;
        p.append (lead);
        string[,] rows = {
            { "Language", "region" }, { "Disk", "disk" }, { "File system", "disk" }, { "Encryption", "disk" }, { "Account", "account" }
        };
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        list.width_request = 640;
        list.halign = Gtk.Align.START;
        for (int i = 0; i < rows.length[0]; i++) {
            var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
            r.add_css_class ("review-row");
            var k = text (rows[i, 0], "review-key");
            k.width_request = 150;
            var v = text ("", "review-value", 60);
            v.hexpand = true;
            v.selectable = false;
            var change = new Gtk.Button.with_label ("Change");
            change.add_css_class ("link-like");
            change.valign = Gtk.Align.CENTER;
            var to = rows[i, 1];
            var what = rows[i, 0];
            change.update_property (Gtk.AccessibleProperty.LABEL, "Change " + what.down (), -1);
            change.clicked.connect (() => show_page (to));
            r.append (k);
            r.append (v);
            r.append (change);
            list.append (r);
            review_values += v;
        }
        p.append (list);
        var warn = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        warn.add_css_class ("warning");
        warn.margin_top = 18;
        warn.width_request = 640;
        warn.halign = Gtk.Align.START;
        var icon = new Gtk.Image.from_icon_name ("dialog-warning-symbolic");
        icon.valign = Gtk.Align.START;
        warn.append (icon);
        review_warning = text ("", "body", 90);
        review_warning.hexpand = true;
        warn.append (review_warning);
        warn.accessible_role = Gtk.AccessibleRole.NOTE;
        p.append (warn);
        return p;
    }

    private void fill_review () {
        var zone = zones[(int) zone_drop.selected];
        review_values[0].label = "%s, keyboard %s, time zone %s".printf (plan.locale, plan.keyboard_label, zone.label);
        review_values[1].label = "%s: erased and used whole".printf (plan.disk_label);
        review_values[2].label = plan.fs == FileSystem.BTRFS ? "Btrfs, with a snapshot before each update" : plan.fs.label ();
        var target = chosen_disk ();
        uint64 bytes = target == null ? 0 : swap_bytes (target.size);
        review_values[2].label += bytes == 0 ? ", no swap" :
            ", " + Disk.human_size (bytes) + (plan.swap == "file" || plan.encrypt ? " swap file" : " swap partition");
        if (plan.layout != "erase") {
            review_values[1].label = plan.layout == "free" ? plan.disk_label + ", largest unallocated area" :
                plan.disk_label + ", partitions chosen below";
            review_values[2].label = plan.fs.label () + (plan.swap == "none" ? ", no swap" :
                plan.swap == "auto" ? ", automatic file swap if at least 32 GiB" : ", swap file");
        }
        review_values[3].label = plan.encrypt ? "LUKS2, except boot files" : "Off";
        review_values[4].label = "%s (%s), on %s%s".printf (plan.full_name.strip (), plan.user, plan.hostname,
                                                           plan.autologin ? ", signed in when it starts" : "");
        var d = chosen_disk ();
        var name = d != null && d.model.strip () != "" ? d.model.strip () : plan.disk_label;
        if (plan.layout != "erase") {
            review_warning.label = "Back up your files before installing." + (plan.layout == "free"
                ? "\nCreate a new system partition.\n" + target.esp[0].label + " → /boot/efi (keep files and add boot loader)"
                : manual_review + plan.mount_review);
            return;
        }
        review_warning.label = "Everything on %s will be erased, and can't be got back. Copy anything you want to keep first.".printf (name);
    }

    // ── 5. Installing ──

    private Gtk.Widget installing_page () {
        var p = page_box ();
        var h = text ("Installing", "h1");
        h.margin_bottom = 8;
        p.append (h);
        time_note = text ("Working out how long it will take.", "sub");
        time_note.margin_bottom = 18;
        p.append (time_note);
        bar = new Gtk.ProgressBar ();
        bar.add_css_class ("install");
        bar.width_request = 640;
        bar.halign = Gtk.Align.START;
        bar.update_property (Gtk.AccessibleProperty.LABEL, "Installing", -1);
        p.append (bar);
        step_note = text ("Starting", "body");
        step_note.margin_top = 10;
        step_note.margin_bottom = 30;
        p.append (step_note);

        wait_stack = new Gtk.Stack ();
        wait_stack.transition_type = Gtk.StackTransitionType.CROSSFADE;
        wait_stack.halign = Gtk.Align.START;
        wait_stack.width_request = 640;

        var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        card.add_css_class ("tip");
        card.valign = Gtk.Align.START;
        tip_title = text (TIPS[0, 0], "h2");
        tip_text = text (TIPS[0, 1], "body", 84);
        card.append (tip_title);
        card.append (tip_text);
        var dots = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        dots.margin_top = 10;
        for (int i = 0; i < TIPS.length[0]; i++) {
            var dot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            dot.add_css_class ("tip-dot");
            dot.valign = Gtk.Align.CENTER;
            dots.append (dot);
            tip_dots += dot;
        }
        tip_dots[0].add_css_class ("on");
        card.append (dots);
        wait_stack.add_named (card, "tips");

        var steps = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        for (int i = 0; i < Progress.count (); i++) {
            var l = text (Progress.STEPS[i, 1], "step-line");
            steps.append (l);
            step_lines += l;
        }
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = steps;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        wait_stack.add_named (scroll, "steps");
        p.append (wait_stack);
        return p;
    }

    private void next_tip () {
        tip_dots[tip].remove_css_class ("on");
        tip = (tip + 1) % TIPS.length[0];
        tip_dots[tip].add_css_class ("on");
        tip_title.label = TIPS[tip, 0];
        tip_text.label = TIPS[tip, 1];
    }

    private void on_extra () {
        bool steps = wait_stack.visible_child_name == "tips";
        wait_stack.visible_child_name = steps ? "steps" : "tips";
        extra.label = steps ? "Hide the steps" : "Show each step";
    }

    private void show_step (string name) {
        int n = Progress.index (name);
        step_note.label = Progress.label (name);
        for (int i = 0; i < step_lines.length; i++) {
            step_lines[i].remove_css_class ("done");
            step_lines[i].remove_css_class ("now");
            if (i < n) step_lines[i].add_css_class ("done");
            else if (i == n) step_lines[i].add_css_class ("now");
            step_lines[i].label = (i < n ? "✓  " : i == n ? "•  " : "    ") + Progress.STEPS[i, 1];
        }
    }

    private void show_progress (int p) {
        percent = p.clamp (0, 100);
        bar.fraction = percent / 100.0;
        if (installing) time_note.label = Progress.time_left ((get_monotonic_time () - started) / 1000000, percent) + " Keep the computer plugged in.";
    }

    // ── 6. Done, and when it failed ──

    private Gtk.Widget done_page () {
        var p = page_box ();
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        b.valign = Gtk.Align.CENTER;
        b.vexpand = true;
        var h = text ("Crimson Banner OS is installed", "h1");
        h.add_css_class ("big");
        h.margin_bottom = 8;
        b.append (h);
        done_text = text ("", "lead", 70);
        done_text.margin_bottom = 26;
        b.append (done_text);
        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var restart = new Gtk.Button.with_label ("Restart now");
        restart.add_css_class ("primary");
        restart.clicked.connect (() => {
            if (mode != Mode.NORMAL) { close (); return; }
            try { Process.spawn_command_line_async ("systemctl reboot"); }
            catch (SpawnError e) { foot_note.label = "Couldn't restart: " + e.message; }
        });
        var stay = new Gtk.Button.with_label ("Keep trying the live system");
        stay.add_css_class ("second");
        stay.clicked.connect (() => close ());
        buttons.append (restart);
        buttons.append (stay);
        b.append (buttons);
        p.append (b);
        return p;
    }

    private Gtk.Widget failed_page () {
        var p = page_box ();
        var h = text ("The installation stopped", "h1");
        h.margin_bottom = 8;
        p.append (h);
        failed_text = text ("", "lead", 72);
        failed_text.selectable = true;
        failed_text.margin_bottom = 16;
        p.append (failed_text);
        p.append (text ("A record of each step is in %s. If the disk was erased, it holds no system yet: try again, or choose another disk.".printf (LOG), "body", 90));
        return p;
    }

    // ── moving between pages ──

    public void show_page (string name) {
        pages.visible_child_name = name;
        int step = name == "region" ? 0 : name == "disk" ? 1 : name == "account" ? 2 : name == "review" ? 3 : name == "done" ? 5 : 4;
        rail.set_current (step);
        back.visible = step >= 1 && step <= 3 || name == "failed";
        next.visible = step <= 3 || name == "failed";
        extra.visible = name == "installing";
        next.label = "Next";
        next.sensitive = true;
        next.remove_css_class ("destructive");
        switch (name) {
            case "region":
                foot_note.label = "No internet connection needed: everything comes from this USB stick.";
                break;
            case "disk":
                update_disk_foot ();
                break;
            case "account":
                foot_note.label = "You can add more people later, in Settings, Users.";
                changed_account ();
                break;
            case "review":
                fill_review ();
                foot_note.label = "Pressing Install applies the changes shown above.";
                next.label = "Install";
                break;
            case "installing":
                foot_note.label = "You can leave it: it finishes on its own.";
                break;
            case "done":
                var minutes = (int) Math.ceil (finished_in / 60.0);
                foot_note.label = "Installed in %d minute%s. A record of each step is in %s.".printf (minutes, minutes == 1 ? "" : "s", LOG);
                done_text.label = "Take out the USB stick, then restart. %s's account will be waiting at the login screen.".printf (plan.full_name.strip ());
                break;
            case "failed":
                foot_note.label = "";
                back.label = "Back to the review";
                next.label = "Close";
                break;
        }
        if (name != "failed") back.label = "Back";
    }

    private void go_back () {
        var name = pages.visible_child_name;
        show_page (name == "disk" ? "region" : name == "account" ? "disk" : name == "review" ? "account" : name == "failed" ? "review" : "region");
    }

    private void go_next () {
        switch (pages.visible_child_name) {
            case "region": show_page ("disk"); break;
            case "disk":
                if (advanced_choice.active) { open_advanced (); return; }
                if (!next.sensitive) return;
                show_page ("account");
                break;
            case "account":
                if (!plan.account_ready ()) { touched = true; changed_account (); return; }
                show_page ("review");
                break;
            case "review": install (); break;
            case "failed": close (); break;
        }
    }

    // next to another system, or partitions chosen by hand: Calamares, until this installer does those too
    private void open_advanced () {
        if (mode != Mode.NORMAL) return;
        try {
            Process.spawn_async (null, { ADVANCED }, null, SpawnFlags.SEARCH_PATH, null, null);
            close ();
        } catch (SpawnError e) {
            foot_note.label = "The advanced installer couldn't be started: " + e.message;
        }
    }

    // ── installing ──

    private void install () {
        installing = true;
        started = get_monotonic_time ();
        last_error = "";
        show_page ("installing");
        show_step ("checks");
        show_progress (0);
        Timeout.add_seconds (14, () => {
            if (!installing) return Source.REMOVE;
            if (wait_stack.visible_child_name == "tips") next_tip ();
            return Source.CONTINUE;
        });
        if (mode == Mode.SAMPLE) return;
        run_backend.begin ();
    }

    private async void run_backend () {
        // a stand-in given by the tests runs as whoever runs the installer; the real one as root, through sudo
        var stand_in = Environment.get_variable ("CRIMSON_INSTALLER_BACKEND");
        string[] argv = stand_in != null ? new string[] { stand_in }
                      : Environment.get_user_name () == "root" ? new string[] { BACKEND } : new string[] { "sudo", "-n", BACKEND };
        bool ok = false;
        try {
            var proc = new Subprocess.newv (argv, SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE);
            var input = proc.get_stdin_pipe ();
            var plan_text = plan.to_input ();
            yield input.write_all_async (plan_text.data, Priority.DEFAULT, null, null);
            yield input.close_async ();
            var lines = new DataInputStream (proc.get_stdout_pipe ());
            string? line;
            while ((line = yield lines.read_line_utf8_async ()) != null) {
                string t;
                switch (Progress.parse (line, out t)) {
                    case Said.STEP:
                        show_step (t);
                        if (mode == Mode.TEST) { print ("step %s\n", Progress.label (t)); stdout.flush (); }
                        break;
                    case Said.PROGRESS: show_progress (int.parse (t)); break;
                    case Said.ERROR: last_error = t; break;
                    case Said.DONE: ok = true; break;
                    default: break;
                }
            }
            yield proc.wait_async ();
            if (!proc.get_successful ()) ok = false;
            if (!ok && last_error == "") last_error = "It stopped without saying why (exit %d).".printf (proc.get_exit_status ());
        } catch (Error e) {
            last_error = "crimson-install-system couldn't be run: " + e.message;
        }
        end_install (ok);
    }

    private void end_install (bool ok) {
        installing = false;
        finished_in = (get_monotonic_time () - started) / 1000000;
        if (ok) {
            show_progress (100);
            show_page ("done");
        } else {
            failed_text.label = last_error;
            show_page ("failed");
            rail.set_current (4);
        }
        finished (ok, last_error);
    }

    // ── what CI and the samples drive ──

    /// Fills the fields as a person would, from a plan file (the same KEY=VALUE lines the backend reads), and goes
    /// through the pages to Install.
    public void run_test_plan (HashTable<string, string> values) {
        int locale_index = Regions.find (locales, values["locale"] ?? "en_US.UTF-8");
        if (locale_index < 0) { finished (false, "Unknown locale"); return; }
        locale_drop.selected = locale_index;
        if ((values.contains ("keyboard") && Regions.find (keyboards, values["keyboard"]) < 0) ||
            (values.contains ("timezone") && Regions.find (zones, values["timezone"]) < 0)) {
            finished (false, "Unknown keyboard or time zone");
            return;
        }
        if (values.contains ("keyboard")) { int k = Regions.find (keyboards, values["keyboard"]); if (k >= 0) keyboard_drop.selected = k; }
        if (values.contains ("timezone")) { int z = Regions.find (zones, values["timezone"]); if (z >= 0) zone_drop.selected = z; }
        int step = 0;
        Timeout.add (700, () => {
            switch (step++) {
                case 0: go_next (); break;     // to Disk
                case 1:
                    for (int i = 0; i < disks.length; i++)
                        if (disks[i].path == values["disk"]) disk_drop.selected = i;
                    var target = chosen_disk ();
                    if (target == null || target.path != values["disk"] || Disks.problem (target) != null) {
                        finished (false, "Missing or unavailable installation disk");
                        return Source.REMOVE;
                    }
                    for (int i = 0; i < Plan.SWAP.length; i++)
                        if (Plan.SWAP[i] == values["swap"]) swap_drop.selected = i;
                    if (values["encrypt"] == "1") {
                        enc.active = true;
                        key_entry.text = values["passphrase"];
                        key_confirm.text = values["passphrase"];
                        if (!plan.encryption_ready ()) { finished (false, "Invalid encryption settings"); return Source.REMOVE; }
                    }
                    var fs = values["fs"] ?? "btrfs";
                    fs_buttons[fs == "ext4" ? 1 : fs == "xfs" ? 2 : 0].active = true;
                    go_next ();               // to Your account
                    break;
                case 2:
                    name_entry.text = values["fullname"] ?? "Test User";
                    if (values.contains ("user")) user_entry.text = values["user"];
                    password_entry.text = values["password"] ?? "";
                    again_entry.text = values["password"] ?? "";
                    if (values.contains ("rootpassword")) {
                        separate.active = true;
                        root_password.text = values["rootpassword"];
                        root_again.text = values["rootpassword"];
                    }
                    if (values.contains ("hostname")) host_entry.text = values["hostname"];
                    autologin_check.active = values["autologin"] == "1";
                    if (!plan.account_ready ()) { printerr ("crimson-installer: the test plan's account won't do\n"); finished (false, "account"); return Source.REMOVE; }
                    go_next ();               // to Review
                    break;
                case 3:
                    if (mode == Mode.TEST) go_next (); // Install
                    return Source.REMOVE;
            }
            return Source.CONTINUE;
        });
    }

    /// A page as it looks with a sample's choices, for the screenshots.
    public void show_sample (string page) {
        keyboard_drop.selected = int.max (0, Regions.find (keyboards, "us"));
        name_entry.text = "Alex Rivera";
        password_entry.text = "correct horse";
        again_entry.text = "correct horse";
        if (!laptop) set_quietly (host_entry, "alex-desktop");
        plan.hostname = host_entry.text;
        touched = false;
        finished_in = 9 * 60;
        switch (page) {
            case "manual":
            case "manual-review":
            case "manual-change":
                show_page ("disk");
                manual_choice.active = true;
                var d = chosen_disk ();
                for (int i = 0; d != null && i < d.parts.length; i++) {
                    if (d.parts[i].system && !("/" in roles)) roles[i] = "/";
                    else if (d.parts[i].data && d.parts[i].fstype == "") { roles[i] = "/home"; modes[i] = "ext4"; }
                    else if (d.parts[i].data && d.parts[i].reusable ()) roles[i] = "/mnt/projects";
                }
                if (d != null) fill_part_table (d);
                if (!next.sensitive || plan.layout != "manual" || !plan.mounts.contains (":/mnt/projects:keep"))
                    printerr ("crimson-installer: the manual sample didn't make a plan: %s\n", foot_note.label);
                if (page == "manual-review") show_page ("review");
                if (page == "manual-change" && d != null) change_part (d, 3);
                break;
            case "installing":
                install ();
                started = get_monotonic_time () - 240 * 1000000L;
                show_step ("copy");
                show_progress (62);
                step_note.label = "Copying the system";
                break;
            case "failed":
                last_error = "Couldn't make the file system on /dev/sda4.";
                installing = true;
                started = get_monotonic_time ();
                end_install (false);
                break;
            default:
                show_page (page);
                break;
        }
    }
}

}
