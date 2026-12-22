// SPDX-License-Identifier: GPL-3.0-or-later
#include "seckey.h"
#include <fido.h>
#include <fido/es256.h>
#include <fido/eddsa.h>
#include <string.h>

#define MAX_KEYS 16
#define LOOK_AGAIN_MS 250

/* Only the tests' build has these (test/fake-key.c); weak, so the browser people run has nothing here to switch on. */
extern const fido_dev_io_t *online_fake_key_io(void) __attribute__((weak));
extern int online_fake_keys(void) __attribute__((weak));          /* how many are plugged in */

gboolean online_key_is_fake(void) { return online_fake_key_io != NULL; }

struct _OnlineKeyJob {
	gint refs;
	/* what's asked: fixed before the thread starts */
	gboolean create;
	char *rp_id, *rp_name, *user_name, *user_display;
	guint8 client_hash[32];
	GBytes *user;
	GArray *algorithms;
	GPtrArray *credentials;
	OnlineKeyWish verify, keep;

	OnlineKeyFunc func;                   /* main thread only; NULL once freed */
	gpointer data;
	GDestroyNotify gone;

	GMutex lock;                          /* what follows is shared */
	GCond told;
	gboolean stop;
	fido_dev_t *dev;                      /* being used: to cancel what it's doing */
	char *pin;
	int picked;

	/* written by the thread before it says so */
	GPtrArray *accounts;
	const char *error;
	char *why;
	GBytes *id, *auth_data, *signature, *user_id, *public_key;
	int algorithm;
	gboolean kept;
	gint over;                            /* the thread is done with the key */
};

typedef struct { OnlineKeyJob *j; OnlineKeyStep step; int number; } Say;

static void wipe(char **s) { if (*s) { explicit_bzero(*s, strlen(*s)); g_free(*s); *s = NULL; } }

static void unref(OnlineKeyJob *j)
{
	if (!g_atomic_int_dec_and_test(&j->refs)) return;
	wipe(&j->pin);
	g_free(j->rp_id); g_free(j->rp_name); g_free(j->user_name); g_free(j->user_display); g_free(j->why);
	g_clear_pointer(&j->user, g_bytes_unref);
	g_clear_pointer(&j->id, g_bytes_unref);
	g_clear_pointer(&j->auth_data, g_bytes_unref);
	g_clear_pointer(&j->signature, g_bytes_unref);
	g_clear_pointer(&j->user_id, g_bytes_unref);
	g_clear_pointer(&j->public_key, g_bytes_unref);
	g_array_unref(j->algorithms);
	g_ptr_array_unref(j->credentials);
	g_ptr_array_unref(j->accounts);
	g_mutex_clear(&j->lock);
	g_cond_clear(&j->told);
	g_free(j);
}

static gboolean said(gpointer data)
{
	Say *s = data;
	if (s->j->func) s->j->func(s->step, s->number, s->j->data);
	unref(s->j);
	g_free(s);
	return G_SOURCE_REMOVE;
}

/* from the thread, to the main one */
static void say(OnlineKeyJob *j, OnlineKeyStep step, int number)
{
	Say *s = g_new(Say, 1);
	*s = (Say){ j, step, number };
	g_atomic_int_inc(&j->refs);
	g_idle_add(said, s);
}

static gboolean stopped(OnlineKeyJob *j)
{
	g_mutex_lock(&j->lock);
	gboolean s = j->stop;
	g_mutex_unlock(&j->lock);
	return s;
}

static gboolean fail(OnlineKeyJob *j, const char *error, const char *why)
{
	j->error = error;
	g_free(j->why);
	j->why = g_strdup(why);
	return FALSE;
}

// ── asking the person ──

/* The PIN, or NULL when it's called off. */
static char *ask_pin(OnlineKeyJob *j, OnlineKeyStep step, int number)
{
	say(j, step, number);
	g_mutex_lock(&j->lock);
	while (!j->stop && !j->pin) g_cond_wait(&j->told, &j->lock);
	char *pin = j->stop ? NULL : g_steal_pointer(&j->pin);
	g_mutex_unlock(&j->lock);
	return pin;
}

