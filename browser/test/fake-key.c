// SPDX-License-Identifier: GPL-3.0-or-later
#include "fake-key.h"
#include <cbor.h>
#include <fido.h>
#include <openssl/ec.h>
#include <openssl/ecdsa.h>
#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <openssl/obj_mac.h>
#include <openssl/rand.h>
#include <string.h>

/* OpenSSL's older calls say what they do in a line or two, and this is a test */
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"

#define REPORT 64
#define KEYS 3
#define LIST_MAX 2                  /* few, so a longer list has to be gone through */
#define ID_LEN 32
enum { OK = 0, INVALID_CBOR = 0x12, EXCLUDED = 0x19, BAD_ALG = 0x26, CANCELLED = 0x2d, NO_CREDS = 0x2e, PIN_INVALID = 0x31,
	PIN_BLOCKED = 0x32, PIN_AUTH_INVALID = 0x33, PIN_AUTH_BLOCKED = 0x34, PIN_NOT_SET = 0x35, PIN_REQUIRED = 0x36, POLICY = 0x37 };

typedef struct {
	guint8 id[ID_LEN], rp[32];
	EC_KEY *key;
	gboolean kept;
	GBytes *user;
	char *name, *display;
} Account;

typedef struct {
	int number;
	GPtrArray *accounts;
	char *pin;
	int tries, wrong_running;
	guint32 count;
	EC_KEY *agree;
	guint8 token[32];

	GQueue *out;                /* reports to be read */
	GByteArray *in;             /* a message arriving */
	gsize want;
	guint8 cmd;
	gboolean waiting, pressed, cancelled;       /* for a touch */
	GPtrArray *found;           /* sign in: the accounts that match, and what was asked */
	guint next;
	guint8 hash[32], rp[32], flags;
} Key;

static GMutex lock;
static GCond told;
static Key keys[KEYS];
static int plugged = 1, asked;
static FakeTouch touch;
static gboolean can_keep = TRUE, by_hand;
static const guint8 AAGUID[16] = "pretend-key-16b";

// ── what the test does ──

static void forget(gpointer p)
{
	Account *a = p;
	EC_KEY_free(a->key);
	g_bytes_unref(a->user);
	g_free(a->name); g_free(a->display); g_free(a);
}

static void hold(void) { g_mutex_lock(&lock); }
static void let_go(void) { g_cond_broadcast(&told); g_mutex_unlock(&lock); }

void online_fake_key_reset(void)
{
	hold();
	for (int i = 0; i < KEYS; i++) {
		Key *k = &keys[i];
		if (k->accounts) g_ptr_array_unref(k->accounts);
		k->accounts = g_ptr_array_new_with_free_func(forget);
		g_clear_pointer(&k->pin, g_free);
		k->number = i;
		k->tries = 8;
		k->wrong_running = 0;
	}
	plugged = 1; asked = 0; touch = FAKE_TOUCH_NOW; can_keep = TRUE;
	let_go();
}
void online_fake_key_count(int n) { hold(); plugged = n; let_go(); }
void online_fake_key_touch(FakeTouch how) { hold(); touch = how; let_go(); }
void online_fake_key_press(int which) { hold(); if (keys[which].waiting) keys[which].pressed = TRUE; let_go(); }
void online_fake_key_pin(const char *pin) { hold(); for (int i = 0; i < KEYS; i++) { g_free(keys[i].pin); keys[i].pin = g_strdup(pin); keys[i].tries = 8; } let_go(); }
void online_fake_key_can_keep(gboolean on) { hold(); can_keep = on; let_go(); }
gboolean online_fake_key_blinking(void) { hold(); gboolean b = FALSE; for (int i = 0; i < KEYS; i++) b |= keys[i].waiting; let_go(); return b; }
int online_fake_key_asked(void) { hold(); int n = asked; let_go(); return n; }
int online_fake_key_held(void) { hold(); int n = (int)keys[0].accounts->len; let_go(); return n; }

// ── CBOR, the little it needs ──

