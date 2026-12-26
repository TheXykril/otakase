import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { env } from 'cloudflare:test';
import { codeMarks, maxAsks } from '../src/windows.js';
import { call, callJSON, fakeOutside, live, signedIn } from './helpers.js';

const users = {
  mio: { id: '222222222222222222', username: 'mio' },
  ren: { id: '333333333333333333', username: 'ren' },
  kai: { id: '444444444444444444', username: 'kai' },
};
beforeEach(() => { fakeOutside({ users }); });
afterEach(() => vi.restoreAllMocks());

const frieren = { kind: 'anime', id: 154587, title: 'Frieren', episode: 12, art: 'https://s4.anilist.co/frieren.jpg', playing: true, position: 420, duration: 1440 };

/** Someone with an account and a profile, at their window. */
async function neighbour(name, { profile = 'p1', mark = '狐', open } = {}) {
  const session = await signedIn('discord', name);
  const at = {
    ...session,
    post: (path = '', body = {}) => callJSON(`/windows${path}`, { method: 'POST', token: session.access_token, body: { profile, ...body } }),
    here: (body = {}) => at.post('', { name, mark, color: 0xffd2492f, ...body }),
  };
  at.view = (await at.here(open === undefined ? {} : { open })).body;
  at.id = at.view.me.id;
  return at;
}

async function friends(a, b) {
  await a.post('/ask', { code: b.view.me.code });
  await b.post('/answer', { id: a.id, yes: true });
}

describe('windows', () => {
  it('start closed, with a code from the kanji of the profile', async () => {
    const mio = await neighbour('mio');
    expect(mio.view.me).toMatchObject({ name: 'mio', mark: '狐', color: 0xffd2492f, open: false });
    expect(mio.view.me.code).toMatch(/^狐\d{4}$/);
    expect(mio.view).toMatchObject({ friends: [], asks: [], waiting: [] });
    const again = (await mio.here({ name: 'Mio', open: true })).body;
    expect(again.me).toMatchObject({ id: mio.id, name: 'Mio', code: mio.view.me.code, open: true });
    expect((await mio.here({ mark: 'x' })).body.me.mark).toBe('');
  });

  it('need a session and a name', async () => {
    expect((await call('/windows', { method: 'POST', body: { profile: 'p1', name: 'x' } })).status).toBe(401);
    const mio = await neighbour('mio');
    expect((await mio.here({ name: ' ' })).status).toBe(400);
    expect((await mio.here({ profile: 'a b' })).status).toBe(400);
    expect((await mio.post('/ask', { profile: 'other', code: '狐1234' })).status).toBe(404);
    expect((await mio.post('/what', { id: 'a'.repeat(16) })).status).toBe(404);
  });

  it('become friends once the other says yes', async () => {
    const mio = await neighbour('mio');
    const ren = await neighbour('ren', { mark: '竜' });
    expect(codeMarks).toContain(ren.view.me.code[0]);
    const asked = await ren.post('/ask', { code: ` ${mio.view.me.code[0]} ${mio.view.me.code.slice(1)} ` });
    expect(asked.body.waiting.map((w) => w.name)).toEqual(['mio']);
    expect(asked.body.friends).toEqual([]);
    expect((await mio.here()).body.asks).toEqual([{ id: ren.id, name: 'ren', mark: '', color: 0xffd2492f }]);
    const yes = await mio.post('/answer', { id: ren.id, yes: true });
    expect(yes.body.friends.map((w) => w.name)).toEqual(['ren']);
    expect(yes.body.asks).toEqual([]);
    expect((await ren.here()).body).toMatchObject({ friends: [{ id: mio.id }], waiting: [] });
    expect((await ren.post('/ask', { code: mio.view.me.code })).status).toBe(409);
  });

  it('are friends at once when both asked', async () => {
    const mio = await neighbour('mio');
    const ren = await neighbour('ren');
    await ren.post('/ask', { code: mio.view.me.code });
    expect((await mio.post('/ask', { code: ren.view.me.code })).body.friends.map((w) => w.name)).toEqual(['ren']);
  });

  it('refuse codes that lead nowhere', async () => {
    const mio = await neighbour('mio');
    const wrong = await mio.post('/ask', { code: '水0000' });
    expect(wrong).toMatchObject({ status: 404, body: { error: 'Nobody has that code. Check the kanji and the digits.' } });
    expect((await mio.post('/ask', { code: mio.view.me.code })).status).toBe(400);
  });

  it('keep a no to themselves', async () => {
    const mio = await neighbour('mio');
    const ren = await neighbour('ren');
    await ren.post('/ask', { code: mio.view.me.code });
    expect((await mio.post('/answer', { id: ren.id, yes: false })).body).toMatchObject({ friends: [], asks: [] });
    expect((await ren.here()).body.waiting.map((w) => w.name)).toEqual(['mio']);
    // Neither asking again nor starting over brings the ask back.
    await ren.post('/ask', { code: mio.view.me.code });
    expect((await ren.post('/part', { id: mio.id })).body.waiting).toEqual([]);
    expect((await ren.post('/ask', { code: mio.view.me.code })).body.waiting.map((w) => w.name)).toEqual(['mio']);
    expect((await mio.here()).body.asks).toEqual([]);
    // Mio changes their mind.
    expect((await mio.post('/ask', { code: ren.view.me.code })).body.friends.map((w) => w.name)).toEqual(['ren']);
  });

  it('cannot answer for others or an ask that was taken back', async () => {
    const mio = await neighbour('mio');
    const ren = await neighbour('ren');
    const kai = await neighbour('kai');
    await ren.post('/ask', { code: mio.view.me.code });
    expect((await kai.post('/answer', { id: ren.id, yes: true })).body.friends).toEqual([]);
    expect((await ren.post('/answer', { id: mio.id, yes: true })).body.friends).toEqual([]);
    await ren.post('/part', { id: mio.id });
    expect((await mio.post('/answer', { id: ren.id, yes: true })).body.friends).toEqual([]);
  });

  it('hold only so many asks', async () => {
    const mio = await neighbour('mio');
    const ren = await neighbour('ren');
    await env.DB.batch(Array.from({ length: maxAsks }, (_, i) => env.DB.prepare("INSERT INTO friends (window_id, friend_id, state, created) VALUES (?, ?, 'asked', 1)").bind(`w${i}`, mio.id)));
    expect((await ren.post('/ask', { code: mio.view.me.code })).status).toBe(409);
  });

  it('part on both sides', async () => {
    const mio = await neighbour('mio');
    const ren = await neighbour('ren');
    await friends(ren, mio);
    expect((await mio.post('/part', { id: ren.id })).body.friends).toEqual([]);
    expect((await ren.here()).body.friends).toEqual([]);
  });

  it('get a new code that the old one no longer reaches', async () => {
    const mio = await neighbour('mio');
    const ren = await neighbour('ren');
    const next = (await mio.post('/code')).body.me.code;
    expect(next).toMatch(/^狐\d{4}$/);
    expect(next).not.toBe(mio.view.me.code);
    expect((await ren.post('/ask', { code: mio.view.me.code })).status).toBe(404);
  });

  it('go with their account, and are in its export before', async () => {
    const mio = await neighbour('mio', { open: true });
    const ren = await neighbour('ren');
    await friends(ren, mio);
    const data = (await callJSON('/me/export', { token: mio.access_token })).body;
    expect(data.windows).toEqual([{ profile: 'p1', name: 'mio', code: mio.view.me.code, open: true, friends: ['ren'] }]);
    await call('/me', { method: 'DELETE', token: mio.access_token });
    expect((await ren.here()).body.friends).toEqual([]);
    expect(await env.DB.prepare('SELECT COUNT(*) AS n FROM friends').first('n')).toBe(0);
  });

  it('go with a deleted profile', async () => {
    const mio = await neighbour('mio');
    const ren = await neighbour('ren');
    await friends(ren, mio);
    const doc = { profile: 'p1', kind: 'profile', fields: { _deleted: true }, times: { _deleted: Date.now() } };
    expect((await callJSON('/sync', { method: 'POST', token: mio.access_token, body: { docs: [doc] } })).status).toBe(200);
    expect((await ren.here()).body.friends).toEqual([]);
  });
});

