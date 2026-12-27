// what Cordon's panel and the browser ask uBlock Origin's engine itself (src/cordon.vala, src/cordon-sites.vala)
const told = globalThis.told;
export default {
  isReadyPromise: Promise.resolve(),
  toggleTrustedStatus: (url, scope, off) => { told.trusted = off; (off ? told.off.add(url) : told.off.delete(url)); },
  isTrustedSite: url => told.off.has(new URL('/', url).href),
  loadUserFilters: async () => ({ content: told.filters }),
  saveUserFilters: async text => { told.filters = text.trim(); },
  appendUserFilters: async line => { told.filters += '\n' + line; },
  loadFilterLists: async () => {},
};
