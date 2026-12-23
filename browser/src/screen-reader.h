/* SPDX-License-Identifier: GPL-3.0-or-later */
#pragma once
#include <glib.h>

/* In each page's process: keeps a screen reader's questions from ending it (screen-reader.c). */
void online_screen_reader_guard(void);

/* The word, sentence, line or paragraph of `text` that's at `offset` (both counted in characters), for text with things in it. */
char *online_text_piece(const char *text, int offset, gboolean word, int *start, int *end);
/* Whether every character is one of the first 256. WebKit counts those without a table. */
gboolean online_text_plain(const char *text);
