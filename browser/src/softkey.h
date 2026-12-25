// SPDX-License-Identifier: GPL-3.0-or-later
// A passkey kept on this computer: making its pair of keys and signing with it (ES256: ECDSA on P-256 with SHA-256), through
// OpenSSL, which libfido2 brings already. Where it's kept, and who may use it, is decided elsewhere (passkeys.vala).
#pragma once
#include <glib.h>

/* A new one, as the bytes to keep secret (RFC 5915's ECPrivateKey). NULL when it can't be made. */
GBytes *online_soft_key_new(void);
/* Its public half, as SubjectPublicKeyInfo: 91 bytes, whose last 64 are the point's x and y. NULL when `key` isn't one. */
GBytes *online_soft_key_public(GBytes *key);
/* Whether `sig` is what the holder of `pub`'s other half made of `data`. */
gboolean online_soft_key_verify(GBytes *pub, const guint8 *data, gsize len, const guint8 *sig, gsize sig_len);
/* The signature of `data`, as the web has it (DER). NULL when `key` isn't one. */
GBytes *online_soft_key_sign(GBytes *key, const guint8 *data, gsize len);

/* A member's key from Messenger (Ed25519, 32 bytes): its public half, a signature by it (64 bytes), and whether one is right. */
GBytes *online_member_key_public(const guint8 *secret, gsize len);
GBytes *online_member_key_sign(const guint8 *secret, gsize secret_len, const guint8 *data, gsize len);
gboolean online_member_key_verify(const guint8 *pub, gsize pub_len, const guint8 *data, gsize len, const guint8 *sig, gsize sig_len);
