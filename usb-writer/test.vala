// SPDX-License-Identifier: GPL-3.0-or-later
using Writer;

private void quiet (string phase, double fraction) { assert (fraction >= 0 && fraction <= 1); }

private void round_trip (Writer.Image image) throws Error {
    string path;
    int fd = FileUtils.open_tmp ("usb-writer-test-XXXXXX", out path);
    FileUtils.unlink (path);
    try {
        assert (!matches_fd (fd, 1, 1, image.size));
        var job = new Cancellable ();
        try { image.transfer (fd, image.size - 1, job, quiet); assert_not_reached (); }
        catch (IOError.INVALID_DATA e) {}
        var stopped = new Cancellable ();
        stopped.cancel ();
        try { image.transfer (fd, image.size, stopped, quiet); assert_not_reached (); }
        catch (IOError.CANCELLED e) {}
        assert (Posix.lseek (fd, 0, Posix.SEEK_END) == 0);
        image.transfer (fd, image.size, job, quiet);
        assert (Posix.lseek (fd, 0, Posix.SEEK_END) == image.size);
        assert (Posix.pwrite (fd, "x", 1, 510) == 1);
        try { image.verify (fd, job, quiet); assert_not_reached (); }
        catch (IOError.INVALID_DATA e) {}
    } finally { Posix.close (fd); }
}

private void images () throws Error {
    var bytes = new uint8[2099200];
    bytes[510] = 0x55;
    bytes[511] = 0xaa;
    Memory.copy ((uint8*) bytes + 32769, "CD001", 5);
    bytes[bytes.length - 1] = 42;
    var sum = Checksum.compute_for_data (ChecksumType.SHA256, bytes);
    string dir = DirUtils.make_tmp ("usb-writer-XXXXXX");
    var file = Path.build_filename (dir, "test.iso");
    var side = file + ".sha256";
    var job = new Cancellable ();
    try {
        FileUtils.set_data (file, bytes);
        var alone = Writer.Image.local (file, job, quiet);
        assert (alone.calculated == sum && alone.digest == "");
        try { alone.transfer (-1, alone.size, job, quiet); assert_not_reached (); }
        catch (IOError.INVALID_DATA e) {}
        try { alone.check_digest (sum.substring (1)); assert_not_reached (); }
        catch (IOError.INVALID_DATA e) {}
        assert (alone.digest == "");
        alone.check_digest (sum.up ());
        assert (alone.digest == sum);
        round_trip (alone);
        FileUtils.set_contents (side, string.nfill (64, '0'));
        try { Writer.Image.local (file, job, quiet); assert_not_reached (); }
        catch (IOError.INVALID_DATA e) {}
        FileUtils.set_contents (side, sum + "  test.iso\n");
        var image = Writer.Image.local (file, job, quiet);
        assert (image.digest == sum && image.size == bytes.length);
        bytes[510] = 0;
        FileUtils.set_data (file, bytes);
        try { Writer.Image.local (file, job, quiet); assert_not_reached (); }
        catch (IOError.INVALID_DATA e) {}
        FileUtils.set_contents (side, Checksum.compute_for_data (ChecksumType.SHA256, bytes));
        try { Writer.Image.local (file, job, quiet); assert_not_reached (); }
        catch (IOError.INVALID_DATA e) {}
        round_trip (image);
        try { digest_line (sum + "  other.iso", "test.iso"); assert_not_reached (); }
        catch (IOError.INVALID_DATA e) {}
        assert (digest_line (sum.up () + " *test.iso", "test.iso") == sum);
    } finally { FileUtils.unlink (side); FileUtils.unlink (file); DirUtils.remove (dir); }
}

private void releases () throws Error {
    string name = "crimson-banner-1.2.3-x86_64.iso";
    string info = """{"tag_name":"v1.2.3","draft":false,"prerelease":false,"assets":[
        {"name":"ISO.part02","size":2},{"name":"ISO.sha256","size":100},{"name":"ISO.part01","size":3}]}""".replace ("ISO", name);
    var parts = new Release (info);
    assert (parts.files.length == 2 && parts.files[0] == name + ".part01" && parts.total == 5);
    var single = new Release (info.replace (".part02", ""));
    assert (single.files.length == 1 && single.total == 2);
    try { new Release (info.replace (".sha256", ".txt")); assert_not_reached (); }
    catch (IOError.INVALID_DATA e) {}
    try { new Release (info.replace ("false", "true")); assert_not_reached (); }
    catch (IOError.INVALID_DATA e) {}
}

private Variant props (string text) throws Error {
    return Variant.parse (VariantType.VARDICT, text, null, null);
}

private void safeguards () throws Error {
    var drive = props ("{'ConnectionBus': <'usb'>, 'Optical': <false>, 'MediaAvailable': <true>}");
    string flags = "{'HintSystem': <false>, 'HintIgnore': <false>, 'ReadOnly': <false>}";
    assert (eligible (drive, props (flags)));
    foreach (var key in new string[] { "HintSystem", "ReadOnly", "HintIgnore" })
        assert (!eligible (drive, props (flags.replace (key + "': <false>", key + "': <true>"))));
    assert (!eligible (drive, props ("{}")));
    assert (!eligible (props ("{'ConnectionBus': <'sata'>, 'MediaAvailable': <true>, 'Optical': <false>}"), props (flags)));
    var mounted = Variant.parse (new VariantType ("a{oa{sa{sv}}}"),
        "{'/part': {'org.freedesktop.UDisks2.Block': {'Drive': <objectpath '/disk'>}, 'org.freedesktop.UDisks2.Filesystem': {'MountPoints': <[b'/home']>}}}", null, null);
    assert (busy (mounted, "/disk") && !busy (mounted, "/other"));
    var a = new Target ();
    a.sequence = 2; a.path = "/disk"; a.device = "/dev/sdz"; a.model = "USB"; a.size = 124; a.number = 10;
    var b = new Target ();
    b.sequence = 3; b.path = a.path; b.device = a.device; b.model = a.model; b.size = a.size; b.number = a.number;
    assert (!a.same (b));
    b.sequence = 2;
    assert (a.same (b));
}

int main (string[] args) {
    try {
        safeguards ();
        releases ();
        images ();
        if (args.length == 2 && args[1] == "--scan") {
            print ("Eligible USB drives: %u\n", discover (new Cancellable ()).length);
        } else if (args.length == 2) {
            var cancel = new Cancellable ();
            var image = args[1] == "--latest" ? latest (cancel, quiet) : Writer.Image.local (args[1], cancel, quiet);
            print ("%s %s\n", image.name, image.digest);
            round_trip (image);
        }
        print ("Passed release selection, drive guards, staging, cancellation, readback and corruption checks.\n");
        return 0;
    } catch (Error e) { printerr ("%s\n", e.message); return 1; }
}
