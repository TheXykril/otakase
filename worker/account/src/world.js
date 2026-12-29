// World: one Durable Object that every app on screen keeps a WebSocket to,
// so what the owner does reaches all of them within a second. No sign-in is
// needed and nothing about who connects is kept: the hub only knows how many
// sockets are open. They hibernate, so an idle connection costs nothing and
// pings are answered without waking the hub.

import { DurableObject } from 'cloudflare:workers';
import { allNews } from './notices.js';
import { isOwner } from './owner.js';
import { authorize } from './sessions.js';
import { skyKinds } from './sky.js';
import { readSaid } from './translate.js';
import { HttpError, clip, json, errorResponse, readJSON, now, RateLimit, clientIP } from './util.js';

const hour = 60 * 60 * 1000;
const day = 24 * hour;
export const maxHours = 14 * 24;
export const maxText = 200;
export const maxStrokes = 80;
/** Coordinates of a whole drawing, two for each point. */
export const maxNumbers = 6000;

/** A look is planned at most this many days ahead, and lasts no longer. */
export const maxDays = 366;

/** How long an app that was closed still hears that a gate opened, and that what is behind it is ready. */
export const openedDays = 7;
export const readyDays = 30;
const maxGates = 12;
const maxWishes = 500;

/** Cloudflare lets one object hold 32,768 sockets. */
const maxApps = 30000;
export const maxBody = 48 * 1024;

/** The looks of one thing the owner sends, with an effect of its own. */
export const maxFinish = 8 * 1024;

/** The arrangement of the whole app, and how many earlier ones are kept. */
export const maxHouse = 96 * 1024;
export const keptHouses = 20;

// People behind one mobile network share an address, so this is wide.
const connectLimit = new RateLimit(120, 10 * 60 * 1000);

/** After a vote the apps hear the new count within this time, not at once:
 * many votes in one second would else be as many messages to every app. */
const countEvery = 2000;

