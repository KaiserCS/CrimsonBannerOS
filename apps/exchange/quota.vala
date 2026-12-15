// SPDX-License-Identifier: GPL-3.0-or-later
// One product per motion. Sign the exact, locale-independent UTF-8 bytes.
// A valid signature identifies a key. The receiving council authorises the signer.
namespace Exchange {
public class Quota : Object {
    public string plan;
    public int period;
    public string product;
    public string name;
    public string unit;
    public double amount;
    public string ledger;
    public string signer { get; private set; default = ""; }

    private string? verified_reference;

    public bool verified () throws Error {
        return verified_reference != null && verified_reference == reference ();
    }

    private const string HEADER = "Crimson Planner quota 1";
    private const string ARMOR = "-----BEGIN PGP SIGNATURE-----";

    public string body () throws Error {
        foreach (var field in new string[] { plan, product, name, unit }) {
            if (field == null || field.strip () == "" || field.length > 256 ||
                Regex.match_simple ("[\\p{C}\\p{Zl}\\p{Zp}]", field) || field.contains (ARMOR))
                throw new IOError.INVALID_DATA ("Use short, single-line names, a product ID and a unit.");
        }
        if (period < 1 || amount < 0 || amount.is_nan () || amount.is_infinity () != 0 ||
            ledger == null || !Regex.match_simple ("^[a-f0-9]{64}\\z", ledger))
            throw new IOError.INVALID_DATA ("Invalid period, quantity or ledger reference.");
        return string.join ("\n", HEADER, plan, period.to_string (), product, name, unit,
                            amount.to_string (), ledger, "");
    }

    public string resolution () {
        return "Plan “%s”, period %d\nProduct “%s” (%s)\nProposed quota: %s %s".printf (
            plan, period, name, product, amount.to_string (), unit);
    }

    public string reference () throws Error {
        return Checksum.compute_for_string (ChecksumType.SHA256, body ());
    }

    internal static Quota parse (string data) throws Error {
        var fields = data.split ("\n");
        var q = new Quota ();
        if (fields.length != 9 || fields[0] != HEADER || !int.try_parse (fields[2], out q.period) ||
            !double.try_parse (fields[6], out q.amount))
            throw new IOError.INVALID_DATA ("Expected a Planner quota file.");
        q.plan = fields[1]; q.product = fields[3]; q.name = fields[4];
        q.unit = fields[5]; q.ledger = fields[7];
        if (q.body () != data) throw new IOError.INVALID_DATA ("The quota record is malformed.");
        return q;
    }

    private static async string gpg (string[] args, string input, string failure) throws Error {
        string[] argv = { "gpg", "--batch", "--no-tty", "--no-auto-key-retrieve" };
        foreach (var arg in args) argv += arg;
        var proc = new Subprocess.newv (argv, SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE |
                                            SubprocessFlags.STDERR_SILENCE);
        string output;
        yield proc.communicate_utf8_async (input, null, out output, null);
        if (!proc.get_successful ()) throw new IOError.FAILED (failure);
        return output;
    }

    public async string sign () throws Error {
        var text = body ();
        var sig = yield gpg ({ "--armor", "--detach-sign", "--output", "-" }, text,
            "Signing failed. Check your default OpenPGP signing key and unlock it before retrying.");
        if (!sig.has_prefix (ARMOR)) throw new IOError.FAILED ("No signature was produced.");
        return text + sig;
    }

    public static async Quota verify (string data) throws Error {
        int split = data.index_of (ARMOR);
        if (split < 0 || data.length > 65536)
            throw new IOError.INVALID_DATA ("Choose a signed Planner quota file.");
        var text = data.substring (0, split);
        var q = parse (text);
        var dir = DirUtils.make_tmp ("quota-XXXXXX");
        var path = Path.build_filename (dir, "quota.asc");
        try {
            FileUtils.set_contents (path, data.substring (split));
            var status = yield gpg ({ "--status-fd", "1", "--verify", path, "-" }, text,
                "Signature check failed. Check the file and the sender's public key in your local keyring.");
            foreach (var line in status.split ("\n")) {
                if (line.has_prefix ("[GNUPG:] VALIDSIG ") && q.signer == "") {
                    q.signer = line.split (" ")[2];
                } else if (Regex.match_simple ("^\\[GNUPG:\\] (VALIDSIG|EXPSIG|EXPKEYSIG|REVKEYSIG|BADSIG|ERRSIG|NO_PUBKEY) ", line))
                    throw new IOError.INVALID_DATA ("Expected one current, valid signature.");
            }
            if (!Regex.match_simple ("^([A-F0-9]{40}|[A-F0-9]{64})$", q.signer))
                throw new IOError.INVALID_DATA ("No signing fingerprint was verified.");
            q.verified_reference = q.reference ();
            return q;
        } finally {
            FileUtils.remove (path);
            DirUtils.remove (dir);
        }
    }
}
}
