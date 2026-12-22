// SPDX-License-Identifier: GPL-3.0-or-later
// The security key's part of Crimson Online (src/seckey.c) against the pretend key: what comes back is checked with
// libfido2's own verifier, as a site would.
#include "../src/seckey.h"
#include "fake-key.h"
#include <fido.h>
#include <fido/es256.h>
#include <string.h>

typedef struct {
	GMainLoop *loop;
	OnlineKeyJob *job;
	const char *pins[6];                /* given in turn; NULL: called off */
	int asked, left[6], least, pick, accounts;
	int plug_in, press;                 /* when it says to; the key pressed while it blinks, -1: none */
	gboolean hang_up;                   /* when it wants a touch */
	GString *steps;
	OnlineKeyStep end;
} Person;

static const guint8 HASH[32] = "the client data's hash, 32 bytes";

static gboolean press(gpointer p) { online_fake_key_press(((Person *)p)->press); return G_SOURCE_CONTINUE; }
static gboolean quit(gpointer p) { g_main_loop_quit(p); return G_SOURCE_REMOVE; }

static void step(OnlineKeyStep s, int number, gpointer data)
{
	Person *p = data;
	g_string_append_c(p->steps, "iCwpntaDF"[s]);
	switch (s) {
	case ONLINE_KEY_INSERT: online_fake_key_count(p->plug_in); break;
	case ONLINE_KEY_NEW_PIN: p->least = number;
		/* fall through */
	case ONLINE_KEY_PIN: {
		if (p->asked < 6) p->left[p->asked] = s == ONLINE_KEY_PIN ? number : 0;
		const char *pin = p->asked < 6 ? p->pins[p->asked] : NULL;
		p->asked++;
		if (pin) online_key_job_answer(p->job, pin);
		else { online_key_job_free(p->job); p->job = NULL; p->end = ONLINE_KEY_FAILED; g_main_loop_quit(p->loop); }
		break;
	}
	case ONLINE_KEY_CHOOSE: case ONLINE_KEY_TOUCH:
		if (p->hang_up) { online_key_job_free(p->job); p->job = NULL; g_timeout_add(500, quit, p->loop); }
		break;
	case ONLINE_KEY_ACCOUNT: p->accounts = number; online_key_job_pick(p->job, p->pick); break;
	case ONLINE_KEY_DONE: case ONLINE_KEY_FAILED: p->end = s; g_main_loop_quit(p->loop); break;
	default: break;
	}
}

static Person person(void) { Person p = { .press = -1, .end = ONLINE_KEY_WORKING, .steps = g_string_new(NULL) }; return p; }

static gboolean play(Person *p, OnlineKeyJob *j)
{
	p->job = j;
	p->loop = g_main_loop_new(NULL, FALSE);
	guint finger = p->press >= 0 ? g_timeout_add(30, press, p) : 0;
	guint late = g_timeout_add_seconds(15, quit, p->loop);
	online_key_job_start(j, step, p, NULL);
	g_main_loop_run(p->loop);
	if (g_main_context_find_source_by_id(NULL, late)) g_source_remove(late);
	if (finger) g_source_remove(finger);
	g_main_loop_unref(p->loop);
	return p->end == ONLINE_KEY_DONE;
}
static void done(Person *p) { online_key_job_free(p->job); g_string_free(p->steps, TRUE); }

static OnlineKeyJob *registering(const char *rp, const char *name, OnlineKeyWish verify, OnlineKeyWish keep)
{
	OnlineKeyJob *j = online_key_job_new(TRUE, rp, HASH, 32);
	online_key_job_set_user(j, (const guint8 *)name, strlen(name), name, name, "A Site");
	online_key_job_add_algorithm(j, -8);            /* the key can't: the next is used */
	online_key_job_add_algorithm(j, -7);
	online_key_job_set_wishes(j, verify, keep);
	return j;
}
static OnlineKeyJob *signing(const char *rp, OnlineKeyWish verify)
{
	OnlineKeyJob *j = online_key_job_new(FALSE, rp, HASH, 32);
	online_key_job_set_wishes(j, verify, ONLINE_KEY_NO);
	return j;
}
static void allow(OnlineKeyJob *j, GBytes *id) { gsize n; const guint8 *p = g_bytes_get_data(id, &n); online_key_job_add_credential(j, p, n); }