static int ask_account(OnlineKeyJob *j)
{
	say(j, ONLINE_KEY_ACCOUNT, (int)j->accounts->len);
	g_mutex_lock(&j->lock);
	while (!j->stop && j->picked < 0) g_cond_wait(&j->told, &j->lock);
	int n = j->stop ? -1 : j->picked;
	g_mutex_unlock(&j->lock);
	return n;
}

// ── finding the key ──

static fido_dev_t *open_path(const char *path)
{
	fido_dev_t *dev = fido_dev_new();
	if (!dev) return NULL;
	if (online_key_is_fake() && fido_dev_set_io_functions(dev, online_fake_key_io()) != FIDO_OK) { fido_dev_free(&dev); return NULL; }
	if (fido_dev_open(dev, path) != FIDO_OK) { fido_dev_free(&dev); return NULL; }
	return dev;
}

static void shut(fido_dev_t **dev) { if (*dev) { fido_dev_close(*dev); fido_dev_free(dev); } }

static GPtrArray *plugged_in(void)
{
	GPtrArray *paths = g_ptr_array_new_with_free_func(g_free);
	if (online_key_is_fake()) {
		for (int i = 0; i < online_fake_keys(); i++) g_ptr_array_add(paths, g_strdup_printf("fake:%d", i));
		return paths;
	}
	fido_dev_info_t *list = fido_dev_info_new(MAX_KEYS);
	size_t n = 0;
	if (list && fido_dev_info_manifest(list, MAX_KEYS, &n) == FIDO_OK)
		for (size_t i = 0; i < n; i++) g_ptr_array_add(paths, g_strdup(fido_dev_info_path(fido_dev_info_ptr(list, i))));
	fido_dev_info_free(&list, MAX_KEYS);
	return paths;
}

/* Several keys: the one that's touched. */
static fido_dev_t *touched(OnlineKeyJob *j, GPtrArray *paths)
{
	fido_dev_t *devs[MAX_KEYS] = { NULL }, *chosen = NULL;
	guint n = MIN(paths->len, MAX_KEYS), waiting = 0;
	for (guint i = 0; i < n; i++) {
		devs[i] = open_path(paths->pdata[i]);
		if (devs[i] && fido_dev_get_touch_begin(devs[i]) != FIDO_OK) shut(&devs[i]);
		if (devs[i]) waiting++;
	}
	if (waiting) say(j, ONLINE_KEY_CHOOSE, (int)waiting);
	while (waiting && !chosen && !stopped(j))
		for (guint i = 0; i < n && !chosen; i++) {
			int yes = 0;
			if (!devs[i]) continue;
			if (fido_dev_get_touch_status(devs[i], &yes, 100) != FIDO_OK) { shut(&devs[i]); waiting--; }
			else if (yes) { chosen = devs[i]; devs[i] = NULL; }
		}
	for (guint i = 0; i < n; i++) if (devs[i]) { fido_dev_cancel(devs[i]); shut(&devs[i]); }
	return chosen;
}

static fido_dev_t *find(OnlineKeyJob *j)
{
	gboolean told = FALSE;
	while (!stopped(j)) {
		GPtrArray *paths = plugged_in();
		fido_dev_t *dev = paths->len > 1 ? touched(j, paths) : paths->len == 1 ? open_path(paths->pdata[0]) : NULL;
		g_ptr_array_unref(paths);
		if (dev) return dev;
		if (!told) { say(j, ONLINE_KEY_INSERT, 0); told = TRUE; }
		g_mutex_lock(&j->lock);
		if (!j->stop) g_cond_wait_until(&j->told, &j->lock, g_get_monotonic_time() + LOOK_AGAIN_MS * 1000);
		g_mutex_unlock(&j->lock);
	}
	return NULL;
}

// ── the exchange ──

