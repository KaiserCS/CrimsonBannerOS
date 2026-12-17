// SPDX-License-Identifier: GPL-3.0-or-later
// What Image Viewer, Camera, Screenshot, Screen Recorder and Calendar work out without a window: which files are
// pictures, how a picture is turned and fitted, the programs that take screenshots and recordings and their
// arguments, file names, and the calendar's events on disk (~/.config/redstaros/events.json, shared with the shell's
// calendar flyout and reminders).
namespace Utility {

// ── pictures ──

public const string[] IMAGE_EXTENSIONS = { ".png", ".jpg", ".jpeg", ".gif", ".bmp", ".webp", ".tif", ".tiff" };

public bool is_image (string name) {
    var n = name.down ();
    foreach (var e in IMAGE_EXTENSIONS) if (n.has_suffix (e)) return true;
    return false;
}

/// The pictures in a folder, by name (case aside), at most `max`.
public string[] images_in (string folder, int max = 500) {
    var names = new GenericArray<string> ();
    try {
        var d = Dir.open (folder);
        string? n;
        while ((n = d.read_name ()) != null)
            if (n[0] != '.' && is_image (n) && FileUtils.test (Path.build_filename (folder, n), FileTest.IS_REGULAR)) names.add (n);
    } catch (Error e) { }
    names.sort ((a, b) => {
        int c = a.casefold ().collate (b.casefold ());
        return c != 0 ? c : strcmp (a, b);
    });
    string[] r = {};
    for (int i = 0; i < names.length && i < max; i++) r += Path.build_filename (folder, names[i]);
    return r;
}

/// A turn and flips that undo how the camera held the picture (EXIF orientation, 1 to 8): clockwise degrees, and
/// the flips applied before turning.
public void orientation (int origin, out int rot, out bool flip_h, out bool flip_v) {
    rot = 0; flip_h = false; flip_v = false;
    switch (origin) {
    case 2: flip_h = true; break;
    case 3: rot = 180; break;
    case 4: flip_v = true; break;
    case 5: rot = 270; flip_h = true; break;
    case 6: rot = 90; break;
    case 7: rot = 90; flip_h = true; break;
    case 8: rot = 270; break;
    }
}

/// The zoom that fits a w × h picture, turned by rot, into vw × vh. Without `fill`, small pictures stay their size.
public double fit_zoom (int w, int h, int rot, double vw, double vh, bool fill) {
    if (w <= 0 || h <= 0) return 1;
    bool sideways = rot % 180 != 0;
    double ew = sideways ? h : w, eh = sideways ? w : h;
    double z = double.min (double.max (50, vw) / ew, double.max (50, vh) / eh);
    return fill ? z : double.min (1, z);
}

public double clamp_zoom (double z) { return z.clamp (0.02, 32); }

/// "86%".
public string zoom_text (double z) { return "%d%%".printf ((int) Math.round (z * 100)); }

/// "640 KB", "2.4 MB".
public string size_text (int64 bytes) {
    if (bytes >= 1048576) return "%s MB".printf (one_place (bytes / 1048576.0));
    return "%lld KB".printf (int64.max (1, bytes / 1024));
}

/// A number with at most one decimal, written with a point whatever the locale.
public string one_place (double v) {
    var s = "%.1f".printf (Math.round (v * 10) / 10).replace (",", ".");
    return s.has_suffix (".0") ? s.substring (0, s.length - 2) : s;
}

// ── screenshots and recordings ──

/// Finds a program on PATH (the tests give their own).
public delegate string? Which (string program);

public string? on_path (string program) { return Environment.find_program_in_path (program); }

public string user_folder (UserDirectory which, string fallback) {
    var d = Environment.get_user_special_dir (which);
    return d != null && d != Environment.get_home_dir () ? d : Path.build_filename (Environment.get_home_dir (), fallback);
}

public string screenshots_folder () { return Path.build_filename (user_folder (UserDirectory.PICTURES, "Pictures"), "Screenshots"); }
public string recordings_folder () { return Path.build_filename (user_folder (UserDirectory.VIDEOS, "Videos"), "Recordings"); }

public string screenshot_name (DateTime t) { return t.format ("Screenshot %Y-%m-%d %H-%M-%S.png"); }
public string recording_name (DateTime t) { return t.format ("Recording %Y-%m-%d %H-%M-%S.mp4"); }
public string photo_name (DateTime t) { return t.format ("Photo %Y-%m-%d %H-%M-%S.jpg"); }
public string video_name (DateTime t) { return t.format ("Video %Y-%m-%d %H-%M-%S.mp4"); }

/// A photo Camera took: its own names, and earlier versions' (RedStar_…).
public bool is_camera_photo (string name) {
    return name.has_suffix (".jpg") && (name.has_prefix ("Photo ") || name.has_prefix ("RedStar_"));
}

/// The program and arguments that take a screenshot into `file` (grim, with -g for a part, "x,y wxh"), or null when
/// it isn't installed.
public string[]? screenshot_command (string file, string? geometry, Which which) {
    var grim = which ("grim");
    if (grim == null) return null;
    string[] g = geometry != null ? new string[] { grim, "-g", geometry, file } : new string[] { grim, file };
    return g;
}

public string screenshot_missing () {
    return "Install grim to take screenshots (sudo pacman -S grim).";
}

/// A rectangle in screen coordinates.
public struct Area { public int x; public int y; public int width; public int height; }

/// wf-recorder's arguments (after the program itself). area: what to record, null for the whole screen.
public string[] recorder_args (string file, Area? area, bool mic) {
    string[] a = {};
    if (area != null) { a += "-g"; a += "%d,%d %dx%d".printf (area.x, area.y, area.width, area.height); }
    if (mic) a += "--audio";
    a += "-f"; a += file;
    return a;
}

/// Camera: one frame from a Video4Linux device into a JPEG, and a video until it's stopped (FFmpeg).
public string[] photo_args (string device, string file) {
    string[] a = { "-loglevel", "error", "-y", "-f", "v4l2", "-i", device, "-frames:v", "1", file };
    return a;
}

public string[] video_args (string device, string file) {
    string[] a = { "-loglevel", "error", "-y", "-f", "v4l2", "-i", device, file };
    return a;
}

/// The cameras: /dev/video0, /dev/video1…
public string[] camera_devices (string dev = "/dev") {
    var names = new GenericArray<string> ();
    try {
        var d = Dir.open (dev);
        string? n;
        while ((n = d.read_name ()) != null) if (n.has_prefix ("video")) names.add (Path.build_filename (dev, n));
    } catch (Error e) { }
    names.sort (strcmp);
    return names.data;
}

/// A camera's name as its driver gives it (/sys/class/video4linux/video0/name: "Integrated Camera"), else its device.
public string camera_name (string device, string sys = "/sys/class/video4linux") {
    string name;
    try { FileUtils.get_contents (Path.build_filename (sys, Path.get_basename (device), "name"), out name); }
    catch (Error e) { return device; }
    name = name.strip ();
    return name.length > 0 ? name : device;
}

// ── the calendar ──

/// One event, as the shell's CalendarStore keeps it: date yyyy-MM-dd, time HH:mm or "" (all day).
public class CalEvent : Object {
    public string id = "";
    public string date = "";
    public string time = "";
    public string title = "";
    public bool notified;
    public bool holiday;   // one of Holidays.on: shown, never saved, reminded of or deleted

