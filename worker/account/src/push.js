// Push: wakes closed Android phones when there is news. One Durable Object
// keeps the address Google's push service gave each phone, and nothing else
// about it. A push is empty: the phone then asks GET /v1/notices as its own
// job does twice a day, so what is meant for whom is decided in one place.
//
// The messages are Web Push (RFC 8030), signed with a key of our own that
// this object makes once (VAPID, RFC 8292). No Firebase project is needed.

import { DurableObject } from 'cloudflare:workers';
import { sendNews } from './notices.js';
import { HttpError, RateLimit, b64url, clientIP, enc, json, now, readJSON } from './util.js';

const service = 'https://fcm.googleapis.com';
const hour = 60 * 60 * 1000;
const day = 24 * hour;

/** A free Worker makes 50 requests to other servers in one run. */
export const atOnce = 40;
const maxPhones = 20000;
const maxTries = 5;

/** A phone tells its address again every week its app is opened. */
export const keptDays = 90;

/** The site keeps release data for 5 minutes, so a new one shows up late. */
export const looks = 8;
const lookEvery = 60 * 1000;

const tellLimit = new RateLimit(30, 10 * 60 * 1000);
const lookLimit = new RateLimit(5, 10 * 60 * 1000);

export class Push extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec('CREATE TABLE IF NOT EXISTS phones (address TEXT PRIMARY KEY, updates INTEGER NOT NULL, dev INTEGER NOT NULL, at INTEGER NOT NULL)');
    this.sql.exec('CREATE TABLE IF NOT EXISTS queue (address TEXT PRIMARY KEY, tries INTEGER NOT NULL DEFAULT 0)');
  }

  /** The key messages are signed with, made at the first ask. */
  async keys() {
    let kept = await this.ctx.storage.get('key');
    if (!kept) {
      const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
      kept = {
        secret: await crypto.subtle.exportKey('jwk', pair.privateKey),
        open: b64url(await crypto.subtle.exportKey('raw', pair.publicKey)),
      };
      // Another ask may have made one meanwhile, and the first one counts.
      const first = await this.ctx.storage.get('key');
      if (first) return first;
      await this.ctx.storage.put('key', kept);
    }
    return kept;
  }

  async key() {
    return (await this.keys()).open;
  }

  /**
   * Keeps a phone's address, or false when it belongs to another key. Past the
   * most it holds, a phone is left to its own checks.
   */
  async tell({ address, key, updates, dev }) {
    if (key !== (await this.key())) return false;
    this.sql.exec('DELETE FROM phones WHERE at < ?', now() - keptDays * day);
    if (this.sql.exec('SELECT COUNT(*) AS n FROM phones').one().n >= maxPhones) return true;
    this.sql.exec('INSERT OR REPLACE INTO phones (address, updates, dev, at) VALUES (?, ?, ?, ?)', address, updates ? 1 : 0, dev ? 1 : 0, now());
    return true;
  }

  async forget(address) {
    this.sql.exec('DELETE FROM phones WHERE address = ?', address);
    this.sql.exec('DELETE FROM queue WHERE address = ?', address);
  }

  /** Wakes every phone that wants to hear of this: news, a release or a dev build. */
  async wake(about) {
    const who = { news: '1', latest: 'updates = 1', dev: 'updates = 1 AND dev = 1' }[about];
    this.sql.exec(`INSERT OR IGNORE INTO queue (address) SELECT address FROM phones WHERE ${who}`);
    if (this.waiting()) await this.ctx.storage.setAlarm(now());
  }

  /** Asks the update site for a new version, until it has one. */
  async look() {
    await this.ctx.storage.put({ looks, lookAt: 0 });
    await this.ctx.storage.setAlarm(now());
  }

  waiting() {
    return this.sql.exec('SELECT COUNT(*) AS n FROM queue').one().n;
  }

  async alarm() {
    const { storage } = this.ctx;
    const left = (await storage.get('looks')) ?? 0;
    if (left > 0 && ((await storage.get('lookAt')) ?? 0) <= now()) {
      const found = await sendNews(this.env, { look: true, wake: (about) => this.wake(about) });
      await storage.put({ looks: found ? 0 : left - 1, lookAt: now() + lookEvery });
    }
    const failed = await this.send();
    // Read again: more may have come while this was waiting for answers.
    const next = [];
    if ((await storage.get('looks')) > 0) next.push(await storage.get('lookAt'));
    if (this.waiting()) next.push(now() + (failed ? 60 * 1000 : 1000));
    if (next.length) await storage.setAlarm(Math.max(Math.min(...next), now()));
  }

  /**
   * Rings at one device now, for its phone's sake: no queue, and no use in
   * coming late. 'gone' when the address leads nowhere any more.
   */
  async ring(address) {
    try {
      const status = await this.post(address, await this.sign(), { ttl: '60', topic: 'door' });
      if (status === 404 || status === 410) return 'gone';
      return status >= 200 && status < 300 ? 'rung' : 'failed';
    } catch {
      return 'failed';
    }
  }

  async post(address, authorization, headers) {
    const r = await fetch(`${service}/fcm/send/${address}`, {
      method: 'POST',
      headers: { authorization, urgency: 'high', ...headers },
      signal: AbortSignal.timeout(10000),
    });
    await r.body?.cancel();
    return r.status;
  }

  /** Sends to the next phones. True when some have to be tried again. */
  async send() {
    const batch = this.sql.exec('SELECT address, tries FROM queue ORDER BY tries LIMIT ?', atOnce).toArray();
    if (!batch.length) return false;
    const authorization = await this.sign();
    let failed = false;
    await Promise.all(batch.map(async ({ address, tries }) => {
      let status = 0;
      try {
        status = await this.post(address, authorization, { ttl: String(day / 1000), topic: 'news' });
      } catch { /* tried again */ }
      // The app is gone from that phone, or it has a newer address.
      if (status === 404 || status === 410) return this.forget(address);
      const again = (status === 0 || status === 429 || status >= 500) && tries + 1 < maxTries;
      if (again) {
        failed = true;
        this.sql.exec('UPDATE queue SET tries = tries + 1 WHERE address = ?', address);
        return;
      }
      if (status < 200 || status >= 300) console.error('push refused', status);
      this.sql.exec('DELETE FROM queue WHERE address = ?', address);
    }));
    return failed;
  }

  async sign() {
    const { secret, open } = await this.keys();
    const part = (value) => b64url(enc.encode(JSON.stringify(value)));
    const text = `${part({ typ: 'JWT', alg: 'ES256' })}.${part({ aud: service, exp: Math.floor((now() + 12 * hour) / 1000), sub: 'https://otakase.com' })}`;
    const key = await crypto.subtle.importKey('jwk', secret, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
    const signature = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, enc.encode(text));
    return `vapid t=${text}.${b64url(signature)}, k=${open}`;
  }
}