/* What went wrong, in words; the site is told no more than that it wasn't allowed. */
static gboolean refused(OnlineKeyJob *j, int r)
{
	switch (r) {
	case FIDO_ERR_CREDENTIAL_EXCLUDED: return fail(j, "InvalidStateError", "This key is already registered with this site.");
	case FIDO_ERR_NO_CREDENTIALS: return fail(j, "NotAllowedError", "This key isn't registered with this site.");
	case FIDO_ERR_PIN_AUTH_BLOCKED: return fail(j, "NotAllowedError", "Too many wrong PINs. Take the key out, put it back in and try again.");
	case FIDO_ERR_PIN_BLOCKED: return fail(j, "NotAllowedError", "The key's PIN is blocked after too many wrong ones. The key has to be reset, which erases what's on it.");
	case FIDO_ERR_UV_BLOCKED: return fail(j, "NotAllowedError", "The key didn't recognise you too many times.");
	case FIDO_ERR_UNSUPPORTED_ALGORITHM: return fail(j, "NotSupportedError", "This key can't make the kind of signature the site wants.");
	case FIDO_ERR_USER_ACTION_TIMEOUT: case FIDO_ERR_ACTION_TIMEOUT: case FIDO_ERR_TIMEOUT: return fail(j, "NotAllowedError", "The key wasn't touched in time.");
	case FIDO_ERR_TX: case FIDO_ERR_RX: return fail(j, "NotAllowedError", "The key stopped answering. Was it taken out?");
	case FIDO_ERR_KEY_STORE_FULL: return fail(j, "NotAllowedError", "There's no room left on this key.");
	default: {
		gchar *w = g_strdup_printf("The key refused (%s).", fido_strerr(r));
		fail(j, "NotAllowedError", w);
		g_free(w);
		return FALSE;
	}
	}
}

static gboolean pin_wanted(int r) { return r == FIDO_ERR_PIN_REQUIRED || r == FIDO_ERR_PIN_INVALID || r == FIDO_ERR_PIN_AUTH_INVALID || r == FIDO_ERR_UV_INVALID || r == FIDO_ERR_UV_BLOCKED; }

/* Does `go` until it works or fails for good, asking for the PIN when the key wants it. `pin` is kept for the caller, who
 * may have another go, and wipes it. */
static int with_pin(OnlineKeyJob *j, fido_dev_t *dev, gboolean first, char **pin, int (*go)(OnlineKeyJob *, fido_dev_t *, void *, const char *), void *what)
{
	int r, left = -1;
	for (gboolean ask = first && !*pin;; ask = TRUE) {
		if (ask) {
			wipe(pin);
			*pin = ask_pin(j, ONLINE_KEY_PIN, left);
			if (!*pin) return FIDO_ERR_KEEPALIVE_CANCEL;
		}
		if (stopped(j)) { r = FIDO_ERR_KEEPALIVE_CANCEL; break; }
		say(j, ONLINE_KEY_TOUCH, 0);
		r = go(j, dev, what, *pin);
		if (stopped(j) || !pin_wanted(r) || !fido_dev_has_pin(dev)) break;
		/* wrong: how many tries are left (the key blocks itself at none) */
		if (!*pin || fido_dev_get_retry_count(dev, &left) != FIDO_OK) left = -1;
	}
	return r;
}

static GBytes *copy(const unsigned char *p, size_t n) { return p && n ? g_bytes_new(p, n) : NULL; }

static size_t most_ids(fido_dev_t *dev, size_t *longest)
{
	size_t most = 0;
	*longest = 0;
	fido_cbor_info_t *info = fido_cbor_info_new();
	if (info && fido_dev_is_fido2(dev) && fido_dev_get_cbor_info(dev, info) == FIDO_OK) {
		most = fido_cbor_info_maxcredcntlst(info);
		*longest = fido_cbor_info_maxcredidlen(info);
	}
	fido_cbor_info_free(&info);
	return most ? most : 1;                 /* a key that doesn't say takes one at a time */
}

