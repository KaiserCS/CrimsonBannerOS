// SPDX-License-Identifier: GPL-3.0-or-later
#include "softkey.h"
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/ec.h>
#include <openssl/x509.h>

static void wipe(gpointer p) { OPENSSL_clear_free(((GByteArray *)p)->data, ((GByteArray *)p)->len); g_free(p); }

GBytes *online_soft_key_new(void)
{
	EVP_PKEY *k = EVP_EC_gen("P-256");
	unsigned char *der = NULL;
	int n = k ? i2d_PrivateKey(k, &der) : 0;
	EVP_PKEY_free(k);
	if (n <= 0) return NULL;
	/* cleared from memory when it's let go of */
	GByteArray *held = g_new0(GByteArray, 1);
	held->data = der;
	held->len = (guint)n;
	return g_bytes_new_with_free_func(der, (gsize)n, wipe, held);
}

static EVP_PKEY *right_curve(EVP_PKEY *k)
{
	char curve[32] = "";
	if (k && (!EVP_PKEY_is_a(k, "EC") || !EVP_PKEY_get_group_name(k, curve, sizeof curve, NULL) || !g_str_equal(curve, "prime256v1"))) { EVP_PKEY_free(k); return NULL; }
	return k;
}

static EVP_PKEY *read_key(GBytes *key)
{
	gsize n;
	const unsigned char *p = g_bytes_get_data(key, &n);
	if (!p || n > 1024) return NULL;
	EVP_PKEY *k = d2i_PrivateKey(EVP_PKEY_EC, NULL, &p, (long)n);
	return right_curve(k);
}

GBytes *online_soft_key_public(GBytes *key)
{
	EVP_PKEY *k = read_key(key);
	unsigned char *der = NULL;
	int n = k ? i2d_PUBKEY(k, &der) : 0;
	EVP_PKEY_free(k);
	GBytes *b = n == 91 ? g_bytes_new(der, (gsize)n) : NULL;
	OPENSSL_free(der);
	return b;
}

GBytes *online_soft_key_sign(GBytes *key, const guint8 *data, gsize len)
{
	EVP_PKEY *k = read_key(key);
	EVP_MD_CTX *c = k ? EVP_MD_CTX_new() : NULL;
	unsigned char sig[128];
	size_t n = sizeof sig;
	gboolean ok = c && EVP_DigestSignInit(c, NULL, EVP_sha256(), NULL, k) == 1 && EVP_DigestSign(c, sig, &n, data, len) == 1;
	EVP_MD_CTX_free(c);
	EVP_PKEY_free(k);
	return ok ? g_bytes_new(sig, n) : NULL;
}

gboolean online_soft_key_verify(GBytes *pub, const guint8 *data, gsize len, const guint8 *sig, gsize sig_len)
{
	gsize n;
	const unsigned char *p = g_bytes_get_data(pub, &n);
	EVP_PKEY *k = p && n <= 1024 ? right_curve(d2i_PUBKEY(NULL, &p, (long)n)) : NULL;
	EVP_MD_CTX *c = k ? EVP_MD_CTX_new() : NULL;
	gboolean ok = c && sig && EVP_DigestVerifyInit(c, NULL, EVP_sha256(), NULL, k) == 1 && EVP_DigestVerify(c, sig, sig_len, data, len) == 1;
	EVP_MD_CTX_free(c);
	EVP_PKEY_free(k);
	return ok;
}

/* ── Ed25519, which members' Messenger keys are ── */

GBytes *online_member_key_public(const guint8 *secret, gsize len)
{
	EVP_PKEY *k = len == 32 ? EVP_PKEY_new_raw_private_key(EVP_PKEY_ED25519, NULL, secret, len) : NULL;
	unsigned char pub[32];
	size_t n = sizeof pub;
	gboolean ok = k && EVP_PKEY_get_raw_public_key(k, pub, &n) == 1 && n == sizeof pub;
	EVP_PKEY_free(k);
	return ok ? g_bytes_new(pub, n) : NULL;
}

GBytes *online_member_key_sign(const guint8 *secret, gsize secret_len, const guint8 *data, gsize len)
{
	EVP_PKEY *k = secret_len == 32 ? EVP_PKEY_new_raw_private_key(EVP_PKEY_ED25519, NULL, secret, secret_len) : NULL;
	EVP_MD_CTX *c = k ? EVP_MD_CTX_new() : NULL;
	unsigned char sig[64];
	size_t n = sizeof sig;
	gboolean ok = c && EVP_DigestSignInit(c, NULL, NULL, NULL, k) == 1 && EVP_DigestSign(c, sig, &n, data, len) == 1;
	EVP_MD_CTX_free(c);
	EVP_PKEY_free(k);
	return ok ? g_bytes_new(sig, n) : NULL;
}

gboolean online_member_key_verify(const guint8 *pub, gsize pub_len, const guint8 *data, gsize len, const guint8 *sig, gsize sig_len)
{
	EVP_PKEY *k = pub_len == 32 && sig_len == 64 ? EVP_PKEY_new_raw_public_key(EVP_PKEY_ED25519, NULL, pub, pub_len) : NULL;
	EVP_MD_CTX *c = k ? EVP_MD_CTX_new() : NULL;
	gboolean ok = c && EVP_DigestVerifyInit(c, NULL, NULL, NULL, k) == 1 && EVP_DigestVerify(c, sig, sig_len, data, len) == 1;
	EVP_MD_CTX_free(c);
	EVP_PKEY_free(k);
	return ok;
}
