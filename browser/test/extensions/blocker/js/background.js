// what Cordon's panel asks uBlock Origin's engine itself (src/cordon-sites.vala)
const told = globalThis.told;
export default {
  loadUserFilters: async () => ({ content: told.filters }),
  saveUserFilters: async text => { told.filters = text.trim(); },
  appendUserFilters: async line => { told.filters += '\n' + line; },
  loadFilterLists: async () => {},
};
