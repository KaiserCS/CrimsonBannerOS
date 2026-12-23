// puts the style over whoever asked, and only there
browser.runtime.onMessage.addListener(async (code, { tab, frameId }) => {
  await browser.tabs.insertCSS(tab.id, { frameId, code, cssOrigin: 'user' });
  return frameId;
});
