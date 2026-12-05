// SPDX-License-Identifier: GPL-3.0-or-later
// The few calls of libspelling (GNOME, LGPL-2.1-or-later) Writer uses: its checker, on Enchant's dictionaries.
[CCode (cheader_filename = "libspelling.h")]
namespace Spelling {
    [CCode (cname = "spelling_init")]
    public static void init ();

    [CCode (type_id = "spelling_checker_get_type ()")]
    public class Checker : GLib.Object {
        [CCode (cname = "spelling_checker_get_default")]
        public static unowned Checker get_default ();
        public bool check_word (string word, ssize_t word_len);
        [CCode (array_length = false, array_null_terminated = true)]
        public string[] list_corrections (string word);
        public void add_word (string word);
        public void ignore_word (string word);
        public unowned string? get_language ();
        public void set_language (string language);
    }
}