export class World extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'));
  }

  async fetch() {
    if (this.apps() >= maxApps) return errorResponse(503, 'Full. Try again later.');
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server);
    server.send(await this.frame());
    const [house] = await this.houses(1);
    if (house) server.send(houseFrame(house.house));
    try {
      server.send(newsFrame(await this.news()));
    } catch (e) {
      // The app asks for the list itself when it does not hear it here.
      console.error('news for an app', e && e.message);
    }
    return new Response(null, { status: 101, webSocket: client });
  }

  apps() {
    return this.ctx.getWebSockets().filter((ws) => ws.readyState === WebSocket.OPEN).length;
  }

  /** The message, summon or sky that still stands, or null. */
  async standing(kind) {
    const kept = await this.ctx.storage.get(kind);
    if (kept && (kept.until === null || kept.until > now())) return kept;
    if (kept) await this.ctx.storage.delete(kind);
    return null;
  }

  /** The looks planned or on now, each with its days, the next one first. */
  async looks() {
    const kept = (await this.ctx.storage.get('looks')) ?? [];
    return kept.filter((look) => look.until > now());
  }

  async stands() {
    return {
      message: await this.standing('message'),
      summon: await this.standing('summon'),
      looks: await this.looks(),
      sky: await this.standing('sky'),
      question: await this.question(),
      gates: await this.gates(),
    };
  }

  /**
   * The last question with its votes counted, or null. It stays after its
   * time is over, until the owner opens a gate and asks the next one.
   */
  async question() {
    return (await this.ctx.storage.get('question')) ?? null;
  }

  /** The gates the owner opened, the last one first. */
  async gates() {
    return (await this.ctx.storage.get('gates')) ?? [];
  }

  /** Asks everybody, or takes the question back with null. */
  async ask(question) {
    const { sql } = this.ctx.storage;
    sql.exec("CREATE TABLE IF NOT EXISTS votes (voter TEXT PRIMARY KEY, answer INTEGER NOT NULL, wish TEXT NOT NULL, at INTEGER NOT NULL)");
    sql.exec('DELETE FROM votes');
    return this.put('question', question && { ...question, votes: question.answers.map(() => 0) });
  }

  /** Counts a vote, or changes the one this voter gave. Null when it is too late. */
  async vote({ question, voter, answer, wish }) {
    const { storage } = this.ctx;
    const asked = await this.question();
    if (!asked || asked.id !== question || asked.opened !== undefined || asked.until <= now() || !asked.answers[answer]) return null;
    const [before] = storage.sql.exec('SELECT answer FROM votes WHERE voter = ?', voter).toArray();
    storage.sql.exec(
      'INSERT OR REPLACE INTO votes (voter, answer, wish, at) VALUES (?, ?, ?, ?)',
      voter, answer, asked.answers[answer].own ? wish : '', now(),
    );
    if (before) asked.votes[before.answer]--;
    asked.votes[answer]++;
    // Counting the rows for every app that connects would read too many.
    await storage.put('question', asked);
    if ((await storage.getAlarm()) === null) await storage.setAlarm(now() + countEvery);
    return asked;
  }

  async alarm() {
    await this.tell();
  }

  /** What people wrote themselves, the last one first. Whose it is stays here. */
  async wishes() {
    if (!(await this.question())) return [];
    return this.ctx.storage.sql.exec("SELECT wish FROM votes WHERE wish != '' ORDER BY at DESC LIMIT ?", maxWishes).toArray().map((row) => row.wish);
  }

  /** Opens the gate of an answer in every app and ends the vote. Null for one that is not there. */
  async open(answer) {
    const { storage } = this.ctx;
    const asked = await this.question();
    if (!asked?.answers[answer] || asked.opened !== undefined) return null;
    const { kanji, name, said } = asked.answers[answer];
    const gate = { id: asked.id, answer, kanji, name, ...(said && { said }), ready: false, at: now(), until: now() + openedDays * day };
    await storage.put({ question: { ...asked, opened: answer }, gates: [gate, ...(await this.gates())].slice(0, maxGates) });
    return this.tell();
  }

  /** Says that what is behind a gate is in the app now, or forgets the gate. Null for one that is not there. */
  async finish(id, ready) {
    const gates = await this.gates();
    if (!gates.some((gate) => gate.id === id)) return null;
    await this.ctx.storage.put('gates', ready
      ? gates.map((gate) => (gate.id === id ? { ...gate, ready: true, until: now() + readyDays * day } : gate))
      : gates.filter((gate) => gate.id !== id));
    return this.tell();
  }

  /** How the app was arranged, the last time first. Empty until the owner does it once. */
  async houses(limit = keptHouses + 1) {
    return [...(await this.ctx.storage.list({ prefix: 'house:', reverse: true, limit })).values()];
  }

  /** Arranges every app, and keeps how it was before. */
  async arrange(house) {
    const { storage } = this.ctx;
    const [last] = await this.houses(1);
    const at = Math.max(now(), (last?.at ?? 0) + 1);
    await storage.put(`house:${String(at).padStart(15, '0')}`, { at, house });
    const all = [...(await storage.list({ prefix: 'house:' })).keys()];
    await storage.delete(all.slice(0, -(keptHouses + 1)));
    this.send(houseFrame(house));
    return this.arrangement();
  }

  async arrangement() {
    const [last, ...before] = await this.houses();
    return { house: last?.house ?? null, before };
  }

  async state() {
    return { apps: this.apps(), ...(await this.stands()) };
  }

  /** Puts a message, summon or sky in every app, or takes it back with null. */
  async put(kind, thing) {
    if (thing) await this.ctx.storage.put(kind, thing);
    else await this.ctx.storage.delete(kind);
    return this.tell();
  }

  /** Gives a look its days, or takes it out of the year without dates. */
  async plan(name, dates) {
    const others = (await this.looks()).filter((look) => look.name !== name);
    const looks = dates ? [...others, { name, ...dates }].sort((a, b) => a.from - b.from) : others;
    await this.ctx.storage.put('looks', looks);
    return this.tell();
  }

  /** The notifications and versions that are out, read again only when they change. */
  async news() {
    return (await this.ctx.storage.get('news')) ?? this.readNews();
  }

  async readNews() {
    const news = await allNews(this.env);
    await this.ctx.storage.put('news', news);
    return news;
  }

  async tellNews() {
    this.send(newsFrame(await this.readNews()));
  }

  /** Tells every app how the world stands now. */
  async tell() {
    this.send(await this.frame());
    return this.state();
  }

  send(text) {
    for (const ws of this.ctx.getWebSockets()) {
      try { ws.send(text); } catch { /* closing */ }
    }
  }

  /** Lets lightning strike in every app at once. Nothing of it stays. */
  async strike() {
    this.send(JSON.stringify({ t: 'strike', at: now() }));
    return this.state();
  }

  async frame() {
    return JSON.stringify({ t: 'world', ...(await this.stands()) });
  }

  /** Apps have nothing to say here, and every word would wake the hub. */
  webSocketMessage(ws) {
    ws.close(1008, 'listen only');
  }
}

const newsFrame = ({ notices, releases }) => JSON.stringify({ t: 'notices', now: now(), notices: notices.filter((n) => n.expires > now()), releases });
const houseFrame = (house) => JSON.stringify({ t: 'house', house });

export const world = (env) => env.WORLD.get(env.WORLD.idFromName('world'));

/** GET /world: the connection of an app. */
export function joinWorld(request, env) {
  if (request.headers.get('upgrade') !== 'websocket') throw new HttpError(426, 'websocket only');
  if (!connectLimit.allow(clientIP(request))) throw new HttpError(429, 'Too many tries. Wait a few minutes.');
  return world(env).fetch(new Request('https://world/', { headers: { upgrade: 'websocket' } }));
}