static void head(GByteArray *b, int major, guint n)
{
	guint8 h[3] = { (guint8)(major << 5), 0, 0 };
	if (n < 24) { h[0] |= (guint8)n; g_byte_array_append(b, h, 1); }
	else if (n < 256) { h[0] |= 24; h[1] = (guint8)n; g_byte_array_append(b, h, 2); }
	else { h[0] |= 25; h[1] = (guint8)(n >> 8); h[2] = (guint8)n; g_byte_array_append(b, h, 3); }
}
static void number(GByteArray *b, int n) { if (n < 0) head(b, 1, (guint)(-1 - n)); else head(b, 0, (guint)n); }
static void bytes(GByteArray *b, const void *p, gsize n) { head(b, 2, (guint)n); g_byte_array_append(b, p, (guint)n); }
static void text(GByteArray *b, const char *s) { head(b, 3, (guint)strlen(s)); g_byte_array_append(b, (const guint8 *)s, (guint)strlen(s)); }
static void yes(GByteArray *b, gboolean on) { guint8 v = on ? 0xf5 : 0xf4; g_byte_array_append(b, &v, 1); }

static cbor_item_t *at(cbor_item_t *map, int n, const char *name)
{
	if (!map || !cbor_isa_map(map)) return NULL;
	for (size_t i = 0; i < cbor_map_size(map); i++) {
		cbor_item_t *k = cbor_map_handle(map)[i].key;
		if (name ? cbor_isa_string(k) && cbor_string_length(k) == strlen(name) && !memcmp(cbor_string_handle(k), name, strlen(name))
			: cbor_isa_uint(k) && (int)cbor_get_int(k) == n) return cbor_map_handle(map)[i].value;
	}
	return NULL;
}
static gboolean set(cbor_item_t *i, gboolean otherwise) { return i ? cbor_get_bool(i) : otherwise; }
static char *string(cbor_item_t *i) { return i && cbor_isa_string(i) ? g_strndup((char *)cbor_string_handle(i), cbor_string_length(i)) : g_strdup(""); }

// ── signatures and the PIN ──

static void point(EC_KEY *key, guint8 xy[64])
{
	guint8 raw[65];
	EC_POINT_point2oct(EC_KEY_get0_group(key), EC_KEY_get0_public_key(key), POINT_CONVERSION_UNCOMPRESSED, raw, 65, NULL);
	memcpy(xy, raw + 1, 64);
}
static EC_KEY *new_key(void) { EC_KEY *k = EC_KEY_new_by_curve_name(NID_X9_62_prime256v1); EC_KEY_generate_key(k); return k; }
static void cose(GByteArray *b, EC_KEY *key, int alg)
{
	guint8 xy[64];
	point(key, xy);
	head(b, 5, 5);
	number(b, 1); number(b, 2);
	number(b, 3); number(b, alg);
	number(b, -1); number(b, 1);
	number(b, -2); bytes(b, xy, 32);
	number(b, -3); bytes(b, xy + 32, 32);
}
static void sign(GByteArray *b, EC_KEY *key, GByteArray *auth, const guint8 hash[32])
{
	guint8 d[32], sig[80];
	unsigned n = sizeof sig;
	EVP_MD_CTX *c = EVP_MD_CTX_new();
	EVP_DigestInit_ex(c, EVP_sha256(), NULL);
	EVP_DigestUpdate(c, auth->data, auth->len);
	EVP_DigestUpdate(c, hash, 32);
	EVP_DigestFinal_ex(c, d, NULL);
	EVP_MD_CTX_free(c);
	ECDSA_sign(0, d, 32, sig, &n, key);
	bytes(b, sig, n);
}
static void sha(const void *p, gsize n, guint8 out[32]) { EVP_Digest(p, n, out, NULL, EVP_sha256(), NULL); }
static gboolean aes(gboolean enc, const guint8 key[32], const guint8 *in, int n, guint8 *out)
{
	guint8 iv[16] = { 0 };
	int a = 0, b = 0;
	EVP_CIPHER_CTX *c = EVP_CIPHER_CTX_new();
	EVP_CipherInit_ex(c, EVP_aes_256_cbc(), NULL, key, iv, enc);
	EVP_CIPHER_CTX_set_padding(c, 0);
	gboolean ok = EVP_CipherUpdate(c, out, &a, in, n) && EVP_CipherFinal_ex(c, out + a, &b);
	EVP_CIPHER_CTX_free(c);
	return ok;
}
static gboolean mac_is(const guint8 *key, const guint8 *m, gsize n, cbor_item_t *mac)
{
	guint8 d[32];
	HMAC(EVP_sha256(), key, 32, m, n, d, NULL);
	return mac && cbor_isa_bytestring(mac) && cbor_bytestring_length(mac) == 16 && !memcmp(d, cbor_bytestring_handle(mac), 16);
}
static gboolean shared(Key *k, cbor_item_t *theirs, guint8 out[32])
{
	cbor_item_t *x = NULL, *y = NULL;
	if (!theirs || !k->agree) return FALSE;
	for (size_t i = 0; i < cbor_map_size(theirs); i++) {
		struct cbor_pair p = cbor_map_handle(theirs)[i];
		if (cbor_isa_negint(p.key) && cbor_get_int(p.key) == 1) x = p.value;
		if (cbor_isa_negint(p.key) && cbor_get_int(p.key) == 2) y = p.value;
	}
	if (!x || !y) return FALSE;
	guint8 raw[65] = { 4 }, z[32];
	memcpy(raw + 1, cbor_bytestring_handle(x), 32);
	memcpy(raw + 33, cbor_bytestring_handle(y), 32);
	const EC_GROUP *g = EC_KEY_get0_group(k->agree);
	EC_POINT *p = EC_POINT_new(g);
	gboolean ok = EC_POINT_oct2point(g, p, raw, 65, NULL) && ECDH_compute_key(z, 32, p, k->agree, NULL) == 32;
	EC_POINT_free(p);
	sha(z, 32, out);
	return ok;
}