/** It becomes part of an address on Google's server, so nothing else fits in. */
export const isAddress = (address) => typeof address === 'string' && /^[A-Za-z0-9_:-]{20,400}$/.test(address);

export const push = (env) => env.PUSH.get(env.PUSH.idFromName('push'));

/**
 * /v1/push, no sign-in: GET is the key a phone asks Google for an address
 * with, POST {address, key, updates, dev} keeps that address and
 * {address, off: true} forgets it.
 */
export async function pushRoute(request, env) {
  if (!tellLimit.allow(clientIP(request))) throw new HttpError(429, 'Too many tries. Wait a few minutes.');
  if (request.method === 'GET') return json({ key: await push(env).key() });
  if (request.method !== 'POST') throw new HttpError(404, 'not found');
  const { address, key, updates, dev, off } = await readJSON(request);
  if (!isAddress(address)) throw new HttpError(400, 'bad address');
  if (off === true) await push(env).forget(address);
  else if (!(await push(env).tell({ address, key, updates: updates === true, dev: dev === true }))) throw new HttpError(409, 'That key is over.');
  return json({ ok: true });
}

/**
 * POST /v1/release: something was published, says the release workflow. It
 * only makes the server ask the update site, so anybody may say it.
 */
export async function released(request, env) {
  if (!lookLimit.allow(clientIP(request))) throw new HttpError(429, 'Too many tries. Wait a few minutes.');
  await push(env).look();
  return json({ ok: true });
}