/* Registers and gives back its id and public key (64 bytes). */
static GBytes *registered(const char *rp, const char *name, OnlineKeyWish verify, OnlineKeyWish keep, const char *pin, guint8 key[64])
{
	Person p = person();
	p.pins[0] = pin;
	g_assert_true(play(&p, registering(rp, name, verify, keep)));
	GBytes *id = online_key_job_credential_id(p.job), *pub = online_key_job_public_key(p.job);
	g_assert_cmpuint(g_bytes_get_size(pub), ==, 91);
	if (key) memcpy(key, (const guint8 *)g_bytes_get_data(pub, NULL) + 27, 64);
	g_bytes_unref(pub);
	done(&p);
	return id;
}

static gboolean genuine(OnlineKeyJob *j, const char *rp, const guint8 key[64], gboolean verified)
{
	GBytes *auth = online_key_job_auth_data(j), *sig = online_key_job_signature(j);
	fido_assert_t *a = fido_assert_new();
	es256_pk_t *pk = es256_pk_new();
	es256_pk_from_ptr(pk, key, 64);
	fido_assert_set_rp(a, rp);
	fido_assert_set_clientdata_hash(a, HASH, 32);
	fido_assert_set_count(a, 1);
	fido_assert_set_authdata_raw(a, 0, g_bytes_get_data(auth, NULL), g_bytes_get_size(auth));
	fido_assert_set_sig(a, 0, g_bytes_get_data(sig, NULL), g_bytes_get_size(sig));
	fido_assert_set_up(a, FIDO_OPT_TRUE);
	if (verified) fido_assert_set_uv(a, FIDO_OPT_TRUE);
	gboolean ok = fido_assert_verify(a, 0, COSE_ES256, pk) == FIDO_OK;
	es256_pk_free(&pk);
	fido_assert_free(&a);
	g_bytes_unref(auth);
	g_bytes_unref(sig);
	return ok;
}

static void test_register(void)
{
	online_fake_key_reset();
	Person p = person();
	g_assert_true(play(&p, registering("a.example", "ana", ONLINE_KEY_IF_CAN, ONLINE_KEY_IF_CAN)));
	g_assert_cmpstr(p.steps->str, ==, "wttD");              /* the first kind of signature refused, and no PIN asked of a key with none */
	g_assert_cmpint(online_key_job_algorithm(p.job), ==, -7);
	g_assert_false(online_key_job_kept(p.job));             /* nothing guards it, so nothing's left on it */
	GBytes *auth = online_key_job_auth_data(p.job);
	const guint8 *a = g_bytes_get_data(auth, NULL);
	guint8 none[16] = { 0 };
	g_assert_cmpmem(a + 37, 16, none, 16);                  /* which model of key it is isn't told */
	g_assert_cmpint(a[32], ==, 0x41);
	g_bytes_unref(auth);
	done(&p);
}

static void test_sign_in(void)
{
	online_fake_key_reset();
	guint8 key[64], other[64];
	GBytes *id = registered("a.example", "ana", ONLINE_KEY_IF_CAN, ONLINE_KEY_NO, NULL, key);
	g_bytes_unref(registered("a.example", "bo", ONLINE_KEY_IF_CAN, ONLINE_KEY_NO, NULL, other));
	Person p = person();
	OnlineKeyJob *j = signing("a.example", ONLINE_KEY_IF_CAN);
	allow(j, id);
	g_assert_true(play(&p, j));
	g_assert_true(genuine(j, "a.example", key, FALSE));
	g_assert_false(genuine(j, "a.example", other, FALSE));
	g_assert_false(genuine(j, "b.example", key, FALSE));
	GBytes *got = online_key_job_credential_id(j);
	g_assert_true(g_bytes_equal(got, id));
	g_bytes_unref(got);
	g_assert_null(online_key_job_user_id(j));
	done(&p);
	/* a site is never answered with another's */
	p = person();
	j = signing("b.example", ONLINE_KEY_IF_CAN);
	allow(j, id);
	g_assert_false(play(&p, j));
	g_assert_cmpstr(online_key_job_error(j), ==, "NotAllowedError");
	g_assert_nonnull(strstr(online_key_job_why(j), "isn't registered"));
	done(&p);
	g_bytes_unref(id);
}

