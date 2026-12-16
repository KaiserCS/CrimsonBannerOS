// SPDX-License-Identifier: GPL-3.0-or-later
// Run only from test.sh, in its disposable keyring: a closed period's file signed and checked as Resources and
// Planner do it (signed.vala), a changed file refused, and the plan's trusted keys applied.
async void exercise () throws Error {
    var fpr = Environment.get_variable ("TEST_FINGERPRINT");
    var report = "council,period,product,produced,depleted,stock,lost\nAshford,5,steel,707,343,460,0\n";
    var sig = yield Exchange.Signed.sign (report);
    assert (sig.has_prefix (Exchange.Signed.ARMOR));
    assert ((yield Exchange.Signed.verify (report, sig)) == fpr);
    try { yield Exchange.Signed.verify (report.replace ("707", "770"), sig); error ("a changed report accepted"); }
    catch (IOError e) {}
    try { yield Exchange.Signed.verify (report, "not a signature"); error ("a non-signature accepted"); }
    catch (IOError.INVALID_DATA e) {}
    var keys = new GenericArray<string> ();
    assert (Exchange.Signed.trusted (fpr, keys));
    keys.add ("0000000000000000000000000000000000000000");
    assert (!Exchange.Signed.trusted (fpr, keys));
    keys.add (Exchange.Signed.spaced (fpr).down ());
    assert (Exchange.Signed.trusted (fpr, keys));
}

int main () {
    if (Environment.get_variable ("TEST_FINGERPRINT") == null) return 2;
    var loop = new MainLoop ();
    exercise.begin ((o, r) => {
        try { exercise.end (r); } catch (Error e) { error ("%s", e.message); }
        loop.quit ();
    });
    loop.run ();
    print ("Signed period files passed.\n");
    return 0;
}
