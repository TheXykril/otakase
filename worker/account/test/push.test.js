import { runDurableObjectAlarm, runInDurableObject } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { call, callJSON, fakeOutside, live, signedIn } from './helpers.js';
import { atOnce, looks } from '../src/push.js';
import { fromB64url } from '../src/util.js';

const owner = '111111111111111111';
const users = { boss: { id: owner, username: 'boss' } };
const headers = { authorization: 'Bearer bot-secret' };
const release = { tag_name: 'v26.7.0', published_at: '2026-12-20T10:00:00Z' };
const dev = { tag_name: 'dev', version: '26.8.0-dev.3', published_at: '2026-12-21T10:00:00Z' };
const stub = () => env.PUSH.get(env.PUSH.idFromName('push'));
const open = [];
let keys = 0;

/** Google's push service and the update site. Returns what phones were sent. */
function outside({ files = {}, status = () => 201 } = {}) {
  const sent = [];
  const spy = fakeOutside({ users });
  const inner = spy.getMockImplementation();
  spy.mockImplementation(async (input, init) => {
    const request = new Request(input, init);
    const url = new URL(request.url);
    if (url.hostname === 'fcm.googleapis.com') {
      const address = url.pathname.split('/').pop();
      sent.push({ address, request });
      return new Response(null, { status: status(address) });
    }
    if (url.pathname.startsWith('/download/')) {
      const file = files[url.pathname.slice('/download/'.length)];
      return file ? Response.json(file) : new Response('no', { status: 404 });
    }
    return inner(input, init);
  });
  return sent;
}

const notify = (body = {}) => callJSON('/bot/notices', { method: 'POST', headers, body: { discord: owner, key: `p${++keys}`, title: 'Hello', text: 'World', ...body } });
const phone = (name) => `${name}:APA91b`.padEnd(40, 'x');
const key = async () => (await callJSON('/v1/push')).body.key;
const tell = async (name, body = {}) => callJSON('/v1/push', { method: 'POST', body: { address: phone(name), key: await key(), updates: true, dev: false, ...body } });

/** Lets the object work until nothing is left, as its alarms would in time. */
async function run(most = 25) {
  for (let i = 0; i < most; i++) {
    const left = await runInDurableObject(stub(), async (it, state) => {
      await state.storage.put('lookAt', 0);
      return it.waiting() + ((await state.storage.get('looks')) ?? 0);
    });
    if (!left) return;
    // False when the object's own alarm came first.
    if (!(await runDurableObjectAlarm(stub()))) await new Promise((done) => setTimeout(done, 20));
  }
}

/** An app on screen, and the news it hears. */
async function app() {
  const { webSocket } = await call('/world', { headers: { upgrade: 'websocket' } });
  const heard = [];
  webSocket.addEventListener('message', (e) => {
    const said = JSON.parse(e.data);
    if (said.t === 'notices') heard.push(said);
  });
  webSocket.accept();
  open.push(webSocket);
  await vi.waitFor(() => expect(heard).toHaveLength(1));
  return heard;
}

afterEach(async () => {
  for (const ws of open.splice(0)) ws.close();
  await runInDurableObject(stub(), async (_, state) => {
    await state.storage.deleteAlarm();
    state.storage.sql.exec('DELETE FROM phones');
    state.storage.sql.exec('DELETE FROM queue');
    await state.storage.put('looks', 0);
  });
  await runInDurableObject(env.WORLD.get(env.WORLD.idFromName('world')), (_, state) => state.storage.deleteAll());
  vi.restoreAllMocks();
});

describe('news over the open connection', () => {
  it('reaches open apps at once, later ones when they connect, and goes when deleted', async () => {
    const heard = await app();
    expect(heard[0]).toMatchObject({ notices: [], releases: [] });
    const { body } = await notify({ platforms: ['windows', 'tv'], from: '26.7.0' });
    await vi.waitFor(() => expect(heard).toHaveLength(2));
    expect(heard[1].notices).toMatchObject([{ id: body.notice.id, title: 'Hello', platforms: ['windows', 'tv'], from: '26.7.0', to: '' }]);
    expect((await app())[0].notices).toHaveLength(1);
    await callJSON(`/bot/notices?discord=${owner}&id=${body.notice.id}`, { method: 'DELETE', headers });
    await vi.waitFor(() => expect(heard).toHaveLength(3));
    expect(heard[2].notices).toEqual([]);
  });

  it('says nothing again when the same draft is sent twice', async () => {
    const heard = await app();
    await notify({ key: 'twice' });
    await notify({ key: 'twice' });
    await vi.waitFor(() => expect(heard).toHaveLength(2));
    expect((await app())[0].notices).toHaveLength(1);
    expect(heard).toHaveLength(2);
  });

  it('keeps a test away from everybody else', async () => {
    outside();
    const boss = await signedIn('discord', 'boss');
    const device = await live(boss.access_token);
    const heard = await app();
    await tell('a');
    expect((await notify({ test: true })).body.notice.test).toBe(true);
    await device.next((m) => m.t === 'notices');
    expect(heard).toHaveLength(1);
    expect((await app())[0].notices).toEqual([]);
    expect(await runDurableObjectAlarm(stub())).toBe(false);
    device.ws.close();
  });

  it('leaves out what has ended since', async () => {
    await notify({ days: 1 });
    expect((await app())[0].notices).toHaveLength(1);
    vi.spyOn(Date, 'now').mockReturnValue(Date.now() + 25 * 60 * 60 * 1000);
    expect((await app())[0].notices).toEqual([]);
  });
});

