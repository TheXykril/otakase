import { runInDurableObject } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { call, callJSON, fakeOutside, signedIn } from './helpers.js';
import { keptHouses, maxNumbers, maxStrokes, maxText } from '../src/world.js';

const users = {
  boss: { id: '111111111111111111', username: 'boss' },
  alice: { id: '222222222222222222', username: 'alice' },
  bossMail: { sub: '900000000000000001', email: 'boss@example.com', name: 'Boss' },
  aliceMail: { sub: '900000000000000002', email: 'alice@example.com', name: 'Alice' },
};
const anime = {
  id: 11061,
  idMal: 11061,
  title: { english: 'Hunter x Hunter', native: 'HUNTER×HUNTER' },
  coverImage: { large: 'https://s4.anilist.co/cover.jpg', extraLarge: '' },
  bannerImage: 'https://s4.anilist.co/banner.jpg',
  format: 'TV',
  status: 'FINISHED',
  seasonYear: 2011,
  episodes: 148,
  genres: ['Action'],
};
const film = { kind: 'movie', trakt: 77, title: 'Interstellar', year: 2014, rating: 8.6, fanart: 'https://media.trakt.tv/a.webp' };
const open = [];

/** An app on screen, without a sign-in. */
async function app(path = '/world') {
  const r = await call(path, { headers: { upgrade: 'websocket' } });
  expect(r.status).toBe(101);
  const ws = r.webSocket;
  const heard = [];
  const waiting = [];
  ws.addEventListener('message', (e) => {
    // Every app is told the notifications too; notices.test.js looks at those.
    if (e.data.startsWith('{"t":"notices"')) return;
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
const summon = (method, body, token = boss.access_token) => callJSON('/owner/world/summon', { method, body, token });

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
    expect(await first.next()).toEqual({ t: 'world', message: null, summon: null, looks: [], sky: null, question: null, gates: [] });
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

  it('carries how the owner dressed what is sent', async () => {
    const a = await app();
    await a.next();
    const finish = { ground: '#102030', ink: '#40e0ff', effect: { shape: 'heart', n: 12 }, words: { en: 'Look up', lt: 'Žiūrėk aukštyn' } };
    expect((await owner('POST', { text: 'Hi', finish })).status).toBe(200);
    expect((await a.next()).message.finish).toEqual(finish);
    const answers = [{ kanji: '茶', name: 'Tea' }, { kanji: '珈', name: 'Coffee' }];
    const asked = await callJSON('/owner/world/question', { method: 'POST', body: { text: 'Tea?', answers, finish }, token: boss.access_token });
    expect(asked.body.question.finish).toEqual(finish);
    const days = { from: Date.now() + 1000, until: Date.now() + 60000, finish };
    const lit = await callJSON('/owner/world/looks/fireworks', { method: 'POST', body: days, token: boss.access_token });
    expect(lit.body.looks[0].finish).toEqual(finish);

    expect((await owner('POST', { text: 'Hi' })).body.message.finish).toBeUndefined();
    expect((await owner('POST', { text: 'Hi', finish: [] })).status).toBe(400);
    const huge = { colors: Array(300).fill('x'.repeat(40)) };
    expect((await owner('POST', { text: 'Hi', finish: huge })).status).toBe(400);
  });

  it('takes a message back', async () => {
    const a = await app();
    await a.next();
    await owner('POST', { text: 'Oops' });
    await a.next();
    expect((await owner('DELETE')).body.message).toBeNull();
    expect((await a.next()).message).toBeNull();
    expect((await owner('GET')).body).toEqual({ apps: 1, message: null, summon: null, looks: [], sky: null, question: null, gates: [] });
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
    expect((await summon('POST', { anime }, alice.access_token)).status).toBe(403);
    await env.DB.prepare('UPDATE accounts SET banned = 1 WHERE id = ?').bind(boss.account.id).run();
    expect((await owner('GET')).status).toBe(403);
  });

  it('knows the owner by either login, on a new account too', async () => {
    expect(boss.account.owner).toBe(true);
    const others = [await signedIn('discord', 'alice'), await signedIn('google', 'aliceMail')];
    for (const other of others) expect(other.account.owner).toBe(false);

    const mail = await signedIn('google', 'bossMail');
    expect(mail.account).toMatchObject({ owner: true, role: 'admin' });
    expect((await owner('GET', undefined, mail.access_token)).status).toBe(200);
    expect((await call('/me', { method: 'DELETE', token: mail.access_token })).status).toBe(200);
    const again = await signedIn('google', 'bossMail');
    expect(again.account.id).not.toBe(mail.account.id);
    expect(again.account.owner).toBe(true);
    const refreshed = await callJSON('/token', { method: 'POST', body: { grant_type: 'refresh', refresh_token: again.refresh_token } });
    expect(refreshed.body.account.owner).toBe(true);
  });

  it('puts a title on every Home and takes it off again', async () => {
    const a = await app();
    await a.next();
    await owner('POST', { text: 'Look up' });
    await a.next();
    const sent = await summon('POST', { anime: { ...anime, junk: 'x' }, hours: 3 });
    expect(sent.status).toBe(200);
    expect(sent.body.summon.anime).toEqual({ ...anime, description: '', duration: 0, averageScore: 0 });
    expect(sent.body.summon.until - sent.body.summon.at).toBe(3 * 60 * 60 * 1000);
    expect(await a.next()).toMatchObject({ message: { text: 'Look up' }, summon: sent.body.summon });
    expect((await (await app()).next()).summon).toEqual(sent.body.summon);

    expect((await summon('POST', { title: film })).body.summon.title).toMatchObject(film);
    expect((await a.next()).summon.anime).toBeUndefined();
    const off = await summon('DELETE');
    expect(off.body).toMatchObject({ message: { text: 'Look up' }, summon: null });
    expect((await a.next()).summon).toBeNull();
  });

  it('refuses titles no Home could show and pictures from elsewhere', async () => {
    const bad = [{}, { anime: 'x' }, { anime: { ...anime, id: 0 } }, { anime: { ...anime, title: {} } }, { anime: { ...anime, isAdult: true } }, { title: { ...film, kind: 'song' } }, { title: { ...film, trakt: '7' } }];
    for (const body of bad) expect((await summon('POST', body)).status, JSON.stringify(body).slice(0, 80)).toBe(400);
    for (const bannerImage of ['https://evil.test/a.jpg', 'http://s4.anilist.co/a.jpg', 'https://anilist.co.evil.test/a.jpg', 'javascript:1', 7]) {
      expect((await summon('POST', { anime: { ...anime, bannerImage } })).body.summon.anime.bannerImage).toBe('');
    }
  });

  it('plans looks for the year and takes them back', async () => {
    const day = 24 * 60 * 60 * 1000, at = Date.now();
    const look = (method, name, body, token = boss.access_token) => callJSON(`/owner/world/looks/${name}`, { method, body, token });
    const a = await app();
    await a.next();
    const spring = { name: 'spring', from: at + 90 * day, until: at + 120 * day };
    const winter = { name: 'winter', from: at - day, until: at + 5 * day };
    expect((await look('POST', 'spring', spring)).body.looks).toEqual([spring]);
    expect((await a.next()).looks).toEqual([spring]);
    expect((await look('POST', 'winter', winter)).body.looks).toEqual([winter, spring]);
    await owner('POST', { text: 'It snows' });
    expect((await (await app()).next())).toMatchObject({ message: { text: 'It snows' }, looks: [winter, spring] });

    const sooner = { ...spring, from: at + 60 * day };
    expect((await look('POST', 'spring', sooner)).body.looks).toEqual([winter, sooner]);
    expect((await look('DELETE', 'winter')).body.looks).toEqual([sooner]);

    const bad = [{}, { from: at }, { from: at, until: at }, { from: at - 2 * day, until: at - day }, { from: at, until: at + 400 * day }, { from: 1.5, until: at + day }, { from: '1', until: at + day }];
    for (const body of bad) expect((await look('POST', 'summer', body)).status, JSON.stringify(body)).toBe(400);
    for (const name of ['', 'x/y', 'UPPER', '__proto__']) expect((await look('POST', name, winter)).status, name).toBe(404);
    const alice = await signedIn('discord', 'alice');
    expect((await look('POST', 'winter', winter, alice.access_token)).status).toBe(403);
    expect((await look('GET', 'winter')).status).toBe(404);

    vi.spyOn(Date, 'now').mockReturnValue(at + 121 * day);
    expect((await (await app()).next()).looks).toEqual([]);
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

  it('puts a sky over every app until its time is over or it is taken back', async () => {
    const sky = (method, body, token = boss.access_token) => callJSON('/owner/world/sky', { method, body, token });
    const first = await app();
    await first.next();
    const until = Date.now() + 3600000;
    const sent = await sky('POST', { kind: 'rain', until });
    expect(sent.status).toBe(200);
    expect(sent.body.sky).toMatchObject({ kind: 'rain', hour: null, until });
    expect((await first.next()).sky).toEqual(sent.body.sky);
    vi.spyOn(Date, 'now').mockReturnValue(until + 1);
    expect((await (await app()).next()).sky).toBeNull();
    vi.mocked(Date.now).mockRestore();

    // Without a time it stays until it is taken back.
    const evening = await sky('POST', { hour: 18.25 });
    expect(evening.body.sky).toMatchObject({ kind: null, hour: 18.25, until: null });
    expect((await (await app()).next()).sky.hour).toBe(18.25);
    expect((await sky('DELETE')).body.sky).toBeNull();

    for (const wrong of [{}, { kind: 'lava' }, { hour: 24 }, { hour: '5' }, { kind: 'rain', until: 5 }, { kind: 'rain', until: until + 1e10 }]) {
      expect((await sky('POST', wrong)).status, JSON.stringify(wrong)).toBe(400);
    }
    const alice = await signedIn('discord', 'alice');
    expect((await sky('POST', { kind: 'rain' }, alice.access_token)).status).toBe(403);
  });

  it('lets lightning strike in every app at once, and keeps nothing of it', async () => {
    const apps = [await app(), await app()];
    for (const one of apps) await one.next();
    const strike = (token) => callJSON('/owner/world/sky/strike', { method: 'POST', body: {}, token });
    expect((await strike(boss.access_token)).body.apps).toBe(2);
    const heard = await Promise.all(apps.map((one) => one.next()));
    expect(heard[0]).toEqual({ t: 'strike', at: expect.any(Number) });
    expect(heard[1]).toEqual(heard[0]);
    expect((await (await app()).next()).t).toBe('world');
    const alice = await signedIn('discord', 'alice');
    expect((await strike(alice.access_token)).status).toBe(403);
  });

  const house = (method, body, token = boss.access_token) => callJSON('/owner/world/house', { method, body, token });
  const shelf = (shows) => ({ home: [{ id: 'a', kind: 'shelf', o: { title: { en: 'Mine' }, size: 1.5, shows } }] });

  it('arranges every app at once, and apps opened later', async () => {
    const first = await app();
    await first.next();
    const sent = await house('POST', { ...shelf([{ anime: { ...anime, more: 'x' } }, { title: film }]), menu: ['Playback'], later: { deep: [true, null] } });
    expect(sent.status).toBe(200);
    const heard = await first.next();
    expect(heard).toEqual({ t: 'house', house: sent.body.house });
    const { shows, ...others } = heard.house.home[0].o;
    expect(others).toEqual({ title: { en: 'Mine' }, size: 1.5 });
    expect(shows[0].anime.id).toBe(anime.id);
    expect(shows[0].anime.more).toBeUndefined();
    expect(shows[1].title.trakt).toBe(film.trakt);
    expect(heard.house.later).toEqual({ deep: [true, null] });
    const later = await app();
    expect((await later.next()).t).toBe('world');
    expect(await later.next()).toEqual(heard);
  });

  it('keeps the arrangements before, the last one first', async () => {
    expect((await house('GET')).body).toEqual({ house: null, before: [] });
    for (let i = 0; i < keptHouses + 4; i++) await house('POST', { menu: [String(i)] });
    const { body } = await house('GET');
    expect(body.house.menu).toEqual([String(keptHouses + 3)]);
    expect(body.before).toHaveLength(keptHouses);
    expect(body.before[0].house.menu).toEqual([String(keptHouses + 2)]);
    expect(body.before[0].at).toBeGreaterThan(body.before[1].at);
    await house('POST', {});
    const later = await app();
    await later.next();
    expect(await later.next()).toEqual({ t: 'house', house: {} });
  });

  it('refuses an arrangement no app should show', async () => {
    const refused = [
      [],
      shelf([{ anime: { ...anime, isAdult: true } }]),
      shelf([{}]),
      { looks: [{ name: 'my look' }] },
      { looks: [{ name: 'mine', picture: 'https://example.com/a.jpg' }] },
      { home: [{ id: 'b', kind: 'button', o: { link: 'javascript:alert(1)' } }] },
      { home: [{ id: 'b', kind: 'button', o: { link: { en: 'http://example.com' } } }] },
      { words: { a: { en: 'x'.repeat(5000) } } },
    ];
    for (const body of refused) expect((await house('POST', body)).status, JSON.stringify(body).slice(0, 80)).toBe(400);
    const alice = await signedIn('discord', 'alice');
    expect((await house('POST', {}, alice.access_token)).status).toBe(403);
    expect((await house('GET', undefined, alice.access_token)).status).toBe(403);
    expect((await house('GET')).body.house).toBeNull();
  });
});