static void test_long_list(void)
{
	online_fake_key_reset();
	guint8 key[64];
	GBytes *id = registered("a.example", "ana", ONLINE_KEY_NO, ONLINE_KEY_NO, NULL, key);
	guint8 stray[80] = { 7 };
	Person p = person();
	OnlineKeyJob *j = signing("a.example", ONLINE_KEY_NO);
	for (int i = 0; i < 5; i++) { stray[1] = (guint8)i; online_key_job_add_credential(j, stray, i ? 32 : 80); }     /* one longer than it takes */
	allow(j, id);
	g_assert_true(play(&p, j));
	g_assert_true(genuine(j, "a.example", key, FALSE));
	done(&p);
	/* only ones it can't hold: that's not "any will do" */
	g_bytes_unref(registered("a.example", "kept", ONLINE_KEY_NO, ONLINE_KEY_MUST, NULL, NULL));
	p = person();
	j = signing("a.example", ONLINE_KEY_NO);
	online_key_job_add_credential(j, stray, 80);
	g_assert_false(play(&p, j));
	done(&p);
	/* registering again, found in a long list */
	p = person();
	j = registering("a.example", "ana", ONLINE_KEY_NO, ONLINE_KEY_NO);
	for (int i = 0; i < 5; i++) { stray[1] = (guint8)i; online_key_job_add_credential(j, stray, 32); }
	allow(j, id);
	g_assert_false(play(&p, j));
	g_assert_cmpstr(online_key_job_error(j), ==, "InvalidStateError");
	done(&p);
	g_bytes_unref(id);
}

static void test_pin(void)
{
	online_fake_key_reset();
	online_fake_key_pin("2580");
	guint8 key[64];
	GBytes *id = registered("a.example", "ana", ONLINE_KEY_MUST, ONLINE_KEY_NO, "2580", key);
	Person p = person();
	p.pins[0] = "1111"; p.pins[1] = "2580";
	OnlineKeyJob *j = signing("a.example", ONLINE_KEY_MUST);
	allow(j, id);
	g_assert_true(play(&p, j));
	g_assert_cmpint(p.left[0], ==, -1);
	g_assert_cmpint(p.left[1], ==, 7);
	g_assert_true(genuine(j, "a.example", key, TRUE));
	done(&p);
	/* registering on a key with a PIN needs it, even when the site doesn't */
	p = person();
	p.pins[0] = "2580";
	g_assert_true(play(&p, registering("a.example", "cy", ONLINE_KEY_NO, ONLINE_KEY_NO)));
	done(&p);
	/* three wrong: it stops until it's plugged in again */
	p = person();
	p.pins[0] = p.pins[1] = p.pins[2] = p.pins[3] = "1111";
	j = signing("a.example", ONLINE_KEY_MUST);
	allow(j, id);
	g_assert_false(play(&p, j));
	g_assert_cmpint(p.asked, ==, 3);
	g_assert_nonnull(strstr(online_key_job_why(j), "Take the key out"));
	done(&p);
	g_bytes_unref(id);
}

static void test_new_pin(void)
{
	online_fake_key_reset();
	Person p = person();
	p.pins[0] = "2580"; p.pins[1] = "2580";
	g_assert_true(play(&p, registering("a.example", "ana", ONLINE_KEY_MUST, ONLINE_KEY_NO)));
	g_assert_cmpint(p.least, ==, 4);
	g_assert_true(g_str_has_prefix(p.steps->str, "wnw"));
	done(&p);
}

