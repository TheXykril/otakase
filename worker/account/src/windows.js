// Lit windows: friends see what plays at each other's place, sit down with
// them or knock. A window belongs to a profile and is closed until its owner
// opens it. Who is friends with whom is in the database; what plays is only
// in the account's hub, and only while it plays.

import { HttpError, RateLimit, clip, json, now, randomToken, readJSON } from './util.js';

export const maxFriends = 24;
export const maxAsks = 20;

/** The kanji a code can start with, the ones a profile can carry. */
export const codeMarks = [...'狐猫犬虎狼熊兎鶴亀龍鬼星月空海風雷雪火花桜剣父母'];

const askLimit = new RateLimit(10, 10 * 60 * 1000);

const profilePattern = /^[A-Za-z0-9_-]{1,64}$/;
const idPattern = /^[A-Za-z0-9_-]{16}$/;

/** Where pictures come from. A friend's app loads them, so no other hosts. */
const artHosts = ['anilist.co', 'trakt.tv', 'tmdb.org', 'thetvdb.com', 'crunchyroll.com'];

function cleanArt(value) {
  if (typeof value !== 'string' || value.length > 300) return '';
  let url;
  try { url = new URL(value); } catch { return ''; }
  const known = artHosts.some((host) => url.hostname === host || url.hostname.endsWith(`.${host}`));
  return url.protocol === 'https:' && !url.port && known ? url.href : '';
}

const whole = (value, max) => (Number.isInteger(value) && value > 0 && value <= max ? value : 0);
const seconds = (value) => (Number.isFinite(value) && value > 0 ? Math.min(value, 24 * 60 * 60) : 0);

/** What plays, as a device tells it, or null. */
export function cleanPlaying(w) {
  if (!w || typeof w !== 'object') return null;
  const title = clip(w.title, 120);
  const id = whole(w.id, 1e9);
  if (!title || !id || !['anime', 'movie', 'show'].includes(w.kind)) return null;
  return {
    kind: w.kind,
    id,
    title,
    season: whole(w.season, 1000),
    episode: whole(w.episode, 10000),
    art: cleanArt(w.art),
    // What finds a film or series where Trakt itself doesn't answer.
    year: whole(w.year, 3000),
    imdb: /^tt\d{1,12}$/.test(w.imdb || '') ? w.imdb : '',
    tmdb: whole(w.tmdb, 1e9),
    playing: w.playing === true,
    speed: w.speed >= 0.25 && w.speed <= 4 ? w.speed : 1,
    position: seconds(w.position),
    duration: seconds(w.duration),
  };
}

function cleanLook(body) {
  const name = clip(body.name, 40);
  if (!name) throw new HttpError(400, 'name missing');
  return {
    name,
    mark: codeMarks.includes(body.mark) ? body.mark : '',
    color: whole(body.color, 0xffffffff),
  };
}

export function hubOf(env, account) {
  return env.HUB.get(env.HUB.idFromName(account));
}

export async function windowOf(env, account, profile) {
  if (!profilePattern.test(profile || '')) return null;
  return env.DB.prepare('SELECT * FROM windows WHERE account_id = ? AND profile_id = ?').bind(account, profile).first();
}

/** What a device hears when it connects: the windows of its account. */
export async function windowsAt(env, account) {
  const rows = await env.DB.prepare("SELECT id, profile_id AS profile, open, (SELECT COUNT(*) FROM friends f WHERE f.friend_id = w.id AND f.state = 'asked') AS asks FROM windows w WHERE account_id = ?").bind(account).all();
  return rows.results.map((w) => ({ ...w, open: Boolean(w.open) }));
}

async function ownWindow(env, auth, profile) {
  const mine = await windowOf(env, auth.account, profile);
  if (!mine) throw new HttpError(404, 'Open Lit windows first.');
  return mine;
}

