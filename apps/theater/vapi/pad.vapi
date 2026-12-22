// SPDX-License-Identifier: GPL-3.0-or-later
// src/pad.h, for the window in Vala.
[CCode (cheader_filename = "pad.h")]
namespace Theater {
	[Compact]
	[CCode (cname = "TheaterPadFile", free_function = "theater_pad_close")]
	public class PadFile {
		[CCode (cname = "theater_pad_open")]
		public static PadFile? open (string path);
		[CCode (cname = "theater_pad_fd")]
		public int fd ();
		[CCode (cname = "theater_pad_read")]
		public int read (out uint8 type, out int code, out int16 value);
	}
}
