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

/* Writing one, as Kiwix's are, in a folder of its own until it's finished. with_texts: of the words in the articles too, and not
   only of the names. NULL or FALSE when it couldn't be done. */
typedef struct EncIndexWriter EncIndexWriter;
EncIndexWriter *enc_index_writer_new(const char *folder, const char *language, gboolean with_texts);
void enc_index_writer_free(EncIndexWriter *writer);
gboolean enc_index_writer_add(EncIndexWriter *writer, const char *path, const char *title, const char *text);
/* Puts it all into one file. */
gboolean enc_index_writer_finish(EncIndexWriter *writer, const char *file);

G_END_DECLS
