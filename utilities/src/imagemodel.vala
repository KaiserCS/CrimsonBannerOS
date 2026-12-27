// SPDX-License-Identifier: GPL-3.0-or-later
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

}