function newCode(mark) {
  const [a, b] = crypto.getRandomValues(new Uint32Array(2));
  return `${codeMarks.includes(mark) ? mark : codeMarks[a % codeMarks.length]}${String(b % 10000).padStart(4, '0')}`;
}

/** Tries new codes until [write] took one. The later ones have any kanji. */
async function withCode(mark, write) {
  for (let i = 0; i < 8; i++) {
    const done = await write(newCode(i < 4 ? mark : ''));
    if (done) return done;
  }
  throw new HttpError(503, 'Try again in a moment.');
}

const seen = ({ id, name, mark, color }) => ({ id, name, mark, color });

/** Everything the page of one profile shows. */
async function view(env, mine) {
  const [out, asks] = await env.DB.batch([
    env.DB.prepare('SELECT w.*, f.state FROM friends f JOIN windows w ON w.id = f.friend_id WHERE f.window_id = ? ORDER BY f.created').bind(mine.id),
    env.DB.prepare("SELECT w.* FROM friends f JOIN windows w ON w.id = f.window_id WHERE f.friend_id = ? AND f.state = 'asked' ORDER BY f.created").bind(mine.id),
  ]);
  const friends = out.results.filter((w) => w.state === 'friend');
  const homes = [...new Set(friends.filter((w) => w.open).map((w) => w.account_id))];
  const lit = (await Promise.all(homes.map((home) => hubOf(env, home).lit()))).flat();
  return {
    me: { ...seen(mine), code: mine.code, open: Boolean(mine.open) },
    // A closed curtain looks like nobody at home.
    friends: friends.map((w) => {
      const shown = w.open ? lit.find((l) => l.id === w.id) : null;
      return { ...seen(w), playing: shown?.playing ?? null, at: shown?.at ?? 0 };
    }),
    asks: asks.results.map(seen),
    // A no looks the same as no answer yet.
    waiting: out.results.filter((w) => w.state === 'asked' || w.state === 'no').map(seen),
    now: now(),
  };
}

/** Tells the devices at a window to ask again how things stand, and why. */
async function changed(env, window, why = {}) {
  await hubOf(env, window.account_id).broadcast({ t: 'windows', profile: window.profile_id, ...why });
}

/** The page opens, or something about the own window changed. */
async function here(env, auth, body) {
  if (!profilePattern.test(body.profile || '')) throw new HttpError(400, 'bad profile id');
  const look = cleanLook(body);
  let mine = await windowOf(env, auth.account, body.profile);
  if (!mine) {
    // Another device may have made it a moment ago, so it is read back.
    mine = await withCode(look.mark, async (code) => {
      await env.DB.prepare(
        'INSERT INTO windows (id, account_id, profile_id, code, name, mark, color, open, created) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?) ON CONFLICT DO NOTHING',
      ).bind(randomToken(12), auth.account, body.profile, code, look.name, look.mark, look.color, now()).run();
      return windowOf(env, auth.account, body.profile);
    });
  }
  const open = typeof body.open === 'boolean' ? Number(body.open) : mine.open;
  if (open !== mine.open || look.name !== mine.name || look.mark !== mine.mark || look.color !== mine.color) {
    await env.DB.prepare('UPDATE windows SET name = ?, mark = ?, color = ?, open = ? WHERE id = ?')
      .bind(look.name, look.mark, look.color, open, mine.id).run();
    if (mine.open && !open) await hubOf(env, auth.account).draw(mine.id);
    if (open !== mine.open) await changed(env, mine);
    mine = { ...mine, ...look, open };
  }
  return mine;
}

