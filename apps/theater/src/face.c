// SPDX-License-Identifier: GPL-3.0-or-later
// The marquee's typeface, Noto Sans ExtraCondensed Bold, for this program alone: Arch's noto-fonts has only the normal
// widths. From where it's installed, or the source tree when it's run from there. Without it the marquee is in the
// system's Noto Sans, wider.
#include <fontconfig/fontconfig.h>
#include <glib.h>

void theater_add_face(void);

void theater_add_face(void)
{
	static const char *const places[] = { INSTALLED_FACE, SOURCE_FACE };
	for (guint i = 0; i < G_N_ELEMENTS(places); i++)
		if (g_file_test(places[i], G_FILE_TEST_EXISTS) && FcConfigAppFontAddFile(NULL, (const FcChar8 *)places[i])) return;
}
