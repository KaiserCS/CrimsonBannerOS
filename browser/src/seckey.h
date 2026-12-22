// SPDX-License-Identifier: GPL-3.0-or-later
// A security key on USB, through libfido2: registering with a site and signing in to it. The key is spoken to on a
// thread of its own, and everything said back arrives on the main one. What a site may ask is decided elsewhere
// (passkeys.vala): here `rp_id` is taken as already checked.
#pragma once
#include <glib.h>

typedef struct _OnlineKeyJob OnlineKeyJob;

/* What the person has to do now, or how it ended (the last two, once). */
typedef enum {
	ONLINE_KEY_INSERT,     /* plug one in */
	ONLINE_KEY_CHOOSE,     /* several: touch the one to use */
	ONLINE_KEY_WORKING,
	ONLINE_KEY_PIN,        /* online_key_job_answer; number: tries left after a wrong one, or -1 the first time */
	ONLINE_KEY_NEW_PIN,    /* the key has none and the site needs one: online_key_job_answer; number: the fewest characters */
	ONLINE_KEY_TOUCH,
	ONLINE_KEY_ACCOUNT,    /* several accounts: online_key_job_pick; number: how many (online_key_job_account) */
	ONLINE_KEY_DONE,
	ONLINE_KEY_FAILED,     /* online_key_job_error, online_key_job_why */
} OnlineKeyStep;

typedef enum { ONLINE_KEY_NO, ONLINE_KEY_IF_CAN, ONLINE_KEY_MUST } OnlineKeyWish;

typedef void (*OnlineKeyFunc)(OnlineKeyStep step, int number, gpointer data);

/* create: register, else sign in. client_hash: SHA-256 of the client data, 32 bytes. */
OnlineKeyJob *online_key_job_new(gboolean create, const char *rp_id, const guint8 *client_hash, gsize client_hash_len);
/* Stops it if it's going, and says nothing more. */
void online_key_job_free(OnlineKeyJob *j);

/* Registering: whose account, and the signature kinds the site takes (COSE numbers, in its order). */
void online_key_job_set_user(OnlineKeyJob *j, const guint8 *id, gsize id_len, const char *name, const char *display, const char *rp_name);
void online_key_job_add_algorithm(OnlineKeyJob *j, int cose);
/* The site's list: keys already registered (create), or the ones it knows (sign in; none means any on the key). */
void online_key_job_add_credential(OnlineKeyJob *j, const guint8 *id, gsize id_len);
/* verify: a PIN or fingerprint; keep: the account stored on the key itself. */
void online_key_job_set_wishes(OnlineKeyJob *j, OnlineKeyWish verify, OnlineKeyWish keep);

void online_key_job_start(OnlineKeyJob *j, OnlineKeyFunc func, gpointer data, GDestroyNotify gone);
void online_key_job_answer(OnlineKeyJob *j, const char *pin);
void online_key_job_pick(OnlineKeyJob *j, int account);

/* After ACCOUNT. */
const char *online_key_job_account(OnlineKeyJob *j, int account);
/* After FAILED: the web's name for it, and words for the person. */
const char *online_key_job_error(OnlineKeyJob *j);
const char *online_key_job_why(OnlineKeyJob *j);
/* After DONE; NULL when there's none. auth_data is as the key made it, except that a new registration doesn't say which
 * model of key it is. */
GBytes *online_key_job_credential_id(OnlineKeyJob *j);
GBytes *online_key_job_auth_data(OnlineKeyJob *j);
GBytes *online_key_job_signature(OnlineKeyJob *j);        /* sign in */
GBytes *online_key_job_user_id(OnlineKeyJob *j);          /* sign in, when the account is stored on the key */
GBytes *online_key_job_public_key(OnlineKeyJob *j);       /* create: SubjectPublicKeyInfo */
int online_key_job_algorithm(OnlineKeyJob *j);            /* create */
gboolean online_key_job_kept(OnlineKeyJob *j);            /* create: stored on the key */

/* A pretend key is linked in: the tests' build only (test/fake-key.c). */
gboolean online_key_is_fake(void);
