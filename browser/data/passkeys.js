// SPDX-License-Identifier: GPL-3.0-or-later
// The web's way to ask for a security key (navigator.credentials, the WebAuthn standard), which WebKitGTK leaves out.
// It runs in the page itself, so nothing here is trusted: it only turns what a site asks into text, and the answer back
// into what the standard says. Which site is asking, and what it may have, is the browser's to say (passkeys.vala).
(function (channel) {
  'use strict';
  if (!isSecureContext) return;
  const send = EventTarget.prototype.dispatchEvent.bind(document), waiting = new Map();
  let last = 0;
  const text = bytes => {
    let s = '';
    for (const b of new Uint8Array(bytes)) s += String.fromCharCode(b);
    return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  };
  const buffer = t => Uint8Array.from(atob(t.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0)).buffer;
  const given = (x, name) => {
    if (ArrayBuffer.isView(x)) return text(x.buffer.slice(x.byteOffset, x.byteOffset + x.byteLength));
    if (x && typeof x === 'object' && typeof x.byteLength === 'number') return text(x);
    throw new TypeError(name + ' must be an ArrayBuffer or a view of one');
  };
  document.addEventListener(channel + '-answer', e => {
    const a = JSON.parse(e.detail), w = waiting.get(a.n);
    waiting.delete(a.n);
    if (w) w(a);
  });
  const ask = what => new Promise(done => {
    waiting.set(what.n = ++last, done);
    send(new CustomEvent(channel + '-ask', { detail: JSON.stringify(what) }));
  });

  // only the browser's answers make these: a page's own `new` is refused, as the standard has it
  const made = Symbol();
  const only = m => { if (m !== made) throw new TypeError('Illegal constructor'); };
  const fixed = (o, values) => { for (const k in values) Object.defineProperty(o, k, { value: values[k], enumerable: true }); };
  class AuthenticatorResponse { constructor(m, client) { only(m); fixed(this, { clientDataJSON: buffer(client) }); } }
  class AuthenticatorAttestationResponse extends AuthenticatorResponse {
    #a;
    constructor(m, a) { super(m, a && a.client); this.#a = a; fixed(this, { attestationObject: buffer(a.attestation) }); }
    getAuthenticatorData() { return buffer(this.#a.auth); }
    getPublicKey() { return buffer(this.#a.key); }
    getPublicKeyAlgorithm() { return this.#a.alg; }
    getTransports() { return [this.#a.here ? 'internal' : 'usb']; }
  }
  class AuthenticatorAssertionResponse extends AuthenticatorResponse {
    constructor(m, a) {
      super(m, a && a.client);
      fixed(this, { authenticatorData: buffer(a.auth), signature: buffer(a.signature), userHandle: a.user ? buffer(a.user) : null });
    }
  }
  const CredentialBase = window.Credential || class Credential {};
  const like = (o, parent) => { Object.setPrototypeOf(o.prototype, parent.prototype); return o; };
  class PublicKeyCredential {
    #a; #results;
    constructor(m, a, results) {
      only(m);
      this.#a = a;
      this.#results = results;
      fixed(this, { id: a.id, type: 'public-key', rawId: buffer(a.id), authenticatorAttachment: a.here ? 'platform' : 'cross-platform',
        response: a.attestation ? new AuthenticatorAttestationResponse(made, a) : new AuthenticatorAssertionResponse(made, a) });
    }
    getClientExtensionResults() { return structuredClone(this.#results); }
    toJSON() {
      const a = this.#a, response = a.attestation
        ? { clientDataJSON: a.client, authenticatorData: a.auth, transports: this.response.getTransports(), publicKey: a.key, publicKeyAlgorithm: a.alg, attestationObject: a.attestation }
        : { clientDataJSON: a.client, authenticatorData: a.auth, signature: a.signature, ...(a.user ? { userHandle: a.user } : {}) };
      return { id: a.id, rawId: a.id, type: 'public-key', authenticatorAttachment: this.authenticatorAttachment, response, clientExtensionResults: this.getClientExtensionResults() };
    }
    // one can be kept on this computer, where there's a keyring and a way to tell who's there. The browser fills in no forms with one
    static async isUserVerifyingPlatformAuthenticatorAvailable() { return (await ask({ op: 'here' })).here === true; }
    static async isConditionalMediationAvailable() { return false; }
    static async getClientCapabilities() {
      const here = await this.isUserVerifyingPlatformAuthenticatorAvailable();
      return { conditionalCreate: false, conditionalGet: false, hybridTransport: false, passkeyPlatformAuthenticator: here,
        userVerifyingPlatformAuthenticator: here, relatedOrigins: false, 'extension:credProps': true };
    }
    static parseCreationOptionsFromJSON(o) {
      return { ...o, challenge: buffer(o.challenge), user: { ...o.user, id: buffer(o.user.id) }, excludeCredentials: (o.excludeCredentials || []).map(c => ({ ...c, id: buffer(c.id) })) };
    }
    static parseRequestOptionsFromJSON(o) {
      return { ...o, challenge: buffer(o.challenge), allowCredentials: (o.allowCredentials || []).map(c => ({ ...c, id: buffer(c.id) })) };
    }
  }
  like(PublicKeyCredential, CredentialBase);

  const list = (l, name) => Array.from(l || []).filter(c => c.type === 'public-key').map(c => given(c.id, name));
  const wanted = (create, o) => {
    if (!o || typeof o !== 'object') throw new TypeError('publicKey is missing');
    const what = { op: create ? 'create' : 'get', challenge: given(o.challenge, 'challenge'), timeout: Number(o.timeout) || 0 };
    if (!create) return { ...what, rp: o.rpId === undefined ? null : String(o.rpId), list: list(o.allowCredentials, 'id'), listed: Array.from(o.allowCredentials || []).length > 0, verify: String(o.userVerification || 'preferred') };
    if (!o.rp || !o.user || !o.pubKeyCredParams) throw new TypeError('rp, user and pubKeyCredParams are needed');
    const s = o.authenticatorSelection || {}, params = Array.from(o.pubKeyCredParams);
    return { ...what, rp: o.rp.id === undefined ? null : String(o.rp.id), rpName: String(o.rp.name ?? ''),
      user: given(o.user.id, 'user.id'), name: String(o.user.name ?? ''), display: String(o.user.displayName ?? ''),
      algs: params.length ? params.filter(p => p.type === 'public-key').map(p => Number(p.alg)) : [-7, -257],
      list: list(o.excludeCredentials, 'id'), verify: String(s.userVerification || 'preferred'),
      keep: String(s.residentKey || (s.requireResidentKey ? 'required' : 'discouraged')), where: String(s.authenticatorAttachment || '') };
  };
  const go = async (create, options) => {
    const signal = options.signal;
    if (signal) signal.throwIfAborted();
    if (options.mediation === 'conditional') throw new DOMException('Not available here', 'NotSupportedError');
    const what = wanted(create, options.publicKey), answer = ask(what);
    let stop;
    const stopped = new Promise((_, no) => { stop = () => { ask({ op: 'cancel', which: what.n }); no(signal.reason); }; });
    if (signal) signal.addEventListener('abort', stop);
    try {
      const a = await (signal ? Promise.race([answer, stopped]) : answer);
      if (a.error) throw a.error === 'TypeError' ? new TypeError(a.words) : new DOMException(a.words, a.error);
      const results = create && options.publicKey.extensions && options.publicKey.extensions.credProps ? { credProps: { rk: a.kept } } : {};
      return new PublicKeyCredential(made, a, results);
    } finally { if (signal) signal.removeEventListener('abort', stop); }
  };

  const old = navigator.credentials, before = name => old && typeof old[name] === 'function' ? old[name].bind(old) : async () => null;
  const [oldCreate, oldGet] = [before('create'), before('get')];
  const mine = {
    create(options) { return options && options.publicKey !== undefined ? go(true, options) : oldCreate(options); },
    get(options) { return options && options.publicKey !== undefined ? go(false, options) : oldGet(options); },
  };
  const box = old || { store: async c => c, preventSilentAccess: async () => undefined };
  for (const k in mine) Object.defineProperty(box, k, { value: mine[k], writable: true, configurable: true, enumerable: true });
  if (!old) Object.defineProperty(Navigator.prototype, 'credentials', { get: () => box, configurable: true, enumerable: true });
  const names = { PublicKeyCredential, AuthenticatorResponse, AuthenticatorAttestationResponse, AuthenticatorAssertionResponse };
  if (!window.Credential) names.Credential = CredentialBase;
  for (const k in names) Object.defineProperty(window, k, { value: names[k], writable: true, configurable: true });
})
