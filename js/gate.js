// Sign-in for the static copy: no server and no database. The app's pages and records are published encrypted
// (scripts/build-static.mjs); the right username and password open them here, in the browser. A sign-in lasts 12 hours,
// or until 2 hours unused, like the server version.
(() => {
  'use strict';
  const STORE = 'ir_static_session', HOURS = 12, IDLE_MINUTES = 120;
  const $ = (s) => document.querySelector(s);
  const form = $('#f'), err = $('#err'), go = $('#go'), sub = $('#sub');
  const utf8 = new TextEncoder(), text = new TextDecoder();
  const bytes = (b64) => Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
  const toB64 = (u8) => btoa(String.fromCharCode(...u8));
  const show = (m) => { err.textContent = m || ''; err.hidden = !m; };

  /* the session: the key the password unlocked (never the password), kept on this device until it runs out */
  let memory = null; // used when the browser blocks storage
  const read = () => { try { return JSON.parse(localStorage.getItem(STORE)) || memory; } catch (e) { return memory; } };
  const write = (v) => { memory = v; try { if (v) localStorage.setItem(STORE, JSON.stringify(v)); else localStorage.removeItem(STORE); } catch (e) { /* storage blocked */ } };
  const live = (s) => !!s && Date.now() < s.until && Date.now() - s.seen < IDLE_MINUTES * 60000;

  window.addEventListener('beforeinstallprompt', (e) => { e.preventDefault(); window.__irInstall = e; });
  if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => {});

  const get = async (file) => { const r = await fetch(file, { cache: 'no-cache' }); if (!r.ok) throw new Error(file + ' ' + r.status); return r; };
  const aes = (raw) => crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['decrypt']);
  const unseal = async (key, sealed) => new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: sealed.slice(0, 12) }, key, sealed.slice(12)));
  async function derive(vault, username, password) {
    const base = await crypto.subtle.importKey('raw', utf8.encode(username.trim().toLowerCase() + '\n' + password), 'PBKDF2', false, ['deriveBits']);
    return new Uint8Array(await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt: bytes(vault.salt), iterations: vault.iterations }, base, 256));
  }
  // the account this key opens, or null; usernames are not readable without the password
  async function account(vault, raw) {
    const key = await aes(raw);
    for (const entry of vault.users) {
      try { return JSON.parse(text.decode(await unseal(key, bytes(entry)))); } catch (e) { /* someone else's entry */ }
    }
    return null;
  }

  async function start(vault, who) {
    const { appKey, ...user } = who;
    const app = JSON.parse(text.decode(await unseal(await aes(bytes(appKey)), new Uint8Array(await (await get(vault.app)).arrayBuffer()))));
    // the app's own look replaces the sign-in page's
    await new Promise((ok) => { const l = Object.assign(document.createElement('link'), { rel: 'stylesheet', href: 'css/styles.css', onload: ok, onerror: ok }); document.head.appendChild(l); });
    $('#gate-css').remove();
    document.title = app.title;
    document.body.innerHTML = app.body;
    let leaving = false;
    const signOut = () => { if (leaving) return; leaving = true; write(null); location.replace(location.pathname); };
    window.IR_LOGIN = { user, until: new Date(read().until).toISOString(), idleMinutes: IDLE_MINUTES, signOut };
    // in order, each one ready before the next, as the page would load them
    for (const code of app.scripts) {
      await new Promise((ok, fail) => {
        const url = URL.createObjectURL(new Blob([code], { type: 'text/javascript' }));
        const el = Object.assign(document.createElement('script'), { src: url, onload: () => { URL.revokeObjectURL(url); ok(); }, onerror: fail });
        document.body.appendChild(el);
      });
    }
    // still signed in? Using the app counts; a sign-out in another tab counts too.
    const check = () => { if (!live(read())) signOut(); };
    const used = () => { const s = read(); if (!live(s)) return signOut(); if (Date.now() - s.seen > 30000) write({ ...s, seen: Date.now() }); };
    ['pointerdown', 'keydown'].forEach((t) => document.addEventListener(t, used, true));
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') check(); });
    window.addEventListener('storage', (e) => { if (e.key === STORE && !e.newValue) { memory = null; signOut(); } });
    setInterval(check, 60000);
  }

  (async () => {
    if (!window.crypto || !crypto.subtle) return show('This page needs a secure (https) address to sign in.');
    let vault;
    try { vault = await (await get('vault.json')).json(); } catch (e) { return show('No connection. Check your network and reload this page.'); }
    const saved = read();
    if (live(saved)) {
      sub.textContent = 'Opening…';
      try {
        const who = await account(vault, bytes(saved.key));
        if (who) { write({ ...saved, seen: Date.now() }); await start(vault, who); return; }
      } catch (e) { console.error(e); }
      sub.textContent = 'Please sign in again.';
    }
    write(null);
    go.disabled = false;
    $('#user').focus();
    form.addEventListener('submit', async (e) => {
      e.preventDefault(); show('');
      const u = $('#user').value.trim(), pw = $('#pw').value;
      if (!u || !pw) return show('Enter your username and password.');
      go.disabled = true; go.textContent = 'Signing in…';
      const again = (m) => { go.disabled = false; go.textContent = 'Sign in'; show(m); };
      try {
        const raw = await derive(vault, u, pw);
        const who = await account(vault, raw);
        if (!who) { $('#pw').value = ''; $('#pw').focus(); return again('Wrong username or password'); }
        const now = Date.now();
        write({ key: toB64(raw), until: now + HOURS * 3600000, seen: now });
        await start(vault, who);
      } catch (x) { console.error(x); again('Could not open the app. Check your network, reload and try again.'); }
    });
  })();
})();
