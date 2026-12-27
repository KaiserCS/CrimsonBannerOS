/* SPDX-License-Identifier: GPL-3.0-or-later */
#pragma once
#include <webkit/webkit-web-process-extension.h>

/* In each page's process: lets an extension's pages have its background's window (ext-windows.c). */
void online_ext_windows_follow (void);
