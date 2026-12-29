// AccountHub: one Durable Object per account. Every signed-in device on
// screen keeps a WebSocket to it. The sockets hibernate, so an idle
// connection costs nothing and pings are answered without waking the hub.
//
// The hub tells devices when synced data changed, carries phone remote and
// Play on messages between devices on any network, keeps the inbox (airing
// alerts, shared titles, support replies) until a device takes it, and
// passes playback heartbeats on to the Discord bot.
//
// It also keeps the push address of each closed TV that may open itself, and
// rings there when a phone of the account wants to play on it.
//
// For Lit windows it knows what plays on its devices while it plays, tells
// the hubs of friends, and who sits down with whom.

import { DurableObject } from 'cloudflare:workers';
import { isAddress, keptDays, push } from './push.js';
import { applyPush } from './sync.js';
import { HttpError, RateLimit, json, errorResponse, now, readJSON } from './util.js';
import { cleanPlaying, dropWindows, friendOf, hubOf, neighbours, windowOf, windowsAt } from './windows.js';

export const maxMessage = 64 * 1024;
export const maxInbox = 50;
export const inboxTTL = 14 * 24 * 60 * 60 * 1000;
const heartbeatEvery = 20 * 1000;

export class AccountHub extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'));
    this.lastBeat = new Map();
    // A player tells of every pause and jump, so the first is wide.
    this.lights = new RateLimit(60, 60 * 1000);
    this.knocks = new RateLimit(1, 15 * 1000);
    this.rings = new RateLimit(6, 60 * 1000);
    this.turn = Promise.resolve();
  }

  async fetch(request) {
    const url = new URL(request.url);
    const account = request.headers.get('x-account') || '';
    try {
      switch (url.pathname) {
        case '/live': return this.connect(request, account);
        case '/sync': {
          const body = await readJSON(request, 2 * 1024 * 1024);
          const result = await applyPush(this.env, account, body.docs);
          if (!result.changed) return json(result);
          this.broadcast({ t: 'sync', v: result.version, from: body.device }, body.device);
          for (const doc of body.docs) {
            if (doc.kind === 'profile' && doc.fields._deleted === true) await dropWindows(this.env, account, doc.profile);
          }
          return json(result);
        }
        case '/notify': {
          const msg = await readJSON(request, maxMessage);
          this.broadcast(msg, msg.from);
          return json({ ok: true });
        }
        case '/kick': {
          const { device, all } = await readJSON(request);
          if (all) {
            for (const ws of this.ctx.getWebSockets()) ws.close(4001, 'removed');
            await this.ctx.storage.deleteAll();
            return json({ ok: true });
          }
          for (const ws of this.ctx.getWebSockets(device)) ws.close(4001, 'removed');
          await this.ctx.storage.delete(`door:${device}`);
          this.broadcast({ t: 'devices' });
          return json({ ok: true });
        }
        case '/door': {
          const door = await readJSON(request, 2048);
          if (door.off) await this.ctx.storage.delete(`door:${door.device}`);
          else await this.ctx.storage.put(`door:${door.device}`, { address: door.address, remote: door.remote, at: now() });
          return json({ ok: true });
        }
        case '/ring': return json({ ring: await this.ring((await readJSON(request, 2048)).remote) });
        case '/inbox': {
          const { item } = await readJSON(request, 8192);
          return json(await this.addInbox(item));
        }
        case '/online': return json({ online: this.online() });
        default: return errorResponse(404, 'not found');
      }
    } catch (e) {
      if (e instanceof HttpError) return errorResponse(e.status, e.message, e.extra);
      throw e;
    }
  }

  async connect(request, account) {
    if (request.headers.get('upgrade') !== 'websocket') return errorResponse(426, 'websocket only');
    const device = request.headers.get('x-device') || '';
    const info = {
      account,
      device,
      name: request.headers.get('x-name') || 'Device',
      tv: request.headers.get('x-tv') === '1',
      discord: request.headers.get('x-discord') || '',
      os: request.headers.get('x-os') || '',
      remote: request.headers.get('x-remote') || '',
      host: request.headers.get('x-host') === '1',
    };
    // One socket per device: a reconnect replaces the old one and keeps what
    // it plays and where it sits.
    for (const old of this.ctx.getWebSockets(device)) {
      const { lit, sits } = old.deserializeAttachment() ?? {};
      if (lit) info.lit = lit;
      if (sits) info.sits = sits;
      old.close(4000, 'replaced');
    }
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server, [device]);
    server.serializeAttachment(info);
    server.send(JSON.stringify({ t: 'hello', device, online: this.online(), windows: await windowsAt(this.env, account) }));
    const inbox = await this.inbox();
    if (inbox.length) server.send(JSON.stringify({ t: 'inbox', items: inbox }));
    this.broadcast({ t: 'presence', online: this.online() }, device);
    return new Response(null, { status: 101, webSocket: client });
  }

  /** The connected devices, not counting the socket gone or closing ones. */
  online(gone) {
    const seen = new Map();
    for (const ws of this.ctx.getWebSockets()) {
      if (ws === gone || ws.readyState !== WebSocket.OPEN) continue;
      const a = ws.deserializeAttachment();
      if (a && !seen.has(a.device)) seen.set(a.device, { device: a.device, name: a.name, tv: a.tv, os: a.os, remote: a.remote, host: a.host });
    }
    return [...seen.values()];
  }

  /** Sends msg to every socket except the one of device skip. */
  broadcast(msg, skip) {
    const text = JSON.stringify(msg);
    for (const ws of this.ctx.getWebSockets()) {
      const a = ws.deserializeAttachment();
      if (skip && a && a.device === skip) continue;
      try { ws.send(text); } catch { /* closing */ }
    }
  }

  async webSocketMessage(ws, message) {
    if (typeof message !== 'string' || message.length > maxMessage) return;
    let msg;
    try { msg = JSON.parse(message); } catch { return; }
    if (!msg || typeof msg !== 'object') return;
    const me = ws.deserializeAttachment();
    if (!me) return;
    switch (msg.t) {
      case 'to': {
        // Phone remote, Play on, send to device, now-playing status.
        const targets = typeof msg.to === 'string' ? this.ctx.getWebSockets(msg.to) : [];
        if (!targets.length) {
          ws.send(JSON.stringify({ t: 'offline', to: msg.to, id: msg.id }));
          return;
        }
        const out = JSON.stringify({ t: 'msg', from: me.device, from_name: me.name, from_tv: me.tv, id: msg.id, m: msg.m });
        for (const t of targets) try { t.send(out); } catch { /* closing */ }
        return;
      }
      case 'presence':
        ws.send(JSON.stringify({ t: 'presence', online: this.online() }));
        return;
      case 'ack': {
        const ids = new Set(Array.isArray(msg.ids) ? msg.ids : []);
        const box = (await this.inbox()).filter((it) => !ids.has(it.id));
        await this.ctx.storage.put('inbox', box);
        return;
      }
      case 'hb':
        await this.heartbeat(me, msg.body);
        return;
      case 'window':
        await this.inTurn(() => this.light(ws, msg.profile, cleanPlaying(msg.playing)));
        return;
      case 'sit':
        await this.inTurn(() => this.sit(ws, msg.profile, msg.id));
        return;
      case 'knock':
      case 'wave':
        await this.knock(me, msg.t, msg.profile, msg.id);
        return;
      default:
    }
  }

  async webSocketClose(ws) {
    const me = ws.deserializeAttachment();
    // The device is still online when a newer connection replaced this one.
    if (!me) return;
    this.broadcast({ t: 'presence', online: this.online(ws) }, me.device);
    if (this.online(ws).some((d) => d.device === me.device)) return;
    await this.inTurn(async () => {
      await this.light(ws, '', null);
      await this.sit(ws, '', '');
    });
  }

  async webSocketError(ws) {
    await this.webSocketClose(ws);
  }

  /**
   * Has the closed TV with this remote id open the app: 'rung', 'failed', or
   * 'none' when it never said that it can, or can't any more.
   */
  async ring(remote) {
    if (!this.rings.allow(remote)) throw new HttpError(429, 'Too many tries. Wait a minute.');
    const doors = await this.ctx.storage.list({ prefix: 'door:' });
    for (const [key, door] of doors) {
      if (door.remote !== remote) continue;
      const answer = now() - door.at > keptDays * 24 * 60 * 60 * 1000 ? 'gone' : await push(this.env).ring(door.address);
      if (answer !== 'gone') return answer;
      await this.ctx.storage.delete(key);
    }
    return 'none';
  }

  async inbox() {
    const box = (await this.ctx.storage.get('inbox')) || [];
    const fresh = box.filter((it) => now() - it.at < inboxTTL);
    if (fresh.length !== box.length) await this.ctx.storage.put('inbox', fresh);
    return fresh;
  }

  async addInbox(item) {
    if (!item || typeof item !== 'object') throw new HttpError(400, 'bad item');
    const stored = { ...item, id: crypto.randomUUID(), at: now() };
    const box = [...(await this.inbox()), stored].slice(-maxInbox);
    await this.ctx.storage.put('inbox', box);
    this.broadcast({ t: 'inbox', items: [stored] });
    return { id: stored.id, delivered: this.online().length };
  }

  // ---- Lit windows ---------------------------------------------------------
  // What a device plays (`lit`) and whom it sits with (`sits`) hang on its
  // socket, so both are gone with it and outlast the hub's sleep.

  /** Runs work after what came before, so a pause can't overtake its play. */
  inTurn(work) {
    this.turn = this.turn.then(work).catch((e) => console.error('lit windows', e && e.message));
    return this.turn;
  }

  /** What plays here now, newest first: {id, playing, at} with the window's id. */
  lit(gone) {
    return this.ctx.getWebSockets()
      .filter((ws) => ws !== gone && ws.readyState === WebSocket.OPEN)
      .map((ws) => ws.deserializeAttachment()?.lit)
      .filter(Boolean)
      .sort((a, b) => b.at - a.at);
  }

  /** A device tells what it plays; only an open window lets it out. */
  async light(ws, profile, playing) {
    const { account, device, lit: before } = ws.deserializeAttachment();
    if (!playing && !before) return;
    if (playing && !this.lights.allow(device)) return;
    const own = playing ? await windowOf(this.env, account, profile) : null;
    const lit = own?.open ? { id: own.id, playing, at: now() } : undefined;
    ws.serializeAttachment({ ...ws.deserializeAttachment(), lit });
    if (before && before.id !== lit?.id) await this.show(account, before.id, ws);
    if (lit) await this.show(account, lit.id);
  }

  /** Shows a window's light, or that it went out, to everyone who sees it. */
  async show(account, id, gone) {
    const light = this.lit(gone).find((l) => l.id === id);
    await this.toHomes(account, await neighbours(this.env, id), { t: 'window', id, playing: light?.playing ?? null });
  }

  /** The curtain closes on whatever plays. */
  async draw(id) {
    for (const ws of this.ctx.getWebSockets()) {
      const me = ws.deserializeAttachment();
      if (me?.lit?.id !== id) continue;
      ws.serializeAttachment({ ...me, lit: undefined });
      await this.show(me.account, id);
    }
  }

  async toHomes(account, homes, msg) {
    await Promise.all(homes.map((home) => (home === account ? this : hubOf(this.env, home)).broadcast(msg)));
  }

  /** Sits down with a friend, or gets up again without an id. */
  async sit(ws, profile, id) {
    const { account, sits } = ws.deserializeAttachment();
    if (sits && sits.id !== id) {
      ws.serializeAttachment({ ...ws.deserializeAttachment(), sits: undefined });
      await this.toHomes(account, [sits.home], { t: 'guest', id: sits.id, guest: sits.guest, here: false });
    }
    if (!id || sits?.id === id) return;
    const friend = await friendOf(this.env, account, profile, id);
    if (!friend?.open) return;
    const { home, open, ...guest } = friend;
    ws.serializeAttachment({ ...ws.deserializeAttachment(), sits: { id, home, guest } });
    await this.toHomes(account, [home], { t: 'guest', id, guest, here: true });
  }

  /** A knock on a friend's window, or a wave back. */
  async knock({ account }, t, profile, id) {
    if (!this.knocks.allow(`${t}:${profile}:${id}`)) return;
    const friend = await friendOf(this.env, account, profile, id);
    if (!friend || (t === 'knock' && !friend.open)) return;
    const { home, open, ...from } = friend;
    await this.toHomes(account, [home], { t, id, from });
  }

  /** Passes a playback heartbeat to the Discord bot, at most every 20 s. */
  async heartbeat(me, body) {
    if (!me.discord || !this.env.BOT_URL || !this.env.BOT_SECRET || !body || typeof body !== 'object') return;
    const last = this.lastBeat.get(me.device) || 0;
    if (now() - last < heartbeatEvery) return;
    this.lastBeat.set(me.device, now());
    try {
      await fetch(`${this.env.BOT_URL}/v1/heartbeat`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-otakase-account': this.env.BOT_SECRET,
          'x-discord-user': me.discord,
          'x-otakase-device': me.device,
        },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(5000),
      });
    } catch {
      /* The bot being offline only pauses Discord watch time. */
    }
  }
}

/**
 * POST /devices/door {address, key, remote}: this TV opens the app when a push
 * comes to that address. {off: true} takes it back.
 */
export async function keepDoor(request, env, auth) {
  const { address, key, remote, off } = await readJSON(request);
  if (off !== true) {
    if (!isAddress(address) || !isRemote(remote)) throw new HttpError(400, 'bad address');
    if (key !== (await push(env).key())) throw new HttpError(409, 'That key is over.');
  }
  return askHub(env, auth, '/door', { device: auth.device, address, remote, off: off === true });
}

/** POST /devices/ring {remote}: a phone wants the closed TV to open the app. */
export async function ringDoor(request, env, auth) {
  const { remote } = await readJSON(request);
  if (!isRemote(remote)) throw new HttpError(400, 'bad device');
  return askHub(env, auth, '/ring', { remote });
}

const isRemote = (remote) => typeof remote === 'string' && /^[A-Za-z0-9_-]{1,64}$/.test(remote);

const askHub = (env, auth, path, body) => hubOf(env, auth.account).fetch(`https://hub${path}`, {
  method: 'POST',
  headers: { 'x-account': auth.account },
  body: JSON.stringify(body),
});
