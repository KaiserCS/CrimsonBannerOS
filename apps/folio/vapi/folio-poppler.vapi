/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Checking signatures (Poppler 21.12), which Vala's poppler-glib.vapi doesn't have yet. */
[CCode (cheader_filename = "poppler.h", cname = "PopplerSignatureInfo", cprefix = "poppler_signature_info_", free_function = "poppler_signature_info_free", has_type_id = false)]
[Compact]
public class SignatureInfo {
	[CCode (cname = "poppler_form_field_signature_validate_sync")]
	public static SignatureInfo? check (Poppler.FormField field, int flags, GLib.Cancellable? stop) throws GLib.Error;
	public int get_signature_status ();
	public unowned string? get_signer_name ();
	public unowned GLib.DateTime? get_local_signing_time ();
}
