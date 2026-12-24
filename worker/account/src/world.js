// World: one Durable Object that every app on screen keeps a WebSocket to,
// so what the owner does reaches all of them within a second. No sign-in is
// needed and nothing about who connects is kept: the hub only knows how many
// sockets are open. They hibernate, so an idle connection costs nothing and
// pings are answered without waking the hub.

import { DurableObject } from 'cloudflare:workers';
import { authorize } from './sessions.js';
import { HttpError, json, errorResponse, readJSON, now, RateLimit, clientIP } from './util.js';

const hour = 60 * 60 * 1000;
export const maxHours = 14 * 24;
export const maxText = 200;
export const maxStrokes = 80;
/** Coordinates of a whole drawing, two for each point. */
export const maxNumbers = 6000;

/** Cloudflare lets one object hold 32,768 sockets. */
const maxApps = 30000;
const maxBody = 48 * 1024;

// People behind one mobile network share an address, so this is wide.
const connectLimit = new RateLimit(120, 10 * 60 * 1000);

export class World extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'));
  }

  async fetch() {
    if (this.apps() >= maxApps) return errorResponse(503, 'Full. Try again later.');
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server);
    server.send(JSON.stringify({ t: 'world', message: await this.message() }));
    return new Response(null, { status: 101, webSocket: client });
  }

  apps() {
    return this.ctx.getWebSockets().filter((ws) => ws.readyState === WebSocket.OPEN).length;
  }

  /** The message that still stands, or null. */
  async message() {
    const kept = await this.ctx.storage.get('message');
    if (kept && kept.until > now()) return kept;
    if (kept) await this.ctx.storage.delete('message');
    return null;
  }

  async state() {
    return { apps: this.apps(), message: await this.message() };
  }

  /** Puts message in every app, or takes the last one back with null. */
  async say(message) {
    if (message) await this.ctx.storage.put('message', message);
    else await this.ctx.storage.delete('message');
    const text = JSON.stringify({ t: 'world', message });
    for (const ws of this.ctx.getWebSockets()) {
      try { ws.send(text); } catch { /* closing */ }
    }
    return this.state();
  }

  /** Apps have nothing to say here, and every word would wake the hub. */
  webSocketMessage(ws) {
    ws.close(1008, 'listen only');
  }
}

const world = (env) => env.WORLD.get(env.WORLD.idFromName('world'));

/** GET /world: the connection of an app. */
export function joinWorld(request, env) {
  if (request.headers.get('upgrade') !== 'websocket') throw new HttpError(426, 'websocket only');
  if (!connectLimit.allow(clientIP(request))) throw new HttpError(429, 'Too many tries. Wait a few minutes.');
  return world(env).fetch(new Request('https://world/', { headers: { upgrade: 'websocket' } }));
}

/** Only the owner's account, whatever roles others have. */
async function requireOwner(request, env) {
  const auth = await authorize(request, env);
  const owner = env.ADMIN_DISCORD_ID && await env.DB.prepare(
    "SELECT 1 AS ok FROM identities i JOIN accounts a ON a.id = i.account_id WHERE i.account_id = ? AND i.provider = 'discord' AND i.provider_user_id = ? AND a.banned = 0",
  ).bind(auth.account, env.ADMIN_DISCORD_ID).first('ok');
  if (!owner) throw new HttpError(403, 'Only the owner can do this.');
}

/**
 * A drawing as {brush, strokes}: each stroke is a flat list x, y, x, y in
 * thousandths of the board's width, brush is how wide it is in the same.
 */
function readDrawing(value) {
  if (value === undefined || value === null) return null;
  const { brush, strokes } = value;
  const whole = (n) => Number.isInteger(n) && n >= 0 && n <= 4000;
  if (!Array.isArray(strokes) || !strokes.length || strokes.length > maxStrokes || !whole(brush) || brush < 5 || brush > 400) {
    throw new HttpError(400, 'That drawing is too big.');
  }
  let numbers = 0;
  for (const s of strokes) {
    if (!Array.isArray(s) || s.length < 2 || s.length % 2 || !s.every(whole)) throw new HttpError(400, 'bad drawing');
    numbers += s.length;
  }
  if (numbers > maxNumbers) throw new HttpError(400, 'That drawing is too big.');
  return { brush, strokes };
}

/**
 * /owner/world: GET counts the open apps and shows the message that stands,
 * POST sends one, DELETE takes it back.
 */
export async function ownerWorld(request, env) {
  await requireOwner(request, env);
  if (request.method === 'GET') return json(await world(env).state());
  if (request.method === 'DELETE') return json(await world(env).say(null));
  if (request.method !== 'POST') throw new HttpError(404, 'not found');
  const body = await readJSON(request, maxBody);
  const text = String(body.text ?? '').replace(/[\u0000-\u0009\u000b-\u001f\u007f]/g, '').trim();
  if ([...text].length > maxText) throw new HttpError(400, `A message has at most ${maxText} letters.`);
  const drawing = readDrawing(body.drawing);
  if (!text && !drawing) throw new HttpError(400, 'Write or draw something first.');
  const hours = Math.min(Math.max(Math.round(Number(body.hours) || 24), 1), maxHours);
  const at = now();
  return json(await world(env).say({
    id: crypto.randomUUID(),
    text,
    ...(drawing ? { drawing } : {}),
    at,
    until: at + hours * hour,
  }));
}