// ── the commands ──

static guint8 get_info(Key *k, GByteArray *b)
{
	head(b, 5, 7);
	number(b, 1); head(b, 4, 1); text(b, "FIDO_2_0");
	number(b, 3); bytes(b, AAGUID, 16);
	number(b, 4); head(b, 5, 3);
	text(b, "rk"); yes(b, can_keep);
	text(b, "up"); yes(b, TRUE);
	text(b, "clientPin"); yes(b, k->pin != NULL);
	number(b, 5); number(b, 1200);
	number(b, 6); head(b, 4, 1); number(b, 1);
	number(b, 7); number(b, LIST_MAX);
	number(b, 8); number(b, 64);
	return OK;
}

static guint8 client_pin(Key *k, cbor_item_t *m, GByteArray *b)
{
	guint8 s[32], plain[64], d[32];
	switch (cbor_get_int(at(m, 2, NULL))) {
	case 1:
		head(b, 5, 1); number(b, 3); number(b, k->tries);
		return OK;
	case 2:
		if (!k->agree) k->agree = new_key();
		head(b, 5, 1); number(b, 1); cose(b, k->agree, -25);
		return OK;
	case 3: {
		cbor_item_t *e = at(m, 5, NULL);
		if (k->pin || !shared(k, at(m, 3, NULL), s) || !e || cbor_bytestring_length(e) != 64
		    || !mac_is(s, cbor_bytestring_handle(e), 64, at(m, 4, NULL))) return PIN_AUTH_INVALID;
		aes(FALSE, s, cbor_bytestring_handle(e), 64, plain);
		if (strnlen((char *)plain, 64) < 4) return POLICY;
		k->pin = g_strndup((char *)plain, 64);
		k->tries = 8;
		return OK;
	}
	case 5: {
		cbor_item_t *e = at(m, 6, NULL);
		if (!k->pin) return PIN_NOT_SET;
		if (!k->tries) return PIN_BLOCKED;
		if (k->wrong_running >= 3) return PIN_AUTH_BLOCKED;
		if (!shared(k, at(m, 3, NULL), s) || !e || cbor_bytestring_length(e) != 16) return PIN_AUTH_INVALID;
		aes(FALSE, s, cbor_bytestring_handle(e), 16, plain);
		sha(k->pin, strlen(k->pin), d);
		k->tries--;
		if (memcmp(plain, d, 16)) {
			EC_KEY_free(k->agree);
			k->agree = new_key();
			k->wrong_running++;
			return !k->tries ? PIN_BLOCKED : k->wrong_running >= 3 ? PIN_AUTH_BLOCKED : PIN_INVALID;
		}
		k->tries = 8;
		k->wrong_running = 0;
		RAND_bytes(k->token, 32);
		aes(TRUE, s, k->token, 32, plain);
		head(b, 5, 1); number(b, 2); bytes(b, plain, 32);
		return OK;
	}
	}
	return INVALID_CBOR;
}