describe('push', () => {
  it('wakes a phone with an empty message signed by the key it knows', async () => {
    const sent = outside();
    expect((await tell('a')).status).toBe(200);
    await notify();
    await run();
    await vi.waitFor(() => expect(sent).toHaveLength(1));
    expect(sent[0].address).toBe(phone('a'));
    const { request } = sent[0];
    expect(await request.text()).toBe('');
    expect(request.headers.get('ttl')).toBe('86400');
    const [, token, open] = /^vapid t=([^,]+), k=(.+)$/.exec(request.headers.get('authorization'));
    expect(open).toBe(await key());
    const [head, claims, signature] = token.split('.');
    const read = (part) => JSON.parse(new TextDecoder().decode(fromB64url(part)));
    expect(read(claims).aud).toBe('https://fcm.googleapis.com');
    expect(read(claims).exp * 1000 - Date.now()).toBeLessThan(24 * 60 * 60 * 1000);
    const checked = await crypto.subtle.importKey('raw', fromB64url(open), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify']);
    expect(await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, checked, fromB64url(signature), new TextEncoder().encode(`${head}.${claims}`))).toBe(true);
  });

  it('leaves phones alone when the news is for others, or they left', async () => {
    const sent = outside();
    await tell('a');
    await notify({ platforms: ['linux', 'tv'] });
    await run();
    expect(sent).toHaveLength(0);
    await callJSON('/v1/push', { method: 'POST', body: { address: phone('a'), off: true } });
    await notify();
    await run();
    expect(sent).toHaveLength(0);
  });

  it('sends to many phones in parts, each once', async () => {
    const sent = outside();
    const k = await key();
    await runInDurableObject(stub(), async (it) => {
      for (let i = 0; i < 2 * atOnce + 5; i++) await it.tell({ address: phone(`n${i}`), key: k });
    });
    await notify();
    await run();
    await vi.waitFor(() => expect(sent).toHaveLength(2 * atOnce + 5));
    expect(new Set(sent.map((s) => s.address)).size).toBe(2 * atOnce + 5);
  });

  it('forgets a phone without the app, tries a busy service again, not for ever', async () => {
    const sent = outside({ status: (address) => ({ g: 410, b: 503, r: 403 })[address[0]] ?? 201 });
    for (const name of ['gone', 'busy', 'refused', 'fine']) await tell(name);
    await notify();
    await run();
    const times = (name) => sent.filter((s) => s.address === phone(name)).length;
    expect([times('gone'), times('busy'), times('refused'), times('fine')]).toEqual([1, 5, 1, 1]);
    const left = await runInDurableObject(stub(), (_, state) => state.storage.sql.exec('SELECT address FROM phones').toArray().map((r) => r.address));
    expect(left.sort()).toEqual([phone('busy'), phone('fine'), phone('refused')]);
  });

  it('takes only addresses of the service, for its own key', async () => {
    for (const address of ['', 'short', '../../v1/projects/otakase', 'a'.repeat(500), 7]) expect((await tell('a', { address })).status).toBe(400);
    expect((await tell('a', { key: 'another' })).status).toBe(409);
    expect(await key()).toBe(await key());
  });
});

describe('a release', () => {
  it('reaches open apps and the closed phones that want it, once', async () => {
    const files = { 'latest.json': release };
    const sent = outside({ files });
    await tell('plain');
    await tell('dev', { dev: true });
    await tell('off', { updates: false });
    // What was out before the server first looked is no news.
    await callJSON('/v1/release', { method: 'POST' });
    await run(looks + 1);
    expect(sent).toHaveLength(0);

    const heard = await app();
    expect(heard[0].releases).toMatchObject([{ version: '26.7.0' }]);
    files['latest.json'] = { tag_name: 'v26.7.1', published_at: '2026-12-22T10:00:00Z' };
    await callJSON('/v1/release', { method: 'POST' });
    await run();
    await vi.waitFor(() => expect(heard).toHaveLength(2));
    expect(heard[1].releases).toMatchObject([{ version: '26.7.1', dev: false, notice: { id: 'v26.7.1', action: { kind: 'update' } } }]);
    expect(sent.map((s) => s.address).sort()).toEqual([phone('dev'), phone('plain')]);
    const { body } = await callJSON('/v1/notices?os=android&v=26.7.0&updates=1');
    expect(body.notices.map((n) => n.id)).toEqual(['v26.7.1']);

    await callJSON('/v1/release', { method: 'POST' });
    await run();
    expect(sent).toHaveLength(2);
  });

  it('of a dev build wakes only phones that take those', async () => {
    const files = { 'latest.json': release, 'dev.json': dev };
    const sent = outside({ files });
    await tell('plain');
    await tell('dev', { dev: true });
    await callJSON('/v1/release', { method: 'POST' });
    await run();
    files['dev.json'] = { ...dev, version: '26.8.0-dev.4' };
    await callJSON('/v1/release', { method: 'POST' });
    await run();
    expect(sent.map((s) => s.address)).toEqual([phone('dev')]);
  });

  it('is waited for while the site still tells the old one', async () => {
    const files = { 'latest.json': release };
    outside({ files });
    const heard = await app();
    await callJSON('/v1/notices?os=linux&v=26.6.0&updates=1');
    await vi.waitFor(() => expect(heard).toHaveLength(2));
    await callJSON('/v1/release', { method: 'POST' });
    await run(3);
    expect(heard).toHaveLength(2);
    files['latest.json'] = { tag_name: 'v26.7.1', published_at: '2026-12-22T10:00:00Z' };
    await run();
    await vi.waitFor(() => expect(heard).toHaveLength(3));
  });
});
