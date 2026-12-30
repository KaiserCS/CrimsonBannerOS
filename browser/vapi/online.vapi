// SPDX-License-Identifier: GPL-3.0-or-later
// The parts of Crimson Online kept in C (src/*.h), for the window in Vala.
[CCode (lower_case_cprefix = "online_")]
namespace Online {
	[Compact]
	[CCode (cname = "OnlineLink", free_function = "online_link_free", cheader_filename = "store.h")]
	public class Link {
		public string title;
		public string url;
	}

	[Compact]
	[CCode (cname = "const OnlineSettings", free_function = "", cheader_filename = "store.h")]
	public class Choices {
		public unowned string search_engine;
		public bool show_bookmarks_bar;
		public bool block_trackers;
		public bool restore_session;
		public bool save_history;
		public bool cover_pictures;
		public bool keep_bookmarks;
		public bool keep_videos;
		public bool save_passwords;
		public bool save_addresses;
		public bool check_hub;
		public bool fold_tabs;
		public bool peek_tabs;
		public bool tabs_on_top;
		public unowned string? blocked_sites;
		[CCode (array_length = false, array_null_terminated = true)]
		public unowned string[]? allow_sites;
	}

	[Compact]
	[CCode (cname = "OnlineStore", cprefix = "online_store_", lower_case_cprefix = "online_store_", free_function = "online_store_free", cheader_filename = "store.h")]
	public class Store {
		public Store (string path);
		public unowned string path ();
		public bool refresh ();
		public unowned Choices settings ();
		public unowned string search_template ();
		[CCode (array_length = false, array_null_terminated = true)]
		public static unowned string[] engines ();
		public void set_engine (string name);
		public void set_flag (string setting, bool on);
		public void set_site_blocking (string host, bool block);
		public bool site_blocking (string host);
		public GLib.GenericArray<unowned Link> bookmarks ();
		public bool is_bookmarked (string url);
		public bool toggle_bookmark (string url, string? title);
		public uint add_bookmarks ([CCode (array_length = false)] string[] urls, string[] titles);
		public GLib.GenericArray<unowned Link> pins ();
		public bool is_pinned (string url);
		public bool toggle_pin (string url, string? title);
		public bool name_saved (string url, string? title);
		public GLib.GenericArray<unowned Link> history (uint max);
		public void record_visit (string url, string? title, bool any_scheme);
		public void update_title (string? url, string title);
		public void forget_visit (string url);
		public void clear_history ();
		public void flush ();
		[CCode (array_length = false, array_null_terminated = true)]
		public string[] session ();
		public void set_session ([CCode (array_length = false, array_null_terminated = true)] string[] urls);
		public double zoom (string host);
		public void set_zoom (string host, double zoom);
		public int permission (string host, string permission);
		public void set_permission (string host, string permission, bool allow);
		[CCode (array_length = false, array_null_terminated = true)]
		public string[] refused (string permission);
	}

	[CCode (cname = "OnlineFiltersReady", cheader_filename = "filters.h")]
	public delegate void FiltersReady ();

	// one for the whole run, as in C: never freed
	[Compact]
	[CCode (cname = "OnlineFilters", cprefix = "online_filters_", lower_case_cprefix = "online_filters_", free_function = "", cheader_filename = "filters.h")]
	public class Filters {
		public Filters (string cache_dir);
		public void follow (WebKit.UserContentManager ucm);
		public void use_only (string filters);
		public void set_aside (WebKit.UserContentManager ucm, bool aside);
		public void apply (bool enabled, [CCode (array_length = false, array_null_terminated = true)] string[]? allow_sites, FiltersReady? ready);
		public void update (bool force);
	}

	namespace Keys {
		[CCode (cname = "OnlineKeyStep", cprefix = "ONLINE_KEY_", cheader_filename = "seckey.h", has_type_id = false)]
		public enum Step { INSERT, CHOOSE, WORKING, PIN, NEW_PIN, TOUCH, ACCOUNT, DONE, FAILED }
		[CCode (cname = "OnlineKeyWish", cprefix = "ONLINE_KEY_", cheader_filename = "seckey.h", has_type_id = false)]
		public enum Wish { NO, IF_CAN, MUST }
		[CCode (cname = "OnlineKeyFunc", cheader_filename = "seckey.h")]
		public delegate void Told (Step step, int number);
		[CCode (cname = "online_key_is_fake", cheader_filename = "seckey.h")]
		public bool is_fake ();