async function ask(env, auth, mine, body) {
  if (!askLimit.allow(auth.account)) throw new HttpError(429, 'Too many codes. Wait a few minutes.');
  const code = clip(body.code, 16).replace(/\s/g, '');
  const other = await env.DB.prepare('SELECT * FROM windows WHERE code = ?').bind(code).first();
  if (!other) throw new HttpError(404, 'Nobody has that code. Check the kanji and the digits.');
  if (other.id === mine.id) throw new HttpError(400, 'That is your own code.');
  const [out, back, friends, asks] = await env.DB.batch([
    env.DB.prepare('SELECT state FROM friends WHERE window_id = ? AND friend_id = ?').bind(mine.id, other.id),
    env.DB.prepare('SELECT state FROM friends WHERE window_id = ? AND friend_id = ?').bind(other.id, mine.id),
    env.DB.prepare("SELECT COUNT(*) AS n FROM friends WHERE window_id = ? AND state = 'friend'").bind(mine.id),
    env.DB.prepare("SELECT COUNT(*) AS n FROM friends WHERE friend_id = ? AND state = 'asked'").bind(other.id),
  ]);
  const state = out.results[0]?.state;
  if (state === 'friend') throw new HttpError(409, `${other.name} is on your street already.`);
  if (friends.results[0].n >= maxFriends) throw new HttpError(409, `A street has room for ${maxFriends} friends.`);
  // They still wait for an answer, even if it was a no.
  if (['asked', 'no'].includes(back.results[0]?.state)) return befriend(env, mine, other);
  if (state === 'gone') {
    await env.DB.prepare("UPDATE friends SET state = 'no' WHERE window_id = ? AND friend_id = ?").bind(mine.id, other.id).run();
  } else if (!state) {
    if (asks.results[0].n >= maxAsks) throw new HttpError(409, `Too many people wait for ${other.name}. Try again later.`);
    await env.DB.prepare("INSERT INTO friends (window_id, friend_id, state, created) VALUES (?, ?, 'asked', ?)").bind(mine.id, other.id, now()).run();
    await changed(env, other, { ask: seen(mine) });
  }
}

async function befriend(env, mine, other) {
  const full = await env.DB.prepare("SELECT COUNT(*) AS n FROM friends WHERE window_id = ? AND state = 'friend'").bind(other.id).first('n');
  if (full >= maxFriends) throw new HttpError(409, `The street of ${other.name} is full.`);
  const at = now();
  const set = "INSERT INTO friends (window_id, friend_id, state, created) VALUES (?, ?, 'friend', ?) ON CONFLICT (window_id, friend_id) DO UPDATE SET state = 'friend', created = excluded.created";
  await env.DB.batch([
    env.DB.prepare(set).bind(mine.id, other.id, at),
    env.DB.prepare(set).bind(other.id, mine.id, at),
  ]);
  await changed(env, other, { friend: seen(mine) });
}

async function answer(env, mine, body) {
  const other = await env.DB.prepare("SELECT w.* FROM friends f JOIN windows w ON w.id = f.window_id WHERE f.window_id = ? AND f.friend_id = ? AND f.state = 'asked'")
    .bind(body.id, mine.id).first();
  if (!other) return;
  if (body.yes === true) {
    const count = await env.DB.prepare("SELECT COUNT(*) AS n FROM friends WHERE window_id = ? AND state = 'friend'").bind(mine.id).first('n');
    if (count >= maxFriends) throw new HttpError(409, `A street has room for ${maxFriends} friends.`);
    return befriend(env, mine, other);
  }
  await env.DB.prepare("UPDATE friends SET state = 'no' WHERE window_id = ? AND friend_id = ?").bind(other.id, mine.id).run();
}

/** Ends a friendship on both sides, or stops waiting for an answer. */
async function part(env, mine, body) {
  const other = await env.DB.prepare('SELECT w.*, f.state FROM friends f JOIN windows w ON w.id = f.friend_id WHERE f.window_id = ? AND f.friend_id = ?')
    .bind(mine.id, body.id).first();
  if (!other) return;
  if (other.state === 'friend') {
    await env.DB.prepare('DELETE FROM friends WHERE (window_id = ?1 AND friend_id = ?2) OR (window_id = ?2 AND friend_id = ?1)').bind(mine.id, other.id).run();
    await changed(env, other);
  } else if (other.state === 'asked') {
    await env.DB.prepare('DELETE FROM friends WHERE window_id = ? AND friend_id = ?').bind(mine.id, other.id).run();
    await changed(env, other);
  } else {
    await env.DB.prepare("UPDATE friends SET state = 'gone' WHERE window_id = ? AND friend_id = ?").bind(mine.id, other.id).run();
  }
}

