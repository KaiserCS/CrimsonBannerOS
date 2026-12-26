/* SPDX-License-Identifier: GPL-3.0-or-later */
/* The Xapian indexes inside a ZIM file, for the Vala side (vapi/index.vapi). Nothing here throws. */
#pragma once
#include <glib.h>

G_BEGIN_DECLS

typedef struct EncIndex EncIndex;

/* The index that begins <offset> bytes into the file, or NULL when it can't be read. */
EncIndex *enc_index_open(const char *file, gint64 offset);
void enc_index_free(EncIndex *index);
/* The paths of the entries that hold every word (the last one may be unfinished), the best first. */
char **enc_index_find(EncIndex *index, const char *words, int most);
/* The part of <text> where those words are, marked with \x01 and \x02. */
char *enc_index_snippet(EncIndex *index, const char *words, const char *text, int length);

G_END_DECLS
