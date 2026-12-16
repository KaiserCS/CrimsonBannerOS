// SPDX-License-Identifier: GPL-3.0-or-later
// Detached OpenPGP signatures for the plain files councils send each other: Resources signs a closed period's report
// and capacity files (FILE.asc beside FILE), and Planner checks them when it takes them in. GnuPG does the work, with
// the person's own keys; nothing is fetched from a key server. A valid signature identifies a key; whether that key
// may speak for a council is for the plan's trusted keys, which the planners keep.
namespace Exchange.Signed {

    public const string ARMOR = "-----BEGIN PGP SIGNATURE-----";

    private async string gpg (string[] args, string input, string failure) throws Error {
        string[] argv = { "gpg", "--batch", "--no-tty", "--no-auto-key-retrieve" };
        foreach (var arg in args) argv += arg;
        Subprocess proc;
        try {
            proc = new Subprocess.newv (argv, SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        } catch (Error e) {
            throw new IOError.NOT_FOUND ("GnuPG isn't installed, so nothing can be signed or checked (install gnupg).");
        }
        string output;
        yield proc.communicate_utf8_async (input, null, out output, null);
        if (!proc.get_successful ()) throw new IOError.FAILED (failure);
        return output;
    }

    /// An armored detached signature of `text`, made with the default signing key.
    public async string sign (string text) throws Error {
        var sig = yield gpg ({ "--armor", "--detach-sign", "--output", "-" }, text,
            "Signing failed. Check that you have an OpenPGP signing key (Passwords and keys), and unlock it before retrying.");
        if (!sig.has_prefix (ARMOR)) throw new IOError.FAILED ("No signature was produced.");
        return sig;
    }

    /// Checks a detached signature of `text`, and gives the fingerprint of the key that made it. Anything but one
    /// current, valid signature is refused, in words.
    public async string verify (string text, string signature) throws Error {
        if (!signature.chug ().has_prefix (ARMOR) || signature.length > 65536)
            throw new IOError.INVALID_DATA ("The signature file isn't an OpenPGP signature.");
        var dir = DirUtils.make_tmp ("signed-XXXXXX");
        var path = Path.build_filename (dir, "file.asc");
        try {
            FileUtils.set_contents (path, signature);
            var status = yield gpg ({ "--status-fd", "1", "--verify", path, "-" }, text,
                "The signature doesn't match the file: it was changed after signing, or the signer's public key isn't in your keyring.");
            string signer = "";
            foreach (var line in status.split ("\n")) {
                if (line.has_prefix ("[GNUPG:] VALIDSIG ") && signer == "") signer = line.split (" ")[2];
                else if (Regex.match_simple ("^\\[GNUPG:\\] (VALIDSIG|EXPSIG|EXPKEYSIG|REVKEYSIG|BADSIG|ERRSIG|NO_PUBKEY) ", line))
                    throw new IOError.INVALID_DATA ("Expected one current, valid signature.");
            }
            if (!Regex.match_simple ("^([A-F0-9]{40}|[A-F0-9]{64})$", signer))
                throw new IOError.INVALID_DATA ("No signing key was verified.");
            return signer;
        } finally {
            FileUtils.remove (path);
            DirUtils.remove (dir);
        }
    }

    /// Whether a signer may be taken in: any key while the list is empty, otherwise only those on it (fingerprints
    /// compared without spaces or case).
    public bool trusted (string signer, GenericArray<string> keys) {
        if (keys.length == 0) return true;
        var s = signer.replace (" ", "").up ();
        for (int i = 0; i < keys.length; i++) if (keys[i].replace (" ", "").up () == s) return true;
        return false;
    }

    /// A fingerprint written in groups of four, as people compare them.
    public string spaced (string fpr) {
        var sb = new StringBuilder ();
        for (int i = 0; i < fpr.length; i += 4) {
            if (i > 0) sb.append_c (' ');
            sb.append (fpr.substring (i, int.min (4, fpr.length - i)));
        }
        return sb.str;
    }
}
