// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/screenshots", () => {
        var w = screenshot_command ("/tmp/s.png", null, (p) => p == "grim" ? "/usr/bin/grim" : null);
        eq (string.joinv (" ", w), "/usr/bin/grim /tmp/s.png", "grim");
        var g = screenshot_command ("/tmp/s.png", "10,20 300x200", (p) => p == "grim" ? "/usr/bin/grim" : null);
        eq (string.joinv (" ", g), "/usr/bin/grim -g 10,20 300x200 /tmp/s.png", "a part, with -g");
        yes (screenshot_command ("/tmp/s.png", null, (p) => p == "maim" ? "/usr/bin/maim" : null) == null, "grim not installed: null");
        yes (screenshot_missing ().contains ("grim"), "what to install");
        eq (screenshot_name (new DateTime.local (2026, 12, 2, 19, 4, 5)), "Screenshot 2026-12-02 19-04-05.png", "a screenshot's name");
        yes (screenshots_folder ().has_suffix ("/Screenshots"), "in Pictures/Screenshots");
    });

    Test.add_func ("/screen-recorder", () => {
        Area part = { 10, 20, 300, 200 };
        eq (string.joinv (" ", recorder_args ("/tmp/r.mp4", part, true)), "-g 10,20 300x200 --audio -f /tmp/r.mp4",
            "wf-recorder with the area and the microphone");
        eq (string.joinv (" ", recorder_args ("/tmp/r.mp4", null, false)), "-f /tmp/r.mp4", "wf-recorder, everything");
        eq (recording_name (new DateTime.local (2026, 12, 2, 19, 4, 5)), "Recording 2026-12-02 19-04-05.mp4", "a recording's name");
    });

    Test.add_func ("/camera", () => {
        try {
            var p = string.joinv (" ", photo_args ("/dev/video0", "/tmp/p.jpg"));
            eq (p, "-loglevel error -y -f v4l2 -i /dev/video0 -frames:v 1 /tmp/p.jpg", "one frame");
            yes (!string.joinv (" ", video_args ("/dev/video0", "/tmp/v.mp4")).contains ("frames"), "a video runs until it's stopped");
            yes (is_camera_photo ("Photo 2026-12-02 19-04-05.jpg") && is_camera_photo ("RedStar_20261202_190405.jpg"), "its photos, and earlier ones");
            yes (!is_camera_photo ("Holiday.jpg") && !is_camera_photo ("Photo.png"), "not other pictures");
            var dev = DirUtils.make_tmp ("dev-XXXXXX");
            foreach (var n in new string[] { "video1", "video0", "null" }) FileUtils.set_contents (Path.build_filename (dev, n), "");
            var cams = camera_devices (dev);
            yes (cams.length == 2 && cams[0].has_suffix ("/video0"), "the video devices, in order");
            var sys = DirUtils.make_tmp ("sys-XXXXXX");
            DirUtils.create_with_parents (Path.build_filename (sys, "video0"), 0755);
            FileUtils.set_contents (Path.build_filename (sys, "video0", "name"), "Integrated Camera: Integrated C\n");
            eq (camera_name ("/dev/video0", sys), "Integrated Camera: Integrated C", "a camera by its driver's name");
            eq (camera_name ("/dev/video1", sys), "/dev/video1", "else by its device");
            var pci = Path.build_filename (sys, "pci");
            foreach (var id in new string[] { "0x43ba", "0x1570" }) {
                yes (!has_facetime_camera (pci), "no FaceTime camera: none, or Broadcom's Wi-Fi");
                DirUtils.create_with_parents (Path.build_filename (pci, id), 0755);
                FileUtils.set_contents (Path.build_filename (pci, id, "vendor"), "0x14e4\n");
                FileUtils.set_contents (Path.build_filename (pci, id, "device"), id + "\n");
            }
            yes (has_facetime_camera (pci), "a Mac's FaceTime camera");
            try { new Subprocess.newv ({ "rm", "-rf", sys }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
            try { new Subprocess.newv ({ "rm", "-rf", dev }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
        } catch (Error e) { error (e.message); }
    });

    return Test.run ();
}
