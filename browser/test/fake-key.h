// SPDX-License-Identifier: GPL-3.0-or-later
// A pretend security key for the tests: it answers libfido2 as one on USB would (CTAP 2.0 over HID, with a PIN), makes
// real signatures, and is touched when the test says so. Nothing here is in the browser people run: there these are
// weak, missing, and never called (online_key_is_fake).
#pragma once
#include <glib.h>

#define MISSING __attribute__((weak))

typedef enum { FAKE_TOUCH_NOW, FAKE_TOUCH_WAIT } FakeTouch;

void online_fake_key_reset(void) MISSING;                   /* one key, plugged in, new, no PIN, touched at once */
void online_fake_key_count(int n) MISSING;                  /* how many are plugged in (0 to 3) */
void online_fake_key_touch(FakeTouch how) MISSING;
void online_fake_key_press(int which) MISSING;              /* touch that one, once, while it waits */
void online_fake_key_pin(const char *pin) MISSING;          /* it has this one; NULL: none */
void online_fake_key_can_keep(gboolean on) MISSING;         /* store accounts on itself */
gboolean online_fake_key_blinking(void) MISSING;            /* waiting to be touched */
int online_fake_key_asked(void) MISSING;                    /* times it was asked to register or sign in */
int online_fake_key_held(void) MISSING;                     /* accounts on the first key */