static GByteArray *auth_data(Key *k, const guint8 rp[32], guint8 flags)
{
	GByteArray *a = g_byte_array_new();
	guint32 n = ++k->count;
	n = GUINT32_TO_BE(n);
	g_byte_array_append(a, rp, 32);
	g_byte_array_append(a, &flags, 1);
	g_byte_array_append(a, (guint8 *)&n, 4);
	return a;
}

static Account *known(Key *k, cbor_item_t *entry, const guint8 rp[32])
{
	cbor_item_t *id = at(entry, 0, "id");
	for (guint i = 0; i < k->accounts->len; i++) {
		Account *a = k->accounts->pdata[i];
		if (id && cbor_bytestring_length(id) == ID_LEN && !memcmp(cbor_bytestring_handle(id), a->id, ID_LEN) && !memcmp(a->rp, rp, 32)) return a;
	}
	return NULL;
}

/* Until it's touched. Called with the lock held; the test, or a cancel, wakes it. */
static gboolean wait_touch(Key *k)
{
	k->waiting = TRUE;
	if (by_hand) g_cond_wait_until(&told, &lock, g_get_monotonic_time() + 4 * G_TIME_SPAN_SECOND);
	while (!k->cancelled && !k->pressed && touch == FAKE_TOUCH_WAIT) g_cond_wait(&told, &lock);
	gboolean ok = !k->cancelled;
	k->waiting = k->pressed = FALSE;
	return ok;
}

static guint8 make_cred(Key *k, cbor_item_t *m, GByteArray *b)
{
	cbor_item_t *hash = at(m, 1, NULL), *rp = at(m, 2, NULL), *user = at(m, 3, NULL), *algs = at(m, 4, NULL), *no = at(m, 5, NULL), *opt = at(m, 7, NULL), *mac = at(m, 8, NULL);
	guint8 rph[32], flags = 0x41;
	/* an empty proof of the PIN: only to be chosen among several */
	if (mac && !cbor_bytestring_length(mac)) return !wait_touch(k) ? CANCELLED : k->pin ? PIN_INVALID : PIN_NOT_SET;
	asked++;
	char *name = string(at(rp, 0, "id"));
	sha(name, strlen(name), rph);
	g_free(name);
	if (no) {
		if (cbor_array_size(no) > LIST_MAX) return 0x15;
		for (size_t i = 0; i < cbor_array_size(no); i++) if (known(k, cbor_array_handle(no)[i], rph)) return wait_touch(k) ? EXCLUDED : CANCELLED;
	}
	gboolean es = FALSE;
	for (size_t i = 0; i < cbor_array_size(algs); i++) {
		cbor_item_t *a = at(cbor_array_handle(algs)[i], 0, "alg");
		es |= a && cbor_isa_negint(a) && cbor_get_int(a) == 6;
	}
	if (!es) return BAD_ALG;
	if (k->pin && !mac) return PIN_REQUIRED;
	if (mac) { if (!mac_is(k->token, cbor_bytestring_handle(hash), 32, mac)) return PIN_AUTH_INVALID; flags |= 4; }
	gboolean keep = set(at(opt, 0, "rk"), FALSE);
	if (keep && !can_keep) return 0x2b;
	if (!wait_touch(k)) return CANCELLED;

	Account *a = g_new0(Account, 1);
	RAND_bytes(a->id, ID_LEN);
	memcpy(a->rp, rph, 32);
	a->key = new_key();
	a->kept = keep;
	cbor_item_t *uid = at(user, 0, "id");
	a->user = g_bytes_new(cbor_bytestring_handle(uid), cbor_bytestring_length(uid));
	a->name = string(at(user, 0, "name"));
	a->display = string(at(user, 0, "displayName"));
	g_ptr_array_add(k->accounts, a);

	GByteArray *auth = auth_data(k, rph, flags);
	guint8 n[2] = { 0, ID_LEN };
	g_byte_array_append(auth, AAGUID, 16);
	g_byte_array_append(auth, n, 2);
	g_byte_array_append(auth, a->id, ID_LEN);
	cose(auth, a->key, -7);
	head(b, 5, 3);
	number(b, 1); text(b, "packed");
	number(b, 2); bytes(b, auth->data, auth->len);
	number(b, 3); head(b, 5, 2);
	text(b, "alg"); number(b, -7);
	text(b, "sig"); sign(b, a->key, auth, cbor_bytestring_handle(hash));
	g_byte_array_unref(auth);
	return OK;
}