static void test_accounts(void)
{
	online_fake_key_reset();
	online_fake_key_pin("2580");
	guint8 ana[64], bo[64];
	g_bytes_unref(registered("a.example", "ana", ONLINE_KEY_MUST, ONLINE_KEY_MUST, "2580", ana));
	g_bytes_unref(registered("a.example", "bo", ONLINE_KEY_MUST, ONLINE_KEY_IF_CAN, "2580", bo));
	g_bytes_unref(registered("b.example", "elsewhere", ONLINE_KEY_MUST, ONLINE_KEY_MUST, "2580", NULL));
	Person p = person();
	p.pins[0] = "2580";
	p.pick = 1;
	OnlineKeyJob *j = signing("a.example", ONLINE_KEY_MUST);
	g_assert_true(play(&p, j));
	g_assert_cmpint(p.accounts, ==, 2);
	g_assert_cmpstr(online_key_job_account(j, 0), ==, "ana");
	g_assert_cmpstr(online_key_job_account(j, 1), ==, "bo");
	g_assert_true(genuine(j, "a.example", bo, TRUE));
	GBytes *who = online_key_job_user_id(j);
	g_assert_cmpmem(g_bytes_get_data(who, NULL), g_bytes_get_size(who), "bo", 2);
	g_bytes_unref(who);
	done(&p);
	online_fake_key_can_keep(FALSE);
	p = person();
	g_assert_false(play(&p, registering("a.example", "di", ONLINE_KEY_MUST, ONLINE_KEY_MUST)));
	g_assert_cmpstr(online_key_job_error(p.job), ==, "ConstraintError");
	done(&p);
}

static void test_plugging(void)
{
	online_fake_key_reset();
	online_fake_key_count(0);
	Person p = person();
	p.plug_in = 1;
	g_assert_true(play(&p, registering("a.example", "ana", ONLINE_KEY_NO, ONLINE_KEY_NO)));
	g_assert_true(g_str_has_prefix(p.steps->str, "iw"));
	done(&p);
	/* two: the touched one */
	online_fake_key_reset();
	online_fake_key_count(2);
	online_fake_key_touch(FAKE_TOUCH_WAIT);
	p = person();
	p.press = 1;
	g_assert_true(play(&p, registering("a.example", "ana", ONLINE_KEY_NO, ONLINE_KEY_NO)));
	g_assert_true(g_str_has_prefix(p.steps->str, "Cw"));
	g_assert_cmpint(online_fake_key_held(), ==, 0);         /* so not the first */
	done(&p);
}

static void test_called_off(void)
{
	online_fake_key_reset();
	online_fake_key_touch(FAKE_TOUCH_WAIT);
	Person p = person();
	p.hang_up = TRUE;
	g_assert_false(play(&p, registering("a.example", "ana", ONLINE_KEY_NO, ONLINE_KEY_NO)));
	g_assert_false(online_fake_key_blinking());
	g_assert_cmpint(online_fake_key_held(), ==, 0);
	g_assert_cmpint(p.end, ==, ONLINE_KEY_WORKING);         /* and nothing more was said */
	done(&p);
}

int main(int argc, char **argv)
{
	g_test_init(&argc, &argv, NULL);
	g_assert_true(online_key_is_fake());
	g_test_add_func("/seckey/register", test_register);
	g_test_add_func("/seckey/sign-in", test_sign_in);
	g_test_add_func("/seckey/long-list", test_long_list);
	g_test_add_func("/seckey/pin", test_pin);
	g_test_add_func("/seckey/new-pin", test_new_pin);
	g_test_add_func("/seckey/accounts", test_accounts);
	g_test_add_func("/seckey/plugging", test_plugging);
	g_test_add_func("/seckey/called-off", test_called_off);
	return g_test_run();
}
