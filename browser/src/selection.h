/* SPDX-License-Identifier: GPL-3.0-or-later */
#pragma once
#include <webkit/webkit-web-process-extension.h>

/* In each page's process: gives the browser the words that are selected, with a right-click menu over them (selection.c). */
void online_selection_follow (WebKitWebPage *page);