/* The site's list as this key can take it: all, when they fit, or else the one it knows, found without a touch. */
static GPtrArray *that_fit(OnlineKeyJob *j, fido_dev_t *dev)
{
	size_t longest, most = most_ids(dev, &longest);
	GPtrArray *fit = g_ptr_array_new();
	for (guint i = 0; i < j->credentials->len; i++)
		if (!longest || g_bytes_get_size(j->credentials->pdata[i]) <= longest) g_ptr_array_add(fit, j->credentials->pdata[i]);
	if (fit->len <= most || !fido_dev_is_fido2(dev)) return fit;
	GBytes *known = NULL;
	for (guint i = 0; i < fit->len && !known && !stopped(j); i++) {
		fido_assert_t *a = fido_assert_new();
		gsize n;
		const guint8 *p = g_bytes_get_data(fit->pdata[i], &n);
		if (a && fido_assert_set_rp(a, j->rp_id) == FIDO_OK && fido_assert_set_clientdata_hash(a, j->client_hash, 32) == FIDO_OK
		    && fido_assert_allow_cred(a, p, n) == FIDO_OK && fido_assert_set_up(a, FIDO_OPT_FALSE) == FIDO_OK
		    && fido_dev_get_assert(dev, a, NULL) == FIDO_OK) known = fit->pdata[i];
		fido_assert_free(&a);
	}
	if (!known) known = fit->pdata[0];          /* the key says no itself, after a touch, as with a short list */
	g_ptr_array_set_size(fit, 0);
	g_ptr_array_add(fit, known);
	return fit;
}

static int do_create(OnlineKeyJob *j, fido_dev_t *dev, void *what, const char *pin) { (void)j; return fido_dev_make_cred(dev, what, pin); }
static int do_get(OnlineKeyJob *j, fido_dev_t *dev, void *what, const char *pin) { (void)j; return fido_dev_get_assert(dev, what, pin); }

/* COSE's key as the web wants it: SubjectPublicKeyInfo. */
static GBytes *spki(int alg, const unsigned char *p, size_t n)
{
	static const guint8 p256[] = { 0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48,
		0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00, 0x04 };
	static const guint8 ed[] = { 0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00 };
	const guint8 *head = alg == COSE_ES256 ? p256 : ed;
	size_t hn = alg == COSE_ES256 ? sizeof p256 : sizeof ed;
	if (!p || n != (alg == COSE_ES256 ? 64u : 32u)) return NULL;
	GByteArray *a = g_byte_array_new();
	g_byte_array_append(a, head, (guint)hn);
	g_byte_array_append(a, p, (guint)n);
	return g_byte_array_free_to_bytes(a);
}

static gboolean create(OnlineKeyJob *j, fido_dev_t *dev, gboolean verify, gboolean pin)
{
	gboolean can_keep = FALSE;
	GArray *does = g_array_new(FALSE, FALSE, sizeof(int));        /* the signatures it makes, if it says */
	fido_cbor_info_t *info = fido_cbor_info_new();
	if (info && fido_dev_is_fido2(dev) && fido_dev_get_cbor_info(dev, info) == FIDO_OK) {
		char **names = fido_cbor_info_options_name_ptr(info);
		const bool *on = fido_cbor_info_options_value_ptr(info);
		for (size_t i = 0; i < fido_cbor_info_options_len(info); i++) if (!strcmp(names[i], "rk")) can_keep = on[i];
		for (size_t i = 0; i < fido_cbor_info_algorithm_count(info); i++) { int a = fido_cbor_info_algorithm_cose(info, i); g_array_append_val(does, a); }
	}
	fido_cbor_info_free(&info);
	if (j->keep == ONLINE_KEY_MUST && !can_keep) { g_array_unref(does); return fail(j, "ConstraintError", "This key can't store accounts, and the site needs one that can."); }
	/* only wished for: worth a place on the key when a PIN guards it */
	gboolean keep = j->keep == ONLINE_KEY_MUST || (j->keep == ONLINE_KEY_IF_CAN && can_keep && verify);

	GPtrArray *known = that_fit(j, dev);
	int r = FIDO_ERR_UNSUPPORTED_ALGORITHM;
	fido_cred_t *c = NULL;
	char *typed = NULL;
	for (guint i = 0; i < j->algorithms->len && r == FIDO_ERR_UNSUPPORTED_ALGORITHM; i++) {
		int alg = g_array_index(j->algorithms, int, i);
		gboolean can = !does->len;
		for (guint k = 0; k < does->len; k++) if (g_array_index(does, int, k) == alg) can = TRUE;
		if (!can || (alg != COSE_ES256 && alg != COSE_EDDSA)) continue;
		fido_cred_free(&c);
		c = fido_cred_new();
		gsize un;
		const guint8 *u = g_bytes_get_data(j->user, &un);
		if (!c || (r = fido_cred_set_type(c, alg)) != FIDO_OK || (r = fido_cred_set_clientdata_hash(c, j->client_hash, 32)) != FIDO_OK
		    || (r = fido_cred_set_rp(c, j->rp_id, j->rp_name)) != FIDO_OK
		    || (r = fido_cred_set_user(c, u, un, j->user_name, j->user_display, NULL)) != FIDO_OK) break;
		for (guint k = 0; k < known->len && r == FIDO_OK; k++) {
			gsize n;
			const guint8 *p = g_bytes_get_data(known->pdata[k], &n);
			r = fido_cred_exclude(c, p, n);
		}
		if (r == FIDO_OK && keep) r = fido_cred_set_rk(c, FIDO_OPT_TRUE);
		if (r == FIDO_OK && verify && !pin) r = fido_cred_set_uv(c, FIDO_OPT_TRUE);     /* its own fingerprint reader */
		if (r == FIDO_OK) r = with_pin(j, dev, verify && pin, &typed, do_create, c);
		j->algorithm = alg;
	}
	wipe(&typed);
	g_ptr_array_unref(known);
	g_array_unref(does);
	gboolean ok = r == FIDO_OK;
	if (!ok) refused(j, r);
	else {
		gsize n = fido_cred_authdata_raw_len(c);
		guint8 *a = g_memdup2(fido_cred_authdata_raw_ptr(c), n);
		/* 37 bytes in, sixteen say which model it is: the site isn't told, as it isn't told who vouches for it */
		if (n >= 53) memset(a + 37, 0, 16);
		j->auth_data = g_bytes_new_take(a, n);
		j->id = copy(fido_cred_id_ptr(c), fido_cred_id_len(c));
		j->public_key = spki(j->algorithm, fido_cred_pubkey_ptr(c), fido_cred_pubkey_len(c));
		j->kept = keep;
		if (!j->id || n < 53 || !j->public_key) ok = fail(j, "NotAllowedError", "The key's answer made no sense.");
		else if (j->verify == ONLINE_KEY_MUST && !(fido_cred_flags(c) & 4)) ok = fail(j, "NotAllowedError", "The key didn't check who you are.");
	}
	fido_cred_free(&c);
	return ok;
}