    /// "09:30  Committee" or "All day  Committee".
    public string text () { return (time.length > 0 ? time : "All day") + "  " + title; }
}

/// A time as it's typed ("9:30", "14:05") as the calendar keeps it ("09:30"); "" stays "" (all day); null when it
/// isn't a time.
public string? parse_time (string text) {
    var t = text.strip ();
    if (t.length == 0) return "";
    var parts = t.split (":");
    if (parts.length != 2 || parts[0].length < 1 || parts[0].length > 2 || parts[1].length != 2) return null;
    foreach (var p in parts) for (int i = 0; i < p.length; i++) if (!p[i].isdigit ()) return null;
    int h = int.parse (parts[0]), m = int.parse (parts[1]);
    if (h > 23 || m > 59) return null;
    return "%02d:%02d".printf (h, m);
}

public string date_key (DateTime d) { return d.format ("%Y-%m-%d"); }

/// The events file. Read again before each change, since the shell writes to it too (it marks reminders shown).
public class EventStore : Object {
    public string file;
    public GenericArray<CalEvent> all = new GenericArray<CalEvent> ();
    /// Holidays (holidays.vala) shown with the events: on unless turned off in Calendar (calendar.conf, beside events.json).
    public bool holidays = true;

    public EventStore (string? file = null) {
        this.file = file ?? Path.build_filename (config_dir (), "events.json");
        load ();
    }

