
/******************************************************************************/

// SPDX-License-Identifier: GPL-3.0-or-later
// Added for Crimson Online (browser/blocker/early.js), at the end of uBlock Origin's own file for this. On the first visit
// to a site it puts its scriptlets in the page once that has begun. There they come after the page's first scripts here,
// and a page's rules can keep them out: YouTube's do, and its player then waits for adverts that were blocked. So a site's
// scriptlets are registered while the request for its page waits (layer.js), and are there before anything of the page's.

export async function early({ url, tabId, frameId }) {
    if ( getContentScripts === undefined ) { return; }
    const entry = prepareContentScript(url, tabId, frameId);
    registerContentScript(entry);
    await Promise.all([ entry.isolatedHandle, entry.mainHandle ]);
}