static gboolean sign_in(OnlineKeyJob *j, fido_dev_t *dev, gboolean verify, gboolean pin)
{
	fido_assert_t *a = fido_assert_new();
	int r = a ? fido_assert_set_rp(a, j->rp_id) : FIDO_ERR_INTERNAL;
	if (r == FIDO_OK) r = fido_assert_set_clientdata_hash(a, j->client_hash, 32);
	GPtrArray *known = that_fit(j, dev);
	for (guint k = 0; k < known->len && r == FIDO_OK; k++) {
		gsize n;
		const guint8 *p = g_bytes_get_data(known->pdata[k], &n);
		r = fido_assert_allow_cred(a, p, n);
	}
	/* a list with nothing this key could hold isn't the same as no list */
	if (r == FIDO_OK && j->credentials->len && !known->len) r = FIDO_ERR_NO_CREDENTIALS;
	g_ptr_array_unref(known);
	if (r == FIDO_OK && verify && !pin) r = fido_assert_set_uv(a, FIDO_OPT_TRUE);
	char *typed = NULL;
	if (r == FIDO_OK) r = with_pin(j, dev, verify && pin, &typed, do_get, a);
	wipe(&typed);
	gboolean ok = r == FIDO_OK && fido_assert_count(a) > 0;
	if (!ok) refused(j, r == FIDO_OK ? FIDO_ERR_NO_CREDENTIALS : r);
	size_t n = ok ? fido_assert_count(a) : 0, which = 0;
	if (n > 1) {
		for (size_t i = 0; i < n; i++) {
			const char *name = fido_assert_user_name(a, i), *display = fido_assert_user_display_name(a, i);
			const char *best = name && *name ? name : display;
			g_ptr_array_add(j->accounts, best && *best ? g_utf8_make_valid(best, -1) : g_strdup_printf("Account %zu", i + 1));
		}
		int p = ask_account(j);
		if (p < 0 || (size_t)p >= n) ok = fail(j, "NotAllowedError", "No account was chosen.");
		else which = (size_t)p;
	}
	if (ok) {
		j->id = copy(fido_assert_id_ptr(a, which), fido_assert_id_len(a, which));
		j->auth_data = copy(fido_assert_authdata_raw_ptr(a, which), fido_assert_authdata_raw_len(a, which));
		j->signature = copy(fido_assert_sig_ptr(a, which), fido_assert_sig_len(a, which));
		j->user_id = copy(fido_assert_user_id_ptr(a, which), fido_assert_user_id_len(a, which));
		/* with a list of one, a key may leave out which it used */
		if (!j->id && j->credentials->len == 1) j->id = g_bytes_ref(j->credentials->pdata[0]);
		if (!j->id || !j->auth_data || !j->signature) ok = fail(j, "NotAllowedError", "The key's answer made no sense.");
		else if (j->verify == ONLINE_KEY_MUST && !(fido_assert_flags(a, which) & 4)) ok = fail(j, "NotAllowedError", "The key didn't check who you are.");
	}
	fido_assert_free(&a);
	return ok;
}

