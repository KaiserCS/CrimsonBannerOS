// SPDX-License-Identifier: GPL-3.0-or-later
// Crimson Banner's own lock password (Settings → Account, for when the Linux password is disabled),
// checked as the C# shell's PasswordUtil.cs keeps it: PBKDF2 with HMAC-SHA256, 100,000 rounds, a 16-byte salt and a
// 32-byte result, both in base64 in settings.json (PasswordSalt, PasswordHash).
namespace Session {

namespace LockPassword {
    public const uint ROUNDS = 100000;

    public bool is_set (Settings s) {
        var h = s.get_optional ("PasswordHash");
        return h != null && h != "";
    }

    public bool use_system (Settings s) {
        return s.get_bool ("LockWithSystemPassword", true) || !is_set (s);
    }

    public bool verify (Settings s, string password) {
        if (!is_set (s) || password == "") return false;
        var salt = Base64.decode (s.get_string ("PasswordSalt"));
        var expected = Base64.decode (s.get_string ("PasswordHash"));
        if (salt.length != 16 || expected.length != 32) return false;
        return same (pbkdf2_sha256 (password.data, salt, ROUNDS, expected.length), expected);
    }

    /// A new lock password (empty: none), as the C# shell saves it. The caller saves the settings.
    public void set_password (Settings s, string? password) throws Error {
        if (password == null || password == "") {
            s.set_string ("PasswordHash", null);
            s.set_string ("PasswordSalt", null);
            return;
        }
        var salt = new uint8[16];
        var random = FileStream.open ("/dev/urandom", "rb");
        if (random == null || random.read (salt) != 16) throw new IOError.FAILED ("no random numbers for the salt");
        s.set_string ("PasswordSalt", Base64.encode (salt));
        s.set_string ("PasswordHash", Base64.encode (pbkdf2_sha256 (password.data, salt, ROUNDS, 32)));
    }

    /// PBKDF2 (RFC 8018) with HMAC-SHA256.
    public uint8[] pbkdf2_sha256 (uint8[] password, uint8[] salt, uint rounds, int length) {
        var keyed = new Hmac (ChecksumType.SHA256, password);
        var result = new uint8[length];
        int done = 0;
        for (uint32 block = 1; done < length; block++) {
            var h = keyed.copy ();
            h.update (salt);
            uint8 index[4] = { (uint8) (block >> 24), (uint8) (block >> 16), (uint8) (block >> 8), (uint8) block };
            h.update (index);
            var u = new uint8[32];
            size_t n = 32;
            h.get_digest (u, ref n);
            var t = u;
            for (uint i = 1; i < rounds; i++) {
                var next = keyed.copy ();
                next.update (u);
                n = 32;
                next.get_digest (u, ref n);
                for (int j = 0; j < 32; j++) t[j] ^= u[j];
            }
            for (int j = 0; j < 32 && done < length; j++) result[done++] = t[j];
        }
        return result;
    }

    /// Compares in the same time whatever differs.
    public bool same (uint8[] a, uint8[] b) {
        if (a.length != b.length) return false;
        uint8 diff = 0;
        for (int i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
        return diff == 0;
    }
}

}
