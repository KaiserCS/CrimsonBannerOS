// SPDX-License-Identifier: GPL-3.0-or-later
// test/maker.cpp
[CCode (cname = "enc_make_index", cheader_filename = "maker.h")]
public bool make_index (string folder, string file, [CCode (array_length = false)] string[] paths, [CCode (array_length = false)] string[] titles,
    [CCode (array_length = false)] string[]? texts, int n);