/* The site needs a PIN and the key has none yet. */
static gboolean give_pin(OnlineKeyJob *j, fido_dev_t *dev)
{
	int least = 4;
	fido_cbor_info_t *info = fido_cbor_info_new();
	if (info && fido_dev_get_cbor_info(dev, info) == FIDO_OK && fido_cbor_info_minpinlen(info) > 4) least = (int)fido_cbor_info_minpinlen(info);
	fido_cbor_info_free(&info);
	char *pin = ask_pin(j, ONLINE_KEY_NEW_PIN, least);
	if (!pin) return FALSE;
	say(j, ONLINE_KEY_WORKING, 0);
	int r = fido_dev_set_pin(dev, pin, NULL);
	wipe(&pin);
	if (r == FIDO_ERR_PIN_POLICY_VIOLATION) return fail(j, "NotAllowedError", "The key didn't take that PIN.");
	return r == FIDO_OK ? TRUE : refused(j, r);
}

static gpointer work(gpointer data)
{
	OnlineKeyJob *j = data;
	fido_init(0);
	gboolean ok = FALSE;
	fido_dev_t *dev = find(j);
	if (dev) {
		g_mutex_lock(&j->lock);
		j->dev = dev;
		g_mutex_unlock(&j->lock);
		say(j, ONLINE_KEY_WORKING, 0);
		gboolean pin = fido_dev_has_pin(dev), own = fido_dev_has_uv(dev), ready = TRUE;
		if (j->verify == ONLINE_KEY_MUST && !pin && !own) {
			if (!fido_dev_supports_pin(dev)) ready = fail(j, "ConstraintError", "The site needs a key with a PIN, and this one can't have one.");
			else if (give_pin(j, dev)) {
				/* opened again: what it can do is only read then */
				g_mutex_lock(&j->lock);
				j->dev = NULL;
				g_mutex_unlock(&j->lock);
				shut(&dev);
				pin = TRUE;
				dev = find(j);
				g_mutex_lock(&j->lock);
				j->dev = dev;
				g_mutex_unlock(&j->lock);
				ready = dev != NULL;
			} else ready = FALSE;
		}
		gboolean verify = j->verify == ONLINE_KEY_MUST || (j->verify == ONLINE_KEY_IF_CAN && (pin || own))
			|| (j->create && j->keep == ONLINE_KEY_MUST && (pin || own));
		if (ready && !stopped(j)) ok = j->create ? create(j, dev, verify, pin && !own) : sign_in(j, dev, verify, pin && !own);
		g_mutex_lock(&j->lock);
		j->dev = NULL;
		g_mutex_unlock(&j->lock);
		shut(&dev);
	}
	g_atomic_int_set(&j->over, 1);
	if (!ok && !j->error) fail(j, "NotAllowedError", "It didn't work.");
	say(j, ok ? ONLINE_KEY_DONE : ONLINE_KEY_FAILED, 0);
	unref(j);
	return NULL;
}

// ── from the main thread ──

