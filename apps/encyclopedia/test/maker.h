/* SPDX-License-Identifier: GPL-3.0-or-later */
#pragma once
#include <glib.h>
G_BEGIN_DECLS
/* Writes a Xapian index of n entries into one file, as Kiwix's are. texts: NULL for an index of titles. */
gboolean enc_make_index(const char *folder, const char *file, char **paths, char **titles, char **texts, int n);
G_END_DECLS