static guint8 one_answer(Key *k, GByteArray *b, gboolean first)
{
	if (!k->found || k->next >= k->found->len) return 0x30;
	Account *a = k->found->pdata[k->next++];
	gboolean many = first && k->found->len > 1;
	GByteArray *auth = auth_data(k, k->rp, k->flags);
	head(b, 5, 3 + (a->kept ? 1 : 0) + (many ? 1 : 0));
	number(b, 1); head(b, 5, 2); text(b, "id"); bytes(b, a->id, ID_LEN); text(b, "type"); text(b, "public-key");
	number(b, 2); bytes(b, auth->data, auth->len);
	number(b, 3); sign(b, a->key, auth, k->hash);
	if (a->kept) {
		gboolean names = (k->flags & 4) && k->found->len > 1;       /* only told once it knows who's asking */
		number(b, 4); head(b, 5, names ? 3 : 1);
		text(b, "id"); bytes(b, g_bytes_get_data(a->user, NULL), g_bytes_get_size(a->user));
		if (names) { text(b, "name"); text(b, a->name); text(b, "displayName"); text(b, a->display); }
	}
	if (many) { number(b, 5); number(b, (int)k->found->len); }
	g_byte_array_unref(auth);
	return OK;
}

static guint8 get_assert(Key *k, cbor_item_t *m, GByteArray *b)
{
	cbor_item_t *hash = at(m, 2, NULL), *list = at(m, 3, NULL), *opt = at(m, 5, NULL), *mac = at(m, 6, NULL);
	gboolean up = set(at(opt, 0, "up"), TRUE);
	if (up) asked++;
	char *name = string(at(m, 1, NULL));
	sha(name, strlen(name), k->rp);
	g_free(name);
	memcpy(k->hash, cbor_bytestring_handle(hash), 32);
	k->flags = up ? 1 : 0;
	if (mac) { if (!mac_is(k->token, k->hash, 32, mac)) return PIN_AUTH_INVALID; k->flags |= 4; }
	if (k->found) g_ptr_array_unref(k->found);
	k->found = g_ptr_array_new();
	k->next = 0;
	if (list && cbor_array_size(list) > LIST_MAX) return 0x15;
	if (list) for (size_t i = 0; i < cbor_array_size(list) && !k->found->len; i++) {
		Account *a = known(k, cbor_array_handle(list)[i], k->rp);
		if (a) g_ptr_array_add(k->found, a);
	} else for (guint i = 0; i < k->accounts->len; i++) {
		Account *a = k->accounts->pdata[i];
		if (a->kept && !memcmp(a->rp, k->rp, 32)) g_ptr_array_add(k->found, a);
	}
	if (up && !wait_touch(k)) return CANCELLED;
	if (!k->found->len) return NO_CREDS;
	return one_answer(k, b, TRUE);
}

// ── USB's packets ──

static void reply(Key *k, guint32 cid, guint8 cmd, const guint8 *p, gsize n)
{
	gsize done = 0;
	for (int seq = -1; seq < 0 || done < n; seq++) {
		guint8 *r = g_malloc0(REPORT);
		gsize at_ = seq < 0 ? 7 : 5, take = MIN(n - done, REPORT - at_);
		memcpy(r, &cid, 4);
		if (seq < 0) { r[4] = cmd | 0x80; r[5] = (guint8)(n >> 8); r[6] = (guint8)n; } else r[4] = (guint8)seq;
		if (take) memcpy(r + at_, p + done, take);
		done += take;
		g_queue_push_tail(k->out, r);
	}
}

typedef struct { Key *k; guint32 cid; GByteArray *msg; } Work;

