// puts the style over whoever asked, and only there
browser.runtime.onMessage.addListener(async (code, { tab, frameId }) => {
  await browser.tabs.insertCSS(tab.id, { frameId, code, cssOrigin: 'user' });
  return frameId;
});

// what Cordon's panel asks (src/cordon-panel.vala), answered as uBlock Origin does
const told = globalThis.told = { trusted: false, off: new Set(), switches: {}, filters: '! mine' }, count = any => ({ any });
globalThis.vAPI = { messaging: { async onDispatch({ channel, msg }, { origin }) {
  if (channel !== 'popupPanel' || origin !== location.origin) throw new Error('Not from here');
  if (msg.what === 'toggleTrustedStatus') told.trusted = msg.state;
  if (msg.what === 'toggleHostnameSwitch' && msg.persist) told.switches[msg.name] = msg.state;
  if (msg.what !== 'getPopupData') return;
  const { url } = await browser.tabs.get(msg.tabId);
  return { rawURL: url, pageURL: url, pageHostname: new URL(url).hostname, isTrustedSite: told.trusted, userFiltersAreEnabled: true, globalBlockedRequestCount: 12,
    pageCounts: { blocked: count(3), allowed: count(1) }, noScripting: told.switches['no-scripting'], noCosmeticFiltering: false,
    pageDomain: '127.0.0.1', hostnameDict: { '*': {}, 'a.org': { domain: 'a.org', counts: { allowed: count(0) } }, 'x.a.org': { domain: 'a.org', counts: { allowed: count(1) } }, 'b.org': { domain: 'b.org', counts: { allowed: count(0) } } } };
} } };
