import { env } from 'cloudflare:test';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { callJSON, fakeOutside, signedIn } from './helpers.js';
import { compareVersions, versionParts } from '../src/notices.js';

const owner = '111111111111111111';
const users = { boss: { id: owner, username: 'boss' }, alice: { id: '222222222222222222', username: 'alice' } };
const headers = { authorization: 'Bearer bot-secret' };
let keys = 0;
const send = (body = {}) => callJSON('/bot/notices', { method: 'POST', headers, body: { discord: owner, key: `k${++keys}`, title: 'Hello', text: 'World', ...body } });
const list = async (query = 'os=android&v=26.6.0', opts) => (await callJSON(`/v1/notices?${query}`, opts)).body.notices;

/** Answers the release files the update notice is made from. */
function fakeReleases(files) {
  const spy = fakeOutside({ users });
  const inner = spy.getMockImplementation();
  spy.mockImplementation(async (input, init) => {
    const url = new URL(new Request(input, init).url);
    if (!url.pathname.startsWith('/download/')) return inner(input, init);
    const file = files[url.pathname.slice('/download/'.length)];
    return file ? Response.json(file) : new Response('no', { status: 404 });
  });
  return spy;
}

beforeEach(async () => {
  for (const f of ['latest.json', 'dev.json']) await caches.default.delete(`https://account.otakase.com/v1/notices/${f}`);
});
afterEach(() => vi.restoreAllMocks());

describe('notifications', () => {
  it('reach every app, without a sign-in', async () => {
    const sent = await send({ action: { kind: 'link', url: 'https://otakase.com/wiki' } });
    expect(sent.status).toBe(200);
    const [n] = await list();
    expect(n).toMatchObject({ id: sent.body.notice.id, title: 'Hello', text: 'World', action: { kind: 'link', url: 'https://otakase.com/wiki' } });
    expect(n.expires - n.at).toBe(14 * 86400000);
  });

  it('are made once when the same draft is sent twice', async () => {
    const a = await send({ key: 'same' });
    const b = await send({ key: 'same' });
    expect(b.body.notice.id).toBe(a.body.notice.id);
    expect(await list()).toHaveLength(1);
  });

  it('never reuse an id after a delete', async () => {
    const a = await send();
    const gone = await callJSON(`/bot/notices?discord=${owner}&id=${a.body.notice.id}`, { method: 'DELETE', headers });
    expect(gone.body.removed).toBe(1);
    expect(await list()).toHaveLength(0);
    expect((await send()).body.notice.id).not.toBe(a.body.notice.id);
  });

  it('only go out for the owner', async () => {
    expect((await send({ discord: '222222222222222222' })).status).toBe(403);
    expect((await callJSON('/bot/notices', { method: 'POST', body: { discord: owner, key: 'x', title: 'x' } })).status).toBe(401);
    expect((await callJSON('/bot/notices?discord=222222222222222222', { headers })).status).toBe(403);
  });

  it('go to the chosen platforms and versions', async () => {
    await send({ title: 'pc', platforms: ['windows', 'linux'] });
    await send({ title: 'old', to: '26.5.9' });
    await send({ title: 'new', from: '26.7.0' });
    const titles = async (q) => (await list(q)).map((n) => n.title).sort();
    expect(await titles('os=linux&v=26.6.0')).toEqual(['pc']);
    expect(await titles('os=tv&v=26.5.0')).toEqual(['old']);
    expect(await titles('os=android&v=26.7.0')).toEqual(['new']);
    expect(await titles('os=android&v=26.7.0-dev.5')).toEqual([]);
    expect(await titles('os=android')).toEqual([]);
  });

  it('end on their last day', async () => {
    await send({ days: 1 });
    await env.DB.prepare('UPDATE notices SET expires = ?').bind(Date.now() - 1).run();
    expect(await list()).toHaveLength(0);
  });

  it('sent as a test reach only the owner', async () => {
    fakeOutside({ users });
    expect((await send({ test: true })).status).toBe(404);
    const boss = await signedIn('discord', 'boss');
    const alice = await signedIn('discord', 'alice');
    expect((await send({ test: true })).status).toBe(200);
    expect(await list()).toHaveLength(0);
    expect(await list(undefined, { token: alice.access_token })).toHaveLength(0);
    expect(await list(undefined, { token: boss.access_token })).toHaveLength(1);
  });

  it('still list with a sign-in that ran out', async () => {
    await send();
    expect(await list(undefined, { token: 'stale' })).toHaveLength(1);
  });

  it('refuse links the app would not open, and bad versions', async () => {
    for (const url of ['http://otakase.com', 'https://evil.example', 'https://otakase.com.evil.example', 'javascript:alert(1)', '']) {
      expect((await send({ action: { kind: 'link', url } })).status).toBe(400);
    }
    expect((await send({ from: 'latest' })).status).toBe(400);
    expect((await send({ from: '26.8.0', to: '26.7.0' })).status).toBe(400);
    expect((await send({ title: ' ' })).status).toBe(400);
    expect((await send({ platforms: ['ios'] })).status).toBe(400);
  });
});

describe('a newer version', () => {
  const files = {
    'latest.json': { tag_name: 'v26.7.0', published_at: '2026-12-20T10:00:00Z' },
    'dev.json': { tag_name: 'dev', version: '26.8.0-dev.3', published_at: '2026-12-21T10:00:00Z' },
  };
  it('is listed for apps behind it that ask', async () => {
    fakeReleases(files);
    expect(await list('os=linux&v=26.6.0&updates=1')).toMatchObject([{ id: 'v26.7.0', action: { kind: 'update' }, at: Date.parse('2026-12-20T10:00:00Z') }]);
    expect(await list('os=linux&v=26.7.0&updates=1')).toHaveLength(0);
    expect(await list('os=linux&v=26.6.0')).toHaveLength(0);
    expect((await list('os=linux&v=26.6.0&updates=1&dev=1')).map((n) => n.id)).toEqual(['v26.8.0-dev.3']);
  });

  it('is left out while the site is down', async () => {
    const spy = fakeReleases({});
    expect(await list('os=linux&v=26.6.0&updates=1')).toHaveLength(0);
    const asked = spy.mock.calls.length;
    await list('os=linux&v=26.6.0&updates=1');
    expect(spy.mock.calls.length).toBe(asked);
  });

  it('compares dev builds before their release', () => {
    const order = ['26.7.0', '26.8.0-dev.3', '26.8.0-dev.12', '26.8.0', '26.8.1'].map(versionParts);
    for (let i = 1; i < order.length; i++) expect(compareVersions(order[i - 1], order[i])).toBe(-1);
    expect(versionParts('0.0')).not.toBeNull();
    expect(versionParts('dev')).toBeNull();
  });
});