OnlineKeyJob *online_key_job_new(gboolean create, const char *rp_id, const guint8 *client_hash, gsize client_hash_len)
{
	g_return_val_if_fail(client_hash_len == 32, NULL);
	OnlineKeyJob *j = g_new0(OnlineKeyJob, 1);
	j->refs = 1;
	j->create = create;
	j->rp_id = g_strdup(rp_id);
	memcpy(j->client_hash, client_hash, 32);
	j->algorithms = g_array_new(FALSE, FALSE, sizeof(int));
	j->credentials = g_ptr_array_new_with_free_func((GDestroyNotify)g_bytes_unref);
	j->accounts = g_ptr_array_new_with_free_func(g_free);
	j->picked = -1;
	g_mutex_init(&j->lock);
	g_cond_init(&j->told);
	return j;
}

/* The key stops blinking, and the thread closes it when that comes back. Said again until it does: one that comes just
 * before the key is asked something is lost. */
static gboolean cancel(gpointer data)
{
	OnlineKeyJob *j = data;
	g_mutex_lock(&j->lock);
	if (j->dev) fido_dev_cancel(j->dev);
	g_mutex_unlock(&j->lock);
	if (!g_atomic_int_get(&j->over)) return G_SOURCE_CONTINUE;
	unref(j);
	return G_SOURCE_REMOVE;
}

void online_key_job_free(OnlineKeyJob *j)
{
	if (!j) return;
	g_mutex_lock(&j->lock);
	j->stop = TRUE;
	g_cond_broadcast(&j->told);
	g_mutex_unlock(&j->lock);
	if (j->func) {
		g_atomic_int_inc(&j->refs);
		if (cancel(j)) g_timeout_add(200, cancel, j);
	}
	j->func = NULL;
	if (j->gone) j->gone(j->data);
	j->gone = NULL;
	unref(j);
}

void online_key_job_set_user(OnlineKeyJob *j, const guint8 *id, gsize id_len, const char *name, const char *display, const char *rp_name)
{
	j->user = g_bytes_new(id, id_len);
	j->user_name = g_strdup(name);
	j->user_display = g_strdup(display);
	j->rp_name = g_strdup(rp_name);
}
void online_key_job_add_algorithm(OnlineKeyJob *j, int cose) { g_array_append_val(j->algorithms, cose); }
void online_key_job_add_credential(OnlineKeyJob *j, const guint8 *id, gsize id_len) { g_ptr_array_add(j->credentials, g_bytes_new(id, id_len)); }
void online_key_job_set_wishes(OnlineKeyJob *j, OnlineKeyWish verify, OnlineKeyWish keep) { j->verify = verify; j->keep = keep; }

void online_key_job_start(OnlineKeyJob *j, OnlineKeyFunc func, gpointer data, GDestroyNotify gone)
{
	j->func = func;
	j->data = data;
	j->gone = gone;
	g_atomic_int_inc(&j->refs);
	g_thread_unref(g_thread_new("security-key", work, j));
}

void online_key_job_answer(OnlineKeyJob *j, const char *pin)
{
	g_mutex_lock(&j->lock);
	wipe(&j->pin);
	j->pin = g_strdup(pin);
	g_cond_broadcast(&j->told);
	g_mutex_unlock(&j->lock);
}

void online_key_job_pick(OnlineKeyJob *j, int account)
{
	g_mutex_lock(&j->lock);
	j->picked = account;
	g_cond_broadcast(&j->told);
	g_mutex_unlock(&j->lock);
}

const char *online_key_job_account(OnlineKeyJob *j, int n) { return n >= 0 && (guint)n < j->accounts->len ? j->accounts->pdata[n] : NULL; }
const char *online_key_job_error(OnlineKeyJob *j) { return j->error; }
const char *online_key_job_why(OnlineKeyJob *j) { return j->why; }
static GBytes *given(GBytes *b) { return b ? g_bytes_ref(b) : NULL; }
GBytes *online_key_job_credential_id(OnlineKeyJob *j) { return given(j->id); }
GBytes *online_key_job_auth_data(OnlineKeyJob *j) { return given(j->auth_data); }
GBytes *online_key_job_signature(OnlineKeyJob *j) { return given(j->signature); }
GBytes *online_key_job_user_id(OnlineKeyJob *j) { return given(j->user_id); }
GBytes *online_key_job_public_key(OnlineKeyJob *j) { return given(j->public_key); }
int online_key_job_algorithm(OnlineKeyJob *j) { return j->algorithm; }
gboolean online_key_job_kept(OnlineKeyJob *j) { return j->kept; }
