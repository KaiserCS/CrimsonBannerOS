browser.runtime.onMessage.addListener(async m => {
  if (m !== 'who') return;
  const me = await browser.tabs.getCurrent(), told = await browser.runtime.sendMessage({ own: true });
  return { me: me && me.id, from: told.from };
});
