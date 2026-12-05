// SPDX-License-Identifier: GPL-3.0-or-later
// The few parts of GNU Nettle (and its public-key half, hogweed) that Messenger uses: X25519 to agree a key,
// Ed25519 to sign, and ChaCha20-Poly1305 to seal. Nettle is a GNU package (LGPL-3.0-or-later / GPL-2.0-or-later).
[CCode (cheader_filename = "nettle/curve25519.h,nettle/eddsa.h,nettle/chacha-poly1305.h")]
namespace Nettle {
    [CCode (cname = "CURVE25519_SIZE")]
    public const int CURVE25519_SIZE;
    [CCode (cname = "ED25519_KEY_SIZE")]
    public const int ED25519_KEY_SIZE;
    [CCode (cname = "ED25519_SIGNATURE_SIZE")]
    public const int ED25519_SIGNATURE_SIZE;
    [CCode (cname = "CHACHA_POLY1305_KEY_SIZE")]
    public const int CHACHA_POLY1305_KEY_SIZE;
    [CCode (cname = "CHACHA_POLY1305_NONCE_SIZE")]
    public const int CHACHA_POLY1305_NONCE_SIZE;
    [CCode (cname = "CHACHA_POLY1305_DIGEST_SIZE")]
    public const int CHACHA_POLY1305_DIGEST_SIZE;

    [CCode (cname = "curve25519_mul_g")]
    public void curve25519_mul_g ([CCode (array_length = false)] uint8[] q, [CCode (array_length = false)] uint8[] n);
    [CCode (cname = "curve25519_mul")]
    public void curve25519_mul ([CCode (array_length = false)] uint8[] q, [CCode (array_length = false)] uint8[] n,
                                [CCode (array_length = false)] uint8[] p);

    [CCode (cname = "ed25519_sha512_public_key")]
    public void ed25519_public_key ([CCode (array_length = false)] uint8[] pub, [CCode (array_length = false)] uint8[] priv);
    [CCode (cname = "ed25519_sha512_sign")]
    public void ed25519_sign ([CCode (array_length = false)] uint8[] pub, [CCode (array_length = false)] uint8[] priv,
                              [CCode (array_length_pos = 2.9, array_length_type = "size_t")] uint8[] msg,
                              [CCode (array_length = false)] uint8[] signature);
    [CCode (cname = "ed25519_sha512_verify")]
    public int ed25519_verify ([CCode (array_length = false)] uint8[] pub,
                               [CCode (array_length_pos = 1.9, array_length_type = "size_t")] uint8[] msg,
                               [CCode (array_length = false)] uint8[] signature);

    [CCode (cname = "struct chacha_poly1305_ctx", has_type_id = false, destroy_function = "")]
    public struct ChachaPoly1305 {
        [CCode (cname = "chacha_poly1305_set_key")]
        public void set_key ([CCode (array_length = false)] uint8[] key);
        [CCode (cname = "chacha_poly1305_set_nonce")]
        public void set_nonce ([CCode (array_length = false)] uint8[] nonce);
        [CCode (cname = "chacha_poly1305_update")]
        public void update ([CCode (array_length_pos = 0.9, array_length_type = "size_t")] uint8[] data);
        [CCode (cname = "chacha_poly1305_encrypt")]
        public void encrypt (size_t length, [CCode (array_length = false)] uint8[] dst, [CCode (array_length = false)] uint8[] src);
        [CCode (cname = "chacha_poly1305_decrypt")]
        public void decrypt (size_t length, [CCode (array_length = false)] uint8[] dst, [CCode (array_length = false)] uint8[] src);
        [CCode (cname = "chacha_poly1305_digest")]
        public void digest ([CCode (array_length = false)] uint8[] digest);       // Nettle 4: always the full 16 bytes
    }
}
