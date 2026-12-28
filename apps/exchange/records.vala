// SPDX-License-Identifier: GPL-3.0-or-later
// The signed records the planning suite exchanges after the quota (quota.vala, unchanged): a council's decision going
// back to whoever proposed (Planner's quota, or a Resources request), and a Resources request going to Council. Each is
// a fixed list of newline-terminated UTF-8 lines, then an ASCII-armoured detached OpenPGP signature of exactly those
// bytes in the same file (signed.vala does the signing). A record's reference is the SHA-256 of its lines; a decision
// names the reference of the record it answers, so it can only be matched to that exact proposal.
namespace Exchange {

    /// Keep the full working record private. GLib writes a unique sibling and
    /// atomically replaces the destination, including on a first save.
    internal void save_private (string path, string text) throws Error {
        var dir = Path.get_dirname (path);
        if (DirUtils.create_with_parents (dir, 0700) != 0)
            throw new FileError.FAILED ("Couldn't create %s: %s", dir, strerror (errno));
        // Writing directly to an existing path can inherit its previous, wider
        // permissions. Stage in the same directory so the final rename is atomic.
        var tmp = Path.build_filename (dir, ".crimson-" + Uuid.string_random ());
        FileUtils.set_contents_full (tmp, text, text.length,
            FileSetContentsFlags.CONSISTENT | FileSetContentsFlags.DURABLE, 0600);
        if (FileUtils.rename (tmp, path) != 0) {
            var reason = strerror (errno);
            FileUtils.unlink (tmp);
            throw new FileError.FAILED ("Couldn't save %s: %s", path, reason);
        }
    }

    /// A single line of text a record can carry: present, short, no control or line-separating characters.
    internal void check_line (string? field, string what, bool may_be_empty = false) throws Error {
        if (field == null || (!may_be_empty && field.strip () == "") || field.length > 512 ||
            Regex.match_simple ("[\\p{C}\\p{Zl}\\p{Zp}]", field) || field.contains (Signed.ARMOR))
            throw new IOError.INVALID_DATA ("%s has to be one short line of text.".printf (what));
    }

    internal void check_amount (double v, string what) throws Error {
        if (v < 0 || v.is_nan () || v.is_infinity () != 0) throw new IOError.INVALID_DATA ("%s has to be a number, 0 or more.".printf (what));
    }

    internal bool is_ref (string s) { return Regex.match_simple ("^[a-f0-9]{64}\\z", s); }

    internal bool is_day (string s) { return Regex.match_simple ("^[0-9]{4}-[0-9]{2}-[0-9]{2}\\z", s); }

    internal string sha256 (string s) { return Checksum.compute_for_string (ChecksumType.SHA256, s); }

    /// Splits a signed record into its lines and its signature, refusing anything else.
    internal void split_signed (string data, out string body, out string signature) throws Error {
        int at = data.index_of (Signed.ARMOR);
        if (at < 0 || data.length > 65536) throw new IOError.INVALID_DATA ("This file isn't signed. Ask for the signed record.");
        body = data.substring (0, at);
        signature = data.substring (at);
    }

    /// What a council decided on a proposal it took in, as figures: sent back to the app that proposed.
    public class Decision : Object {
        public const string HEADER = "Crimson Council decision 1";
        public const string PLANNER = "planner-quota";
        public const string RESOURCES = "resources-request";

        /// The organisation that decided.
        public string issuer = "";
        /// PLANNER or RESOURCES: what kind of record it answers.
        public string answers = "";
        /// Who it's for: the plan's name, or the council keeping the Resources file.
        public string recipient = "";
        /// The reference (SHA-256) of the signed record it answers.
        public string proposal = "";
        /// Council's motion and decision numbers (the decision is "" for a withdrawal).
        public string motion = "";
        public string decision_id = "";
        public int period;
        /// The product (Planner) or item (Resources) id, its name and unit.
        public string item = "";
        public string name = "";
        public string unit = "";
        /// "adopted", "rejected" or "withdrawn".
        public string outcome = "";
        /// The amount decided (as amended, when adopted); the amount proposed otherwise.
        public double amount;
        public double proposed;
        /// "vote" or "authority": how the organisation's adopted rules decided it.
        public string how = "";
        public int rules_version;
        /// The reference of an earlier decision record on the same motion this one replaces, or "".
        public string supersedes = "";
        public string date = "";
        public string signer { get; private set; default = ""; }