static gpointer answer(gpointer data)
{
	Work *w = data;
	Key *k = w->k;
	GByteArray *b = g_byte_array_new();
	guint8 st = INVALID_CBOR, cmd = w->msg->len ? w->msg->data[0] : 0;
	struct cbor_load_result r;
	cbor_item_t *m = w->msg->len > 1 ? cbor_load(w->msg->data + 1, w->msg->len - 1, &r) : NULL;
	g_byte_array_append(b, &st, 1);
	hold();
	if (cmd == 0x04) st = get_info(k, b);
	else if (cmd == 0x08) st = one_answer(k, b, FALSE);
	else if (m && cmd == 0x06) st = client_pin(k, m, b);
	else if (m && cmd == 0x01) st = make_cred(k, m, b);
	else if (m && cmd == 0x02) st = get_assert(k, m, b);
	b->data[0] = st;
	reply(k, w->cid, 0x10, b->data, st == OK ? b->len : 1);
	let_go();
	if (m) cbor_decref(&m);
	g_byte_array_unref(b);
	g_byte_array_unref(w->msg);
	g_free(w);
	return NULL;
}

static void *fake_open(const char *path)
{
	hold();
	int n = path[5] - '0';
	Key *k = n >= 0 && n < plugged ? &keys[n] : NULL;
	if (k) {
		if (k->out) g_queue_free_full(k->out, g_free);
		k->out = g_queue_new();
		k->cancelled = k->pressed = FALSE;
	}
	let_go();
	return k;
}
static void fake_close(void *h) { (void)h; }

static int fake_read(void *h, unsigned char *p, size_t n, int ms)
{
	Key *k = h;
	gint64 until = g_get_monotonic_time() + (ms < 0 ? G_TIME_SPAN_HOUR : ms * 1000);
	hold();
	while (!k->out->length && k->number < plugged) if (!g_cond_wait_until(&told, &lock, until)) break;
	guint8 *r = k->number < plugged ? g_queue_pop_head(k->out) : NULL;
	if (r) memcpy(p, r, MIN(n, REPORT));
	g_free(r);
	let_go();
	return r ? REPORT : -1;
}

static int fake_write(void *h, const unsigned char *p, size_t n)
{
	Key *k = h;
	guint32 cid;
	if (n != REPORT + 1) return -1;
	hold();
	if (k->number >= plugged) { let_go(); return -1; }
	p++;                                    /* the report's number */
	memcpy(&cid, p, 4);
	if (p[4] & 0x80) {
		guint8 cmd = p[4] & 0x7f;
		if (cmd == 0x11) { if (k->waiting) k->cancelled = TRUE; let_go(); return (int)n; }
		k->cmd = cmd;
		k->want = (gsize)p[5] << 8 | p[6];
		if (k->in) g_byte_array_unref(k->in);
		k->in = g_byte_array_new();
		g_byte_array_append(k->in, p + 7, (guint)MIN(k->want, REPORT - 7));
	} else if (k->in) g_byte_array_append(k->in, p + 5, (guint)MIN(k->want - k->in->len, REPORT - 5));
	if (k->in && k->in->len >= k->want) {
		if (k->cmd == 0x06) {
			guint8 r[17] = { 0 };
			memcpy(r, k->in->data, 8);          /* its nonce; then a channel, versions, what it can do: CBOR, and no U2F */
			r[8] = 1; r[12] = 2; r[13] = 5; r[16] = 0x04 | 0x08;
			reply(k, cid, 0x06, r, 17);
			g_byte_array_unref(k->in);
		} else {
			Work *w = g_new(Work, 1);
			*w = (Work){ k, cid, k->in };
			k->cancelled = k->pressed = FALSE;
			g_thread_unref(g_thread_new("fake-key", answer, w));
		}
		k->in = NULL;
	}
	let_go();
	return (int)n;
}

const fido_dev_io_t *online_fake_key_io(void);
const fido_dev_io_t *online_fake_key_io(void)
{
	static const fido_dev_io_t io = { fake_open, fake_close, fake_read, fake_write };
	return &io;
}
int online_fake_keys(void);
int online_fake_keys(void)
{
	/* trying the prompts by hand: REDSTAR_FAKE_KEY=PIN (or empty), a key that's touched after four seconds */
	const char *pin = g_getenv("REDSTAR_FAKE_KEY");
	if (!keys[0].accounts && pin) {
		online_fake_key_reset();
		if (*pin) online_fake_key_pin(pin);
		by_hand = TRUE;
	}
	hold();
	int n = keys[0].accounts ? plugged : 0;
	let_go();
	return n;
}
