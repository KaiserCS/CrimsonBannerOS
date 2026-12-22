browser.runtime.onInstalled.addListener(d => browser.storage.session.set({ installed: d.reason }));
browser.runtime.onMessage.addListener(async (m, sender) => {
  if (m.fail) throw new Error('on purpose');
  if (!m.visit) return;
  const { count = 0 } = await browser.storage.local.get({ count: 0 });
  await browser.storage.local.set({ count: count + 1 });
  await browser.action.setBadgeText({ text: String(count + 1) });
  return { count: count + 1, sender: [sender.id, sender.url && new URL(sender.url).pathname, sender.tab.url && 'tab'].join() };
});
