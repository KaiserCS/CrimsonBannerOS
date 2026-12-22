// SPDX-License-Identifier: GPL-3.0-or-later
// The kernel's joystick interface (/dev/input/js0…): which button and axis is which, and its reports.
#pragma once
#include <glib.h>

typedef struct {
	int fd;
	guint16 buttons[512];   /* each button's code, BTN_SOUTH and so on */
	guint8 axes[64];        /* each axis's, ABS_X and so on */
	int n_buttons, n_axes;
} TheaterPadFile;

/* Opens a pad; NULL when it can't be read or isn't one. */
TheaterPadFile *theater_pad_open(const char *path);
void theater_pad_close(TheaterPadFile *p);
int theater_pad_fd(TheaterPadFile *p);
/* The next report waiting: 1, 0 when there's none, -1 when the pad has gone. */
int theater_pad_read(TheaterPadFile *p, guint8 *type, int *code, gint16 *value);