        public bool amended { get { return outcome == "adopted" && amount != proposed; } }

        private string? verified_reference;

        public bool verified () throws Error {
            return verified_reference != null && verified_reference == reference ();
        }

        public string body () throws Error {
            check_line (issuer, "The organisation's name");
            check_line (recipient, "Who it's for");
            check_line (motion, "The motion number");
            check_line (decision_id, "The decision number", outcome == "withdrawn");
            check_line (item, "The product or item");
            check_line (name, "The name");
            check_line (unit, "The unit");
            if (answers != PLANNER && answers != RESOURCES) throw new IOError.INVALID_DATA ("A decision answers a Planner quota or a Resources request.");
            if (!(outcome in new string[] { "adopted", "rejected", "withdrawn" })) throw new IOError.INVALID_DATA ("Only an adoption, a rejection or a withdrawal goes back.");
            if (how != "vote" && how != "authority" && !(outcome == "withdrawn" && how == "")) throw new IOError.INVALID_DATA ("Say how it was decided: by vote or by the named authority.");
            if (!is_ref (proposal)) throw new IOError.INVALID_DATA ("The proposal's reference is missing.");
            if (supersedes != "" && !is_ref (supersedes)) throw new IOError.INVALID_DATA ("The replaced decision's reference is malformed.");
            if (period < 0 || rules_version < 0 || !is_day (date)) throw new IOError.INVALID_DATA ("Invalid period, rules version or date.");
            check_amount (amount, "The amount");
            check_amount (proposed, "The amount proposed");
            return string.join ("\n", HEADER, issuer, answers, recipient, proposal, motion, decision_id, period.to_string (),
                                item, name, unit, outcome, amount.to_string (), proposed.to_string (), how,
                                rules_version.to_string (), supersedes, date, "");
        }

        public string reference () throws Error { return sha256 (body ()); }

        /// In words, for a person to check before signing or taking it in.
        public string summary () {
            string what;
            if (outcome == "adopted") what = amended ? "adopted, amended to %s %s (proposed %s)".printf (amount.to_string (), unit, proposed.to_string ())
                                                     : "adopted: %s %s".printf (amount.to_string (), unit);
            else if (outcome == "rejected") what = "rejected (proposed %s %s)".printf (proposed.to_string (), unit);
            else what = "withdrawn";
            // built with if/else: Vala frees an owned string mixed with literals in ?: too early
            var sb = new StringBuilder ("%s, motion %s: %s, period %d, %s".printf (issuer, motion, name, period, what));
            if (how == "vote") sb.append (", by vote");
            else if (how == "authority") sb.append (", by the named authority");
            if (rules_version > 0) sb.append (" under rules version %d".printf (rules_version));
            sb.append (".");
            return sb.str;
        }

        public static Decision parse (string text) throws Error {
            var f = text.split ("\n");
            var d = new Decision ();
            if (f.length != 19 || f[0] != HEADER || !int.try_parse (f[7], out d.period) || !double.try_parse (f[12], out d.amount)
                || !double.try_parse (f[13], out d.proposed) || !int.try_parse (f[15], out d.rules_version))
                throw new IOError.INVALID_DATA ("This isn't a Council decision record.");
            d.issuer = f[1]; d.answers = f[2]; d.recipient = f[3]; d.proposal = f[4]; d.motion = f[5]; d.decision_id = f[6];
            d.item = f[8]; d.name = f[9]; d.unit = f[10]; d.outcome = f[11]; d.how = f[14]; d.supersedes = f[16]; d.date = f[17];
            if (d.body () != text) throw new IOError.INVALID_DATA ("The decision record is malformed.");
            return d;
        }

