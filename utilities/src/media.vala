// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

// ── screenshots and recordings ──

/// Finds a program on PATH (the tests give their own).
public delegate string? Which (string program);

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

/// Whether this is a Mac with the FaceTime HD camera (Broadcom 1570), whose driver isn't part of Linux.
public bool has_facetime_camera (string pci = "/sys/bus/pci/devices") {
    try {
        var d = Dir.open (pci);
        string? n;
        while ((n = d.read_name ()) != null) {
            string vendor, device;
            try {
                FileUtils.get_contents (Path.build_filename (pci, n, "vendor"), out vendor);
                FileUtils.get_contents (Path.build_filename (pci, n, "device"), out device);
            } catch (Error e) { continue; }
            if (vendor.strip () == "0x14e4" && device.strip () == "0x1570") return true;
        }
    } catch (Error e) { }
    return false;
}

}
