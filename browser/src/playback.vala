// SPDX-License-Identifier: GPL-3.0-or-later
// Pages that crash on some computers: WebKit plays media through GStreamer and draws with the GPU, and both can take a
// page's process down. After a crash, first hardware video decoding is turned off, then GPU drawing, each remembered
// for three days. REDSTAR_ONLINE_HWDECODE and REDSTAR_ONLINE_GPU, 0 or 1, decide instead.
namespace Online.Playback {

    public const string MEDIA_HINT = "Pages that play sound or video need GStreamer's plugins: sudo pacman -S gst-plugins-good gst-plugins-bad gst-libav";

    // GStreamer's VA-API, NVDEC and V4L2 decoders; software decoding (gst-libav) stays
    private const string NO_HW_DECODERS = "vah264dec:NONE,vah265dec:NONE,vavp8dec:NONE,vavp9dec:NONE,vaav1dec:NONE,vampeg2dec:NONE,"
        + "vaapidecodebin:NONE,vaapih264dec:NONE,vaapih265dec:NONE,vaapivp9dec:NONE,vaapiav1dec:NONE,"
        + "nvh264dec:NONE,nvh265dec:NONE,nvvp9dec:NONE,nvav1dec:NONE,v4l2slh264dec:NONE,v4l2slvp9dec:NONE";
    private const string RANKS = "GST_PLUGIN_FEATURE_RANK";

    private int media_state = -1;

    /// Whether GStreamer's audio sink (gst-plugins-good) is there: without it a page's process crashes as soon as it
    /// plays anything. Looked for once.
    public bool media_ok () {
        if (media_state < 0) {
            unowned string[]? none = null;
            Gst.init (ref none);
            media_state = Gst.ElementFactory.find ("autoaudiosink") != null ? 1 : 0;
            if (media_state == 0) printerr ("online: GStreamer's audio sink is missing — %s\n", MEDIA_HINT);
        }
        return media_state == 1;
    }

    private string flag_file (string name) { return Path.build_filename (Environment.get_user_cache_dir (), "redstaros", "online", name); }

    private bool flag_recent (string name) {
        Posix.Stat st;
        return Posix.stat (flag_file (name), out st) == 0 && new DateTime.now_utc ().to_unix () - (int64) st.st_mtime < 3 * 24 * 3600;
    }

    private void set_flag (string name, string why) {
        try { FileUtils.set_contents (flag_file (name), why + "\n"); }
        catch (Error e) { printerr ("online: %s\n", e.message); }
    }

    private bool hwdecode_on () { return !(Environment.get_variable (RANKS) ?? "").contains ("vah264dec:NONE"); }

    /// New page processes inherit this from us.
    private void hwdecode_off () {
        var old = Environment.get_variable (RANKS) ?? "";
        Environment.set_variable (RANKS, old != "" ? old + "," + NO_HW_DECODERS : NO_HW_DECODERS, true);
    }

    private bool gpu_on (WebKit.Settings s) { return s.hardware_acceleration_policy != WebKit.HardwareAccelerationPolicy.NEVER; }

    /// At the start: what was turned off after a crash, or asked for.
    public void begin (WebKit.Settings s) {
        var hw = Environment.get_variable ("REDSTAR_ONLINE_HWDECODE");
        if (hw == "0" || (hw != "1" && flag_recent ("hwdecode-off"))) {
            hwdecode_off ();
            printerr ("online: hardware video decoding is off (%s)\n", hw == "0" ? "REDSTAR_ONLINE_HWDECODE=0" : "a page crashed with it on, less than three days ago");
        }
        var gpu = Environment.get_variable ("REDSTAR_ONLINE_GPU");
        if (gpu == "0" || (gpu != "1" && flag_recent ("gpu-off"))) {
            s.hardware_acceleration_policy = WebKit.HardwareAccelerationPolicy.NEVER;
            printerr ("online: GPU drawing is off (%s)\n", gpu == "0" ? "REDSTAR_ONLINE_GPU=0" : "a page crashed with it on, less than three days ago");
        }
    }

    /// After a page's process ended: true when something was turned off and the page is worth loading again; else what
    /// to tell the person.
    public bool crashed (WebKit.Settings s, WebKit.WebProcessTerminationReason why, string? uri, out string detail) {
        detail = "";
        bool crash = why == WebKit.WebProcessTerminationReason.CRASHED;
        bool memory = why == WebKit.WebProcessTerminationReason.EXCEEDED_MEMORY_LIMIT;
        printerr ("online: the page's process ended (%s) at %s; hardware video decoding %s, GPU drawing %s\n",
            memory ? "memory limit" : crash ? "crashed" : "stopped", uri ?? "?", hwdecode_on () ? "on" : "off", gpu_on (s) ? "on" : "off");
        if (memory) { detail = "It used too much memory."; return false; }
        if (crash && !media_ok ()) {
            detail = "It plays sound or video, and GStreamer's plugins aren't installed. " + MEDIA_HINT;
            return false;
        }
        if (crash && hwdecode_on () && Environment.get_variable ("REDSTAR_ONLINE_HWDECODE") != "1") {
            hwdecode_off ();
            set_flag ("hwdecode-off", "the page process crashed with hardware video decoding on");
            printerr ("online: hardware video decoding is off now (for three days); reloading the page\n");
            return true;
        }
        if (crash && gpu_on (s) && Environment.get_variable ("REDSTAR_ONLINE_GPU") != "1") {
            s.hardware_acceleration_policy = WebKit.HardwareAccelerationPolicy.NEVER;
            set_flag ("gpu-off", "the page process crashed with GPU drawing on");
            printerr ("online: GPU drawing is off now (for three days); reloading the page\n");
            return true;
        }
        detail = "Its process ended unexpectedly, also with video decoded and pages drawn by the CPU. "
            + "~/.config/redstaros/online.log has the details; coredumpctl info WebKitWebProcess shows where it crashed.";
        return false;
    }
}