/** POST /windows and what is under it. All answer with the page as it is now. */
export async function windows(request, env, auth, path) {
  const body = await readJSON(request, 4096);
  if (path === '/windows') return json(await view(env, await here(env, auth, body)));
  let mine = await ownWindow(env, auth, body.profile);
  if (path === '/windows/code') {
    await withCode(mine.mark, async (code) => {
      const r = await env.DB.prepare('UPDATE OR IGNORE windows SET code = ? WHERE id = ?').bind(code, mine.id).run();
      return r.meta.changes > 0;
    });
    mine = await ownWindow(env, auth, body.profile);
  } else if (path === '/windows/ask') {
    await ask(env, auth, mine, body);
  } else {
    if (!idPattern.test(body.id || '')) throw new HttpError(400, 'bad request');
    if (path === '/windows/answer') await answer(env, mine, body);
    else if (path === '/windows/part') await part(env, mine, body);
    else throw new HttpError(404, 'not found');
  }
  return json(await view(env, mine));
}

/** What the account's export says about its windows. */
export async function exportWindows(env, account) {
  const own = await env.DB.prepare('SELECT * FROM windows WHERE account_id = ?').bind(account).all();
  return Promise.all(own.results.map(async (w) => {
    const friends = await env.DB.prepare("SELECT o.name FROM friends f JOIN windows o ON o.id = f.friend_id WHERE f.window_id = ? AND f.state = 'friend'").bind(w.id).all();
    return { profile: w.profile_id, name: w.name, code: w.code, open: Boolean(w.open), friends: friends.results.map((f) => f.name) };
  }));
}

/** Takes the windows of an account, or of one of its profiles, off every street. */
export async function dropWindows(env, account, profile) {
  const own = await env.DB.prepare(`SELECT id FROM windows WHERE account_id = ?${profile === undefined ? '' : ' AND profile_id = ?'}`)
    .bind(...(profile === undefined ? [account] : [account, profile])).all();
  for (const { id } of own.results) {
    const friends = await env.DB.prepare('SELECT DISTINCT w.account_id, w.profile_id FROM friends f JOIN windows w ON w.id = f.window_id WHERE f.friend_id = ?').bind(id).all();
    await env.DB.batch([
      env.DB.prepare('DELETE FROM friends WHERE window_id = ?1 OR friend_id = ?1').bind(id),
      env.DB.prepare('DELETE FROM windows WHERE id = ?').bind(id),
    ]);
    for (const friend of friends.results) if (friend.account_id !== account) await changed(env, friend);
  }
}

/** The window of [profile], and home and curtain of its friend [friend]; null when they are no friends. */
export async function friendOf(env, account, profile, friend) {
  if (!profilePattern.test(profile || '') || !idPattern.test(friend || '')) return null;
  return env.DB.prepare(
    `SELECT me.id, me.name, me.mark, me.color, them.account_id AS home, them.open
     FROM windows me JOIN friends f ON f.window_id = me.id JOIN windows them ON them.id = f.friend_id
     WHERE me.account_id = ? AND me.profile_id = ? AND them.id = ? AND f.state = 'friend'`,
  ).bind(account, profile, friend).first();
}

/** The accounts that see a window. */
export async function neighbours(env, id) {
  const rows = await env.DB.prepare("SELECT DISTINCT w.account_id FROM friends f JOIN windows w ON w.id = f.friend_id WHERE f.window_id = ? AND f.state = 'friend'").bind(id).all();
  return rows.results.map((row) => row.account_id);
}
