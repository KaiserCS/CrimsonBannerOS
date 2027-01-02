// SPDX-License-Identifier: GPL-3.0-or-later
using Crimson.Core;

async int main (string[] args) {
    var scenario = args[1];
    var provider = new UpdateDiscovery ();
    if (scenario == "no-arch") {
        assert (!provider.arch.available && !provider.arch.can_install);
        return 0;
    }
    assert (provider.arch.available);
    assert (provider.arch.can_install == (scenario != "no-helper" && !scenario.has_prefix ("cached")));
    var before = provider.last_verified ();
    if (scenario == "read-back" || scenario == "invalid-history") {
        assert ((before == null) == (scenario == "invalid-history"));
        return 0;
    }
    var started = new DateTime.now_utc ();
    try {
        var report = yield provider.check (scenario == "timeout" ? 300 : 3000);
        var packages = report.packages;
        UpdateState expected = UpdateState.FAILED;
        switch (scenario) {
        case "fresh": case "no-helper": case "recovered":
            expected = UpdateState.FRESH;
            assert (packages.length == 2 && packages[0].name == "linux" && packages[1].name == "zlib");
            assert (packages[0].installed == "6.17.1-1" && packages[0].version == "6.17.2-1");
            break;
        case "empty": expected = UpdateState.FRESH; break;
        case "cached":
            expected = UpdateState.CACHED;
            assert (packages.length == 1 && packages[0].id == "linux");
            break;
        case "cached-empty": expected = UpdateState.CACHED; break;
        case "offline": expected = UpdateState.OFFLINE; break;
        case "failure": case "mixed": case "partial": case "extra": case "missing": case "ambiguous":
        case "interrupted": case "timeout": case "cached-error": break;
        default: assert_not_reached ();
        }
        assert (report.state == expected);
        if (scenario.has_suffix ("empty") || expected == UpdateState.FAILED || expected == UpdateState.OFFLINE)
            assert (packages.length == 0);
        assert (report.last_verified != null);
        if (expected == UpdateState.FRESH) {
            assert (report.last_verified.compare (started) >= 0);
            if (scenario == "recovered") assert (before != null && report.last_verified.compare (before) > 0);
        } else {
            assert (before != null && report.last_verified.equal (before));
        }
        assert (new UpdateDiscovery ().last_verified ().equal (report.last_verified));
    } catch (Error e) { error ("Unexpected failure for %s: %s", scenario, e.message); }
    return 0;
}
