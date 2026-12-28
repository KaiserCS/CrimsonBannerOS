// SPDX-License-Identifier: GPL-3.0-or-later
// The part of zstd's streaming decompression that zim.vala uses, and the compression zimwriter.vala does.
[CCode (cheader_filename = "zstd.h")]
namespace Zstd {
    [CCode (cname = "ZSTD_inBuffer", has_type_id = false, destroy_function = "")]
    public struct InBuffer { [CCode (cname = "src")] public void* data; public size_t size; public size_t pos; }
    [CCode (cname = "ZSTD_outBuffer", has_type_id = false, destroy_function = "")]
    public struct OutBuffer { [CCode (cname = "dst")] public void* data; public size_t size; public size_t pos; }
    [Compact]
    [CCode (cname = "ZSTD_DStream", free_function = "ZSTD_freeDStream")]
    public class Decompressor {
        [CCode (cname = "ZSTD_createDStream")]
        public Decompressor ();
        [CCode (cname = "ZSTD_decompressStream")]
        public size_t run (ref OutBuffer output, ref InBuffer input);
    }
    [CCode (cname = "ZSTD_isError")]
    public bool is_error (size_t code);
    [CCode (cname = "ZSTD_compressBound")]
    public size_t bound (size_t size);
    [CCode (cname = "ZSTD_compress")]
    public size_t compress (void* dst, size_t capacity, void* src, size_t size, int level);
    [CCode (cname = "ZSTD_decompress")]
    public size_t decompress (void* dst, size_t capacity, void* src, size_t size);
}