		// a passkey kept on this computer
		[CCode (lower_case_cprefix = "online_soft_key_", cheader_filename = "softkey.h")]
		namespace Soft {
			[CCode (cname = "online_soft_key_new")]
			public GLib.Bytes? make ();
			[CCode (cname = "online_soft_key_public")]
			public GLib.Bytes? public_half (GLib.Bytes key);
			public GLib.Bytes? sign (GLib.Bytes key, [CCode (array_length_type = "gsize")] uint8[] data);
			public bool verify (GLib.Bytes pub, [CCode (array_length_type = "gsize")] uint8[] data, [CCode (array_length_type = "gsize")] uint8[] sig);
			[CCode (cname = "getentropy", cheader_filename = "unistd.h")]
			public int random (void* to, size_t n);
		}

		// a member's key, from Messenger
		[CCode (lower_case_cprefix = "online_member_key_", cheader_filename = "softkey.h")]
		namespace Member {
			[CCode (cname = "online_member_key_public")]
			public GLib.Bytes? public_half ([CCode (array_length_type = "gsize")] uint8[] secret);
			public GLib.Bytes? sign ([CCode (array_length_type = "gsize")] uint8[] secret, [CCode (array_length_type = "gsize")] uint8[] data);
			public bool verify ([CCode (array_length_type = "gsize")] uint8[] pub, [CCode (array_length_type = "gsize")] uint8[] data, [CCode (array_length_type = "gsize")] uint8[] sig);
		}

		// the tests' pretend key: only when is_fake ()
		[CCode (lower_case_cprefix = "online_fake_key_", cheader_filename = "fake-key.h")]
		namespace Fake {
			public void reset ();
			public void count (int n);
			[CCode (cname = "online_fake_key_touch")]
			public void wait_for_touch (bool wait);
			public void press (int which);
			public void pin (string? pin);
			public bool blinking ();
			public int asked ();
			public int held ();
		}

		[Compact]
		[CCode (cname = "OnlineKeyJob", cprefix = "online_key_job_", lower_case_cprefix = "online_key_job_", free_function = "online_key_job_free", cheader_filename = "seckey.h")]
		public class Job {
			public Job (bool create, string rp_id, [CCode (array_length_type = "gsize")] uint8[] client_hash);
			public void set_user ([CCode (array_length_type = "gsize")] uint8[] id, string name, string display, string rp_name);
			public void add_algorithm (int cose);
			public void add_credential ([CCode (array_length_type = "gsize")] uint8[] id);
			public void set_wishes (Wish verify, Wish keep);
			public void start (owned Told told);
			public void answer (string pin);
			public void pick (int account);
			public unowned string? account (int account);
			public unowned string? error ();
			public unowned string? why ();
			public GLib.Bytes? credential_id ();
			public GLib.Bytes? auth_data ();
			public GLib.Bytes? signature ();
			public GLib.Bytes? user_id ();
			public GLib.Bytes? public_key ();
			public int algorithm ();
			public bool kept ();
		}
	}

	[CCode (cname = "adblock_to_webkit", cheader_filename = "adblock.h")]
	public string filters_to_webkit (string filters, [CCode (array_length = false, array_null_terminated = true)] string[]? allow_sites, bool cosmetic, void* stats);

	[CCode (cheader_filename = "util.h")]
	public string? url_from_input (string? text, string search_template);
	[CCode (cheader_filename = "util.h")]
	public string? search_url (string? text, string search_template);
	[CCode (cheader_filename = "util.h")]
	public string host (string? url);
	[CCode (cheader_filename = "util.h")]
	public bool site_blocked (string? blocked_sites, string url);
	[CCode (cheader_filename = "util.h")]
	public string unique_path (string dir, string? name);
	[CCode (cheader_filename = "util.h")]
	public string menu_label (string? title, string? url, uint max);
	[CCode (cheader_filename = "util.h")]
	public string html_escape (string? text);

	[CCode (cname = "REDSTAR_VERSION", cheader_filename = "version.h")]
	public const string VERSION;

	// What Vala's own WebKitGTK binding is missing, named here so that a later one that has them doesn't clash.
	// (its MediaError.LOAD comes out in C as a name WebKit doesn't have)
	[CCode (cname = "WEBKIT_MEDIA_ERROR_WILL_HANDLE_LOAD", cheader_filename = "webkit/webkit.h")]
	public const int MEDIA_ERROR_WILL_HANDLE_LOAD;

	[CCode (cname = "WebKitClipboardPermissionRequest", cheader_filename = "webkit/webkit.h", type_id = "webkit_clipboard_permission_request_get_type ()")]
	public class ClipboardPermissionRequest : GLib.Object, WebKit.PermissionRequest {
		[CCode (has_construct_function = false)]
		protected ClipboardPermissionRequest ();
	}
}
