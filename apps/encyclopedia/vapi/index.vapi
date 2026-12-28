// SPDX-License-Identifier: GPL-3.0-or-later
// src/index.cpp
namespace Encyclopedia {
    [Compact]
    [CCode (cname = "EncIndex", free_function = "enc_index_free", cheader_filename = "index.h")]
    public class Index {
        [CCode (cname = "enc_index_open")]
        public static Index? open (string file, int64 offset);
        [CCode (cname = "enc_index_find", array_length = false, array_null_terminated = true)]
        public string[] find (string words, int most);
        [CCode (cname = "enc_index_snippet")]
        public string snippet (string words, string text, int length);
    }
    [Compact]
    [CCode (cname = "EncIndexWriter", free_function = "enc_index_writer_free", cheader_filename = "index.h")]
    public class IndexWriter {
        [CCode (cname = "enc_index_writer_new")]
        public static IndexWriter? make (string folder, string language, bool with_texts);
        [CCode (cname = "enc_index_writer_add")]
        public bool add (string path, string title, string? text);
        [CCode (cname = "enc_index_writer_finish")]
        public bool finish (string file);
    }
}
