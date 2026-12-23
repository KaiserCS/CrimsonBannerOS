
/******************************************************************************/

// SPDX-License-Identifier: GPL-3.0-or-later
// Added for Crimson Online (browser/blocker/layer.js), which can't change the browser's own privacy settings for an
// extension nor look up names. The settings for these are hidden (make.py) or greyed out. uBlock Origin asks whether
// the first is an Object, which this isn't, but reads from it either way.

vAPI.browserSettings = Object.assign(Object.create(null), {
    canLeakLocalIPAddresses: false,
    set() {},
});
vAPI.net.canUncloakCnames = false;
