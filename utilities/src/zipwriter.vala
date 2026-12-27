// SPDX-License-Identifier: GPL-3.0-or-later
// ZIP output for Unpack and the office document formats.
namespace Utility {

/// A plain zip writer: OpenDocument wants its first entry, the mimetype, stored and with no extra fields, so that
/// its type is in the file's first bytes (libarchive adds fields of its own). Deflate through GLib's zlib.
public class WZip {
    private DataOutputStream out;
    private int64 at;
    private ByteArray central = new ByteArray ();
    private int count;
    private string path;
    private uint16 dos_time;
    private uint16 dos_date;
    private static uint32[]? table;

    public WZip (string path) throws Error {
        this.path = path;
        FileUtils.remove (path);
        var f = File.new_for_path (path).create (FileCreateFlags.REPLACE_DESTINATION);
        out = new DataOutputStream (f);
        out.byte_order = DataStreamByteOrder.LITTLE_ENDIAN;
        var now = new DateTime.now_local ();
        dos_time = (uint16) ((now.get_hour () << 11) | (now.get_minute () << 5) | (now.get_second () / 2));
        dos_date = (uint16) (((now.get_year () - 1980) << 9) | (now.get_month () << 5) | now.get_day_of_month ());
    }

    public static uint32 crc32 (uint8[] data) {
        if (table == null) {
            table = new uint32[256];
            for (uint32 n = 0; n < 256; n++) {
                uint32 c = n;
                for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? ((uint32) 0xEDB88320) ^ (c >> 1) : c >> 1;
                table[n] = c;
            }
        }
        uint32 crc = (uint32) 0xFFFFFFFF;
        foreach (var b in data) crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8);
        return crc ^ (uint32) 0xFFFFFFFF;
    }

    private static void le16 (ByteArray a, uint v) { a.append ({ (uint8) (v & 0xFF), (uint8) ((v >> 8) & 0xFF) }); }
    private static void le32 (ByteArray a, uint32 v) { a.append ({ (uint8) (v & 0xFF), (uint8) ((v >> 8) & 0xFF), (uint8) ((v >> 16) & 0xFF), (uint8) ((v >> 24) & 0xFF) }); }

    public void add (string name, uint8[] data, bool store = false) throws Error {
        uint32 crc = crc32 (data);
        uint8[] body = data;
        Bytes? packed = null;
        if (!store) {
            var mem = new MemoryOutputStream.resizable ();
            var conv = new ConverterOutputStream (mem, new ZlibCompressor (ZlibCompressorFormat.RAW, 6));
            size_t written;
            conv.write_all (data, out written);
            conv.close ();
            packed = mem.steal_as_bytes ();
            body = packed.get_data ();
        }
        uint16 method = store ? 0 : 8;
        var head = new ByteArray ();
        le32 (head, 0x04034b50);
        le16 (head, 20); le16 (head, 0x0800); le16 (head, method); le16 (head, dos_time); le16 (head, dos_date);
        le32 (head, crc); le32 (head, (uint32) body.length); le32 (head, (uint32) data.length);
        le16 (head, name.length); le16 (head, 0);
        head.append (name.data);
        out.write_all (head.data, null);
        out.write_all (body, null);
        var c = central;
        le32 (c, 0x02014b50);
        le16 (c, 20); le16 (c, 20); le16 (c, 0x0800); le16 (c, method); le16 (c, dos_time); le16 (c, dos_date);
        le32 (c, crc); le32 (c, (uint32) body.length); le32 (c, (uint32) data.length);
        le16 (c, name.length); le16 (c, 0); le16 (c, 0); le16 (c, 0); le16 (c, 0); le32 (c, (uint32) 0x81A40000); le32 (c, (uint32) at);
        c.append (name.data);
        at += head.len + body.length;
        count++;
    }

    public void close () throws Error {
        out.write_all (central.data, null);
        var end = new ByteArray ();
        le32 (end, 0x06054b50);
        le16 (end, 0); le16 (end, 0); le16 (end, count); le16 (end, count);
        le32 (end, central.len); le32 (end, (uint32) at);
        le16 (end, 0);
        out.write_all (end.data, null);
        out.close ();
    }
}

}