    string choices_file () { return Path.build_filename (Path.get_dirname (file), "calendar.conf"); }

    public void set_holidays (bool on) {
        holidays = on;
        var k = new KeyFile ();
        try { k.load_from_file (choices_file (), KeyFileFlags.KEEP_COMMENTS); } catch (Error e) { }
        k.set_boolean ("calendar", "holidays", on);
        try {
            DirUtils.create_with_parents (Path.get_dirname (file), 0700);
            k.save_to_file (choices_file ());
        } catch (Error e) { warning ("couldn't save the calendar's choices: %s", e.message); }
    }

    public void load () {
        all = new GenericArray<CalEvent> ();
        holidays = Holidays.shown (Path.get_dirname (file));
        try {
            var p = new Json.Parser ();
            p.load_from_file (file);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.ARRAY) return;
            root.get_array ().foreach_element ((a, i, n) => {
                if (n.get_node_type () != Json.NodeType.OBJECT) return;
                var o = n.get_object ();
                var e = new CalEvent ();
                e.id = o.has_member ("Id") ? o.get_string_member_with_default ("Id", "") : "";
                e.date = o.get_string_member_with_default ("Date", "");
                e.time = o.get_string_member_with_default ("Time", "");
                e.title = o.get_string_member_with_default ("Title", "");
                e.notified = o.get_boolean_member_with_default ("Notified", false);
                if (e.id.length == 0) e.id = Uuid.string_random ().replace ("-", "");
                all.add (e);
            });
        } catch (Error e) { }
    }

    public bool save () {
        var b = new Json.Builder ();
        b.begin_array ();
        foreach (var e in all) {
            b.begin_object ();
            b.set_member_name ("Id"); b.add_string_value (e.id);
            b.set_member_name ("Date"); b.add_string_value (e.date);
            b.set_member_name ("Time"); b.add_string_value (e.time);
            b.set_member_name ("Title"); b.add_string_value (e.title);
            b.set_member_name ("Notified"); b.add_boolean_value (e.notified);
            b.end_object ();
        }
        b.end_array ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        try {
            DirUtils.create_with_parents (Path.get_dirname (file), 0700);
            return FileUtils.set_contents (file, g.to_data (null));
        } catch (Error e) { warning ("couldn't save events: %s", e.message); return false; }
    }

    /// A day's events, all-day ones first, then by time.
    public CalEvent[] on (string date) {
        var day = new GenericArray<CalEvent> ();
        foreach (var e in all) if (e.date == date) day.add (e);
        day.sort ((a, b) => strcmp (a.time, b.time));
        var name = holidays ? Holidays.on (date) : null;
        if (name != null) {
            var h = new CalEvent ();
            h.date = date; h.title = name; h.holiday = true; h.notified = true;
            day.insert (0, h);
        }
        return day.data;
    }

    /// Whether a day has an event or a holiday on it.
    public bool busy (string date) {
        foreach (var e in all) if (e.date == date) return true;
        return holidays && Holidays.on (date) != null;
    }

    /// The days of a month (1–31) that have something on.
    public int[] busy_days (int year, int month) {
        var prefix = "%04d-%02d-".printf (year, month);
        int[] days = {};
        foreach (var e in all) if (e.date.has_prefix (prefix)) {
            int d = int.parse (e.date.substring (prefix.length));
            bool seen = false;
            foreach (var x in days) if (x == d) seen = true;
            if (!seen && d >= 1 && d <= 31) days += d;
        }
        if (!holidays) return days;
        int last = Date.get_days_in_month ((DateMonth) month, (DateYear) year);
        for (int d = 1; d <= last; d++) {
            if (Holidays.on (prefix + "%02d".printf (d)) == null) continue;
            bool seen = false;
            foreach (var x in days) if (x == d) seen = true;
            if (!seen) days += d;
        }
        return days;
    }

    public CalEvent add (string date, string time, string title) {
        load ();
        var e = new CalEvent ();
        e.id = Uuid.string_random ().replace ("-", "");
        e.date = date; e.time = time; e.title = title;
        all.add (e);
        save ();
        return e;
    }

    public void remove (string id) {
        if (id == "") return;      // a holiday
        load ();
        for (int i = 0; i < all.length; i++) if (all[i].id == id) { all.remove_index (i); break; }
        save ();
    }
}

}