/** Only the owner's account, whatever roles others have. */
export async function requireOwner(request, env) {
  const auth = await authorize(request, env);
  if (!(await isOwner(env, auth.account))) throw new HttpError(403, 'Only the owner can do this.');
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

/** Where the catalogs keep their pictures. Apps load from nowhere else. */
const pictureHosts = ['anilist.co', 'trakt.tv'];

function picture(value) {
  const url = URL.parse(typeof value === 'string' ? value : '');
  const known = url?.protocol === 'https:' && pictureHosts.some((host) => url.hostname === host || url.hostname.endsWith(`.${host}`));
  return known && url.href.length <= 300 ? url.href : '';
}

const whole = (value) => (Number.isInteger(value) && value > 0 ? value : 0);
const share = (value) => (typeof value === 'number' && value > 0 && value <= 100 ? value : 0);
const words = (value) => (Array.isArray(value) ? value.slice(0, 8).map((v) => clip(v, 40)).filter(Boolean) : []);

/** An anime as AniList describes it, cut down to what a Home shows. */
function readAnime(a) {
  const id = whole(a.id);
  const name = clip(a.title?.english, 200);
  if (!id || !name) throw new HttpError(400, 'That title has no name or number.');
  if (a.isAdult) throw new HttpError(400, '18+ titles stay off Home.');
  return {
    id,
    idMal: whole(a.idMal),
    title: { english: name, native: clip(a.title?.native, 200) },
    coverImage: { large: picture(a.coverImage?.large), extraLarge: picture(a.coverImage?.extraLarge) },
    bannerImage: picture(a.bannerImage),
    description: clip(a.description, 600),
    format: clip(a.format, 24),
    status: clip(a.status, 24),
    seasonYear: whole(a.seasonYear),
    episodes: whole(a.episodes),
    duration: whole(a.duration),
    averageScore: share(a.averageScore),
    genres: words(a.genres),
  };
}

/** A film or series as Trakt describes it, cut down the same way. */
function readTitle(t) {
  const trakt = whole(t.trakt);
  const name = clip(t.title, 200);
  if (!trakt || !name || !['movie', 'show'].includes(t.kind)) throw new HttpError(400, 'That title has no name or number.');
  return {
    kind: t.kind,
    trakt,
    imdb: clip(t.imdb, 24),
    tmdb: whole(t.tmdb),
    slug: clip(t.slug, 200),
    title: name,
    year: whole(t.year),
    original: clip(t.original, 200),
    overview: clip(t.overview, 600),
    poster: picture(t.poster),
    fanart: picture(t.fanart),
    runtime: whole(t.runtime),
    genres: words(t.genres),
    rating: share(t.rating),
    status: clip(t.status, 40),
    language: clip(t.language, 8),
  };
}

/** What stands for hours from now on. */
export function standsFor(hours, thing) {
  const at = now();
  const kept = Math.min(Math.max(Math.round(Number(hours) || 24), 1), maxHours);
  return { id: crypto.randomUUID(), ...thing, at, until: at + kept * hour };
}

/** What the owner says: words, a drawing or both. */
function readMessage(body) {
  const text = String(body.text ?? '').replace(/[\u0000-\u0009\u000b-\u001f\u007f]/g, '').trim();
  if ([...text].length > maxText) throw new HttpError(400, `A message has at most ${maxText} letters.`);
  const drawing = readDrawing(body.drawing);
  if (!text && !drawing) throw new HttpError(400, 'Write or draw something first.');
  return { text, ...readSaid(body.said, 2 * maxText), ...(drawing ? { drawing } : {}), ...readFinish(body.finish) };
}

/** The title the owner puts on top of every Home. */
function readSummon(body) {
  if (body.anime) return { anime: readAnime(body.anime) };
  if (body.title) return { title: readTitle(body.title) };
  throw new HttpError(400, 'Pick a title first.');
}

/** The days of a look, in milliseconds. */
function readDates({ from, until, finish }) {
  const last = now() + maxDays * day;
  if (!whole(from) || !whole(until) || until <= from || until <= now() || until > last) {
    throw new HttpError(400, 'Pick days that are still to come.');
  }
  return { from, until, ...readFinish(finish) };
}

/**
 * /owner/world/looks/<name>: POST gives a look its days, DELETE takes it back.
 * Apps skip a name they don't know, so a new look needs nothing here.
 */
export async function ownerLook(request, env, name) {
  await requireOwner(request, env);
  if (!lookName.test(name)) throw new HttpError(404, 'not found');
  if (request.method === 'DELETE') return json(await world(env).plan(name, null));
  if (request.method !== 'POST') throw new HttpError(404, 'not found');
  return json(await world(env).plan(name, readDates(await readJSON(request, maxBody))));
}

/**
 * The sky the owner puts over every app: its weather, its hour or both, until
 * a moment or until it is taken back. What is left out stays the app's own.
 */
function readSky({ kind = null, hour: at = null, until = null }) {
  if (kind !== null && !skyKinds.includes(kind)) throw new HttpError(400, 'No such weather.');
  if (at !== null && !(typeof at === 'number' && at >= 0 && at < 24)) throw new HttpError(400, 'No such hour.');
  if (kind === null && at === null) throw new HttpError(400, 'Pick a weather or an hour first.');
  if (until !== null && (!whole(until) || until <= now() || until > now() + maxHours * hour)) {
    throw new HttpError(400, 'Pick a time that is still to come.');
  }
  return { id: crypto.randomUUID(), kind, hour: at, at: now(), until };
}

/**
 * /owner/world/sky: POST puts a sky over every app, DELETE gives each its own
 * back. POST /owner/world/sky/strike is one lightning, everywhere at once.
 */
export async function ownerSky(request, env, strike = false) {
  await requireOwner(request, env);
  if (strike) return json(await world(env).strike());
  if (request.method === 'DELETE') return json(await world(env).put('sky', null));
  if (request.method !== 'POST') throw new HttpError(404, 'not found');
  return json(await world(env).put('sky', readSky(await readJSON(request, maxBody))));
}

/**
 * /owner/world: GET counts the open apps and shows what stands. POST to it
 * sends a message and to /owner/world/summon a title; DELETE takes either
 * back.
 */
export async function ownerWorld(request, env, kind = 'message') {
  await requireOwner(request, env);
  if (request.method === 'GET') return json(await world(env).state());
  if (request.method === 'DELETE') return json(await world(env).put(kind, null));
  if (request.method !== 'POST') throw new HttpError(404, 'not found');
  const body = await readJSON(request, maxBody);
  const thing = kind === 'summon' ? readSummon(body) : readMessage(body);
  return json(await world(env).put(kind, standsFor(body.hours, thing)));
}

const lookName = /^[a-z]{3,20}$/;
const tooMuch = () => new HttpError(400, 'That is more than an app can show.');

/**
 * An arrangement as the owner's app sends it. Apps skip what they don't know,
 * so a new kind of block or setting needs nothing here: only its size is
 * checked, and what could come from somewhere else, as titles, pictures and
 * links.
 */
function readHouse(value, key = '', depth = 0) {
  if (depth > 12) throw tooMuch();
  if (value === null || typeof value === 'boolean' || typeof value === 'number') return value;
  if (typeof value === 'string') {
    const text = value.replace(/[\u0000-\u0009\u000b-\u001f\u007f]/g, '');
    if (text.length > 4000) throw tooMuch();
    if (key === 'picture' && text && !picture(text)) throw new HttpError(400, 'Pictures come from the catalogs only.');
    if (key === 'link' && text && URL.parse(text)?.protocol !== 'https:') throw new HttpError(400, 'A link starts with https://');
    return text;
  }
  if (Array.isArray(value)) {
    if (value.length > 400) throw tooMuch();
    if (key === 'shows') return value.map((show) => readSummon(show ?? {}));
    return value.map((one) => readHouse(one, key, depth + 1));
  }
  const entries = Object.entries(value);
  if (entries.length > 1000 || entries.some(([name]) => name.length > 400)) throw tooMuch();
  // The words of a link are by language, and are links still.
  return Object.fromEntries(entries.map(([name, one]) => [name, readHouse(one, key === 'link' ? key : name, depth + 1)]));
}

/** How the owner dressed what is sent: its colours, an effect and a line. */
export function readFinish(finish) {
  if (finish === undefined || finish === null) return {};
  if (typeof finish !== 'object' || Array.isArray(finish)) throw new HttpError(400, 'bad finish');
  if (JSON.stringify(finish).length > maxFinish) throw tooMuch();
  return { finish: readHouse(finish) };
}

/**
 * /owner/world/house: GET shows how every app is arranged and how it was
 * before, POST arranges them.
 */
export async function ownerHouse(request, env) {
  await requireOwner(request, env);
  if (request.method === 'GET') return json(await world(env).arrangement());
  if (request.method !== 'POST') throw new HttpError(404, 'not found');
  const house = readHouse(await readJSON(request, maxHouse));
  if (house === null || typeof house !== 'object' || Array.isArray(house)) throw new HttpError(400, 'bad arrangement');
  if (Array.isArray(house.looks) && house.looks.some((look) => !lookName.test(look?.name))) throw new HttpError(400, 'A look is named with 3 to 20 small letters.');
  return json(await world(env).arrange(house));
}
