import { runInDurableObject } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { call, callJSON, fakeOutside, signedIn } from './helpers.js';
import { maxNumbers, maxStrokes, maxText } from '../src/world.js';

const users = {
  boss: { id: '111111111111111111', username: 'boss' },
  alice: { id: '222222222222222222', username: 'alice' },
};
const open = [];

/** An app on screen, without a sign-in. */
async function app(path = '/world') {
  const r = await call(path, { headers: { upgrade: 'websocket' } });
  expect(r.status).toBe(101);
  const ws = r.webSocket;
  const heard = [];
  const waiting = [];
  ws.addEventListener('message', (e) => {
    if (waiting.length) waiting.shift()(e.data);
    else heard.push(e.data);
  });
  ws.accept();
  open.push(ws);
  const next = () => (heard.length ? Promise.resolve(heard.shift()) : new Promise((resolve, reject) => {
    waiting.push(resolve);
    setTimeout(() => reject(new Error('heard nothing')), 2000);
  }));
  return { ws, raw: next, next: async () => JSON.parse(await next()) };
}

let boss;
const owner = (method, body, token = boss.access_token) => callJSON('/owner/world', { method, body, token });

beforeEach(async () => {
  fakeOutside({ users });
  boss = await signedIn('discord', 'boss');
});
afterEach(async () => {
  for (const ws of open.splice(0)) ws.close();
  await runInDurableObject(env.WORLD.get(env.WORLD.idFromName('world')), (_, state) => {
    for (const ws of state.getWebSockets()) ws.close();
    return state.storage.deleteAll();
  });
  vi.restoreAllMocks();
});

describe('the world', () => {
  it('hears a message at once and shows it to apps opened later', async () => {
    const first = await app();
    expect(await first.next()).toEqual({ t: 'world', message: null });
    const fallback = await app('/account/world');
    await fallback.next();
    const sent = await owner('POST', { text: ' Happy New Year ', hours: 2 });
    expect(sent.status).toBe(200);
    expect(sent.body.apps).toBe(2);
    expect(sent.body.message).toMatchObject({ text: 'Happy New Year' });
    expect(sent.body.message.until - sent.body.message.at).toBe(2 * 60 * 60 * 1000);
    expect((await first.next()).message).toEqual(sent.body.message);
    expect((await fallback.next()).message).toEqual(sent.body.message);
    const later = await app();
    expect((await later.next()).message.id).toBe(sent.body.message.id);
  });

  it('carries a drawing as it was sent', async () => {
    const a = await app();
    await a.next();
    const drawing = { brush: 80, strokes: [[10, 20, 500, 900], [40, 40]] };
    expect((await owner('POST', { drawing })).status).toBe(200);
    expect((await a.next()).message).toMatchObject({ text: '', drawing });
  });

  it('takes a message back', async () => {
    const a = await app();
    await a.next();
    await owner('POST', { text: 'Oops' });
    await a.next();
    expect((await owner('DELETE')).body.message).toBeNull();
    expect((await a.next()).message).toBeNull();
    expect((await owner('GET')).body).toEqual({ apps: 1, message: null });
  });

  it('forgets a message whose time is over', async () => {
    await owner('POST', { text: 'Tonight', hours: 1 });
    vi.spyOn(Date, 'now').mockReturnValue(Date.now() + 61 * 60 * 1000);
    expect((await (await app()).next()).message).toBeNull();
  });

  it('listens to the owner only', async () => {
    const alice = await signedIn('discord', 'alice');
    await env.DB.prepare("UPDATE accounts SET role = 'admin' WHERE id = ?").bind(alice.account.id).run();
    for (const method of ['GET', 'POST', 'DELETE']) {
      expect((await callJSON('/owner/world', { method, body: method === 'POST' ? { text: 'Hi' } : undefined })).status).toBe(401);
      expect((await owner(method, method === 'POST' ? { text: 'Hi' } : undefined, alice.access_token)).status).toBe(403);
    }
    await env.DB.prepare('UPDATE accounts SET banned = 1 WHERE id = ?').bind(boss.account.id).run();
    expect((await owner('GET')).status).toBe(403);
  });

  it('refuses what no app could draw', async () => {
    const bad = [
      {},
      { text: '   ' },
      { text: 'x'.repeat(maxText + 1) },
      { drawing: { brush: 80, strokes: [] } },
      { drawing: { brush: 80, strokes: [[1, 2, 3]] } },
      { drawing: { brush: 80, strokes: [[1, 'a']] } },
      { drawing: { brush: 80, strokes: [[1, 5000]] } },
      { drawing: { brush: 0, strokes: [[1, 2]] } },
      { drawing: { brush: 80, strokes: Array(maxStrokes + 1).fill([1, 2]) } },
      { drawing: { brush: 80, strokes: [Array(maxNumbers + 2).fill(1)] } },
      { drawing: 'x' },
    ];
    for (const body of bad) expect((await owner('POST', body)).status, JSON.stringify(body).slice(0, 80)).toBe(400);
    expect((await owner('GET')).body.message).toBeNull();
  });

  it('answers pings and hangs up on anything else', async () => {
    expect((await call('/world')).status).toBe(426);
    const a = await app();
    await a.next();
    a.ws.send('ping');
    expect(await a.raw()).toBe('pong');
    const closed = new Promise((resolve) => a.ws.addEventListener('close', (e) => resolve(e.code)));
    a.ws.send('{"t":"to"}');
    expect(await closed).toBe(1008);
  });

  it('stops one address that connects without end', async () => {
    const headers = { upgrade: 'websocket', 'cf-connecting-ip': '10.9.9.9' };
    let last;
    for (let i = 0; i < 121; i++) {
      last = await call('/world', { headers });
      if (last.webSocket) { last.webSocket.accept(); last.webSocket.close(); }
    }
    expect(last.status).toBe(429);
  });
});