        public async string sign () throws Error {
            var text = body ();
            return text + (yield Signed.sign (text));
        }

        /// Reads a signed decision and checks its signature; the receiving app then checks it answers its own record.
        public static async Decision verify (string data) throws Error {
            string text, sig;
            split_signed (data, out text, out sig);
            var d = parse (text);
            d.signer = yield Signed.verify (text, sig);
            d.verified_reference = d.reference ();
            return d;
        }
    }

    /// A council's request for more of something, from Resources, for its Council to decide.
    public class Request : Object {
        public const string HEADER = "Crimson Resources request 1";

        public string council = "";
        /// R-2026-001.
        public string number = "";
        /// The period it was asked in (0 without a calendar).
        public int period;
        public string item = "";
        public string name = "";
        public string unit = "";
        public double quantity;
        /// The day it's needed by, or "".
        public string needed_by = "";
        /// The workplace it's for, by name, or "".
        public string for_whom = "";
        public string reason = "";
        /// The Planner product it counts towards, or "".
        public string product = "";
        public string date = "";
        public string signer { get; private set; default = ""; }
        private string? verified_reference;

        public bool verified () throws Error {
            return verified_reference != null && verified_reference == reference ();
        }

        public string body () throws Error {
            check_line (council, "The council's name");
            check_line (number, "The request number");
            check_line (item, "The item");
            check_line (name, "The item's name");
            check_line (unit, "The unit");
            check_line (needed_by, "Needed by", true);
            check_line (for_whom, "Who it's for", true);
            check_line (reason, "The reason");
            check_line (product, "The Planner product", true);
            if (!(quantity > 0) || quantity.is_infinity () != 0) throw new IOError.INVALID_DATA ("A request asks for more than nothing.");
            if (period < 0 || !is_day (date) || (needed_by != "" && !is_day (needed_by))) throw new IOError.INVALID_DATA ("Invalid period or date.");
            return string.join ("\n", HEADER, council, number, period.to_string (), item, name, unit, quantity.to_string (),
                                needed_by, for_whom, reason, product, date, "");
        }

        public string reference () throws Error { return sha256 (body ()); }

        /// The motion Council puts: who asks, for what, how much, by when and why.
        public string resolution () {
            var sb = new StringBuilder ("%s asks for %s %s of %s".printf (council, quantity.to_string (), unit, name));
            if (for_whom != "") sb.append (", for %s".printf (for_whom));
            if (needed_by != "") sb.append (", needed by %s".printf (needed_by));
            sb.append (".\nReason: %s\nRequest %s".printf (reason, number));
            if (period > 0) sb.append (", period %d".printf (period));
            return sb.str;
        }

        public static Request parse (string text) throws Error {
            var f = text.split ("\n");
            var r = new Request ();
            if (f.length != 14 || f[0] != HEADER || !int.try_parse (f[3], out r.period) || !double.try_parse (f[7], out r.quantity))
                throw new IOError.INVALID_DATA ("This isn't a Resources request.");
            r.council = f[1]; r.number = f[2]; r.item = f[4]; r.name = f[5]; r.unit = f[6]; r.needed_by = f[8]; r.for_whom = f[9];
            r.reason = f[10]; r.product = f[11]; r.date = f[12];
            if (r.body () != text) throw new IOError.INVALID_DATA ("The request record is malformed.");
            return r;
        }

        public async string sign () throws Error {
            var text = body ();
            return text + (yield Signed.sign (text));
        }

        public static async Request verify (string data) throws Error {
            string text, sig;
            split_signed (data, out text, out sig);
            var r = parse (text);
            r.signer = yield Signed.verify (text, sig);
            r.verified_reference = r.reference ();
            return r;
        }
    }
}