describe('light', () => {
  /** Mio with an open window and Ren, both online. */
  async function street() {
    const mio = await neighbour('mio', { open: true });
    const ren = await neighbour('ren');
    await friends(ren, mio);
    mio.live = await live(mio.access_token);
    ren.live = await live(ren.access_token);
    await mio.live.next((m) => m.t === 'hello');
    await ren.live.next((m) => m.t === 'hello');
    return { mio, ren };
  }
  const settle = () => new Promise((done) => setTimeout(done, 150));

  it('shows friends what plays, and goes out', async () => {
    const { mio, ren } = await street();
    mio.live.send({ t: 'window', profile: 'p1', playing: { ...frieren, extra: 1 } });
    const lit = await ren.live.next((m) => m.t === 'window');
    expect(lit).toEqual({ t: 'window', id: mio.id, playing: { ...frieren, season: 0, year: 0, imdb: '', tmdb: 0, speed: 1 } });
    const [seen] = (await ren.here()).body.friends;
    expect(seen).toMatchObject({ name: 'mio', playing: { title: 'Frieren', position: 420 } });
    expect(seen.at).toBeGreaterThan(0);
    mio.live.send({ t: 'window', profile: 'p1', playing: null });
    expect((await ren.live.next((m) => m.t === 'window')).playing).toBe(null);
    expect((await ren.here()).body.friends[0].playing).toBe(null);
  });

  it('is known to a device that connects', async () => {
    const mio = await neighbour('mio', { open: true });
    const ren = await neighbour('ren');
    await ren.post('/ask', { code: mio.view.me.code });
    const tv = await live(mio.access_token);
    expect((await tv.next((m) => m.t === 'hello')).windows).toEqual([{ id: mio.id, profile: 'p1', open: true, asks: 1 }]);
    const phone = await live(ren.access_token);
    expect((await phone.next((m) => m.t === 'hello')).windows).toEqual([{ id: ren.id, profile: 'p1', open: false, asks: 0 }]);
  });

  it('goes out when the device is gone, but not on a reconnect', async () => {
    const { mio, ren } = await street();
    mio.live.send({ t: 'window', profile: 'p1', playing: frieren });
    await ren.live.next((m) => m.t === 'window');
    const again = await live(mio.access_token);
    await again.next((m) => m.t === 'hello');
    mio.live.ws.close();
    await settle();
    expect(ren.live.messages.filter((m) => m.t === 'window')).toEqual([]);
    expect((await ren.here()).body.friends[0].playing.title).toBe('Frieren');
    again.ws.close();
    expect((await ren.live.next((m) => m.t === 'window')).playing).toBe(null);
  });

  it('stays behind a closed curtain', async () => {
    const { mio, ren } = await street();
    mio.live.send({ t: 'window', profile: 'p1', playing: frieren });
    await ren.live.next((m) => m.t === 'window');
    await mio.here({ open: false });
    expect((await ren.live.next((m) => m.t === 'window')).playing).toBe(null);
    // The other devices of Mio hear of it.
    expect(await mio.live.next((m) => m.t === 'windows')).toEqual({ t: 'windows', profile: 'p1' });
    mio.live.send({ t: 'window', profile: 'p1', playing: frieren });
    await settle();
    expect(ren.live.messages.filter((m) => m.t === 'window')).toEqual([]);
    expect((await ren.here()).body.friends[0].playing).toBe(null);
  });

  it('is for friends only', async () => {
    const { mio, ren } = await street();
    const kai = await neighbour('kai', { open: true });
    const k = await live(kai.access_token);
    mio.live.send({ t: 'window', profile: 'p1', playing: frieren });
    await ren.live.next((m) => m.t === 'window');
    k.send({ t: 'sit', profile: 'p1', id: mio.id });
    k.send({ t: 'knock', profile: 'p1', id: mio.id });
    await settle();
    expect(k.messages.filter((m) => m.t !== 'hello')).toEqual([]);
    expect(mio.live.messages.filter((m) => ['guest', 'knock'].includes(m.t))).toEqual([]);
  });

  it('drops pictures from elsewhere and titles it cannot name', async () => {
    const { mio, ren } = await street();
    mio.live.send({ t: 'window', profile: 'p1', playing: { ...frieren, title: '' } });
    mio.live.send({ t: 'window', profile: 'p1', playing: { ...frieren, kind: 'song' } });
    mio.live.send({ t: 'window', profile: 'p1', playing: { ...frieren, art: 'https://evil.example/anilist.co.jpg', speed: 99, imdb: 'x' } });
    const lit = await ren.live.next((m) => m.t === 'window');
    expect(lit.playing).toMatchObject({ art: '', speed: 1, imdb: '' });
  });

  it('tells who sits down and who gets up', async () => {
    const { mio, ren } = await street();
    ren.live.send({ t: 'sit', profile: 'p1', id: mio.id });
    const guest = { id: ren.id, name: 'ren', mark: '狐', color: 0xffd2492f };
    expect(await mio.live.next((m) => m.t === 'guest')).toEqual({ t: 'guest', id: mio.id, guest, here: true });
    ren.live.send({ t: 'sit', profile: 'p1', id: null });
    expect(await mio.live.next((m) => m.t === 'guest')).toEqual({ t: 'guest', id: mio.id, guest, here: false });
    ren.live.send({ t: 'sit', profile: 'p1', id: mio.id });
    await mio.live.next((m) => m.t === 'guest');
    ren.live.ws.close();
    expect((await mio.live.next((m) => m.t === 'guest')).here).toBe(false);
  });

  it('carries a knock and the wave back, not too often', async () => {
    const { mio, ren } = await street();
    ren.live.send({ t: 'knock', profile: 'p1', id: mio.id });
    ren.live.send({ t: 'knock', profile: 'p1', id: mio.id });
    expect(await mio.live.next((m) => m.t === 'knock')).toMatchObject({ id: mio.id, from: { id: ren.id, name: 'ren' } });
    mio.live.send({ t: 'wave', profile: 'p1', id: ren.id });
    expect(await ren.live.next((m) => m.t === 'wave')).toMatchObject({ id: ren.id, from: { id: mio.id, name: 'mio' } });
    await settle();
    expect(mio.live.messages.filter((m) => m.t === 'knock')).toEqual([]);
    // Ren's curtain is closed, so nobody can knock there.
    mio.live.send({ t: 'knock', profile: 'p1', id: ren.id });
    await settle();
    expect(ren.live.messages.filter((m) => m.t === 'knock')).toEqual([]);
  });

  it('works between two profiles of one account', async () => {
    const mio = await neighbour('mio', { open: true });
    const other = await neighbour('mio', { profile: 'p2', mark: '猫' });
    await friends(other, mio);
    const tv = await live(mio.access_token);
    await tv.next((m) => m.t === 'hello');
    tv.send({ t: 'window', profile: 'p1', playing: frieren });
    expect((await tv.next((m) => m.t === 'window')).id).toBe(mio.id);
    expect((await other.here()).body.friends[0].playing.title).toBe('Frieren');
  });
});
