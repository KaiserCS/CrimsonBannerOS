/* SPDX-License-Identifier: GPL-3.0-or-later */
/* What Folio calls that Vala's own bindings for Poppler, Cairo and POSIX leave out. */
[CCode (cheader_filename = "cairo.h")]
namespace Attach {
	[CCode (cname = "cairo_surface_set_mime_data")]
	public Cairo.Status mime (Cairo.Surface s, string type, void* data, ulong length, GLib.DestroyNotify free, void* closure);
}
[CCode (cheader_filename = "sys/resource.h")]
namespace Limits {
	[CCode (cname = "struct rlimit", has_type_id = false)]
	public struct Limit { public ulong rlim_cur; public ulong rlim_max; }
	[CCode (cname = "RLIMIT_AS")]
	public const int MEMORY;
	[CCode (cname = "setrlimit")]
	public int set (int what, Limit most);
}
