// SPDX-License-Identifier: GPL-3.0-or-later
// Carries what passkeys.js asks to the browser, from a world of its own that the page can't reach. `page` is this
// page's mark: the browser asks for it again, so a message left behind by one page is never taken for the next one's.
(function (channel) {
  'use strict';
  globalThis.crimsonPage = crypto.randomUUID();
  const door = webkit.messageHandlers.crimson_key;
  document.addEventListener(channel + '-ask', async e => {
    let n;
    const back = answer => document.dispatchEvent(new CustomEvent(channel + '-answer', { detail: JSON.stringify({ ...answer, n }) }));
    try {
      const ask = JSON.parse(e.detail);
      n = ask.n;
      back(JSON.parse(await door.postMessage(JSON.stringify({ ...ask, page: crimsonPage }))));
    } catch (_) { back({ error: 'NotAllowedError', words: 'The request was not allowed.' }); }
  });
})
