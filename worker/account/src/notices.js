// Notifications for the apps. The owner writes one with the bot's /notify;
// the apps ask GET /v1/notices about once an hour and show what is new. No
// sign-in is needed and nothing about who asked is kept. The app decides
// what pops up: it remembers the ids it showed, and old ones only go in its
// inbox.
//
// A newer app version is listed too, made from the release data the update
// check reads, so nobody has to send that by hand.

import { authorize } from './sessions.js';
import { HttpError, json, readJSON, now, clip } from './util.js';

const day = 24 * 60 * 60 * 1000;
export const maxDays = 30;
const releaseTTL = 10 * 60;

export const platforms = ['android', 'tv', 'windows', 'macos', 'linux'];

/** Where a notice may link to: the sites the app opens in a browser. */
const linkHosts = ['otakase.com', 'otakase.xyverion.com', 'discord.com', 'discord.gg', 'anilist.co', 'myanimelist.net', 'trakt.tv'];

/** 26.8.0 or 26.8.0-dev.41 as numbers that compare in order, or null. */
export function versionParts(text) {
  const m = /^v?(\d{1,3})\.(\d{1,3})(?:\.(\d{1,3}))?(?:-dev\.(\d{1,9}))?$/.exec(text || '');
  return m && [Number(m[1]), Number(m[2]), Number(m[3] || 0), m[4] === undefined ? Infinity : Number(m[4])];
}

export function compareVersions(a, b) {
  for (let i = 0; i < 4; i++) if (a[i] !== b[i]) return a[i] < b[i] ? -1 : 1;
  return 0;
}

function wanted(row, os, version) {
  if (row.platforms && !row.platforms.split(',').includes(os)) return false;
  if (!row.from_version && !row.to_version) return true;
  if (!version) return false;
  if (row.from_version && compareVersions(version, versionParts(row.from_version)) < 0) return false;
  return !row.to_version || compareVersions(version, versionParts(row.to_version)) <= 0;
}

const shown = (row) => ({
  id: `n${row.id}`,
  title: row.title,
  text: row.body,
  ...(row.action ? { action: JSON.parse(row.action) } : {}),
  at: row.created,
  expires: row.expires,
});

/** The newest release or dev build: {version, at}, or null. */
async function release(file, ctx) {
  const cache = caches.default;
  const key = new Request(`https://account.otakase.com/v1/notices/${file}`);
  const hit = await cache.match(key);
  if (hit) return hit.json();
  let found = null;
  for (const host of ['otakase.com', 'otakase.xyverion.com']) {
    try {
      const r = await fetch(`https://${host}/download/${file}`, { signal: AbortSignal.timeout(5000) });
      if (!r.ok) continue;
      const data = await r.json();
      const version = String((data.tag_name === 'dev' ? data.version : data.tag_name) || '').replace(/^v/, '');
      const at = Date.parse(data.published_at || '');
      if (versionParts(version) && at) found = { version, at };
      break;
    } catch { /* try the other address */ }
  }
  // A failed lookup is kept too, so an outage is not asked about per app.
  ctx.waitUntil(cache.put(key, new Response(JSON.stringify(found), { headers: { 'cache-control': `public, max-age=${releaseTTL}` } })));
  return found;
}

async function updateNotice(url, version, ctx) {
  if (url.searchParams.get('updates') !== '1' || !version) return null;
  const files = ['latest.json', ...(url.searchParams.get('dev') === '1' ? ['dev.json'] : [])];
  const newest = (await Promise.all(files.map((f) => release(f, ctx))))
    .filter((r) => r && compareVersions(versionParts(r.version), version) > 0)
    .sort((a, b) => compareVersions(versionParts(b.version), versionParts(a.version)))[0];
  return newest ? {
    id: `v${newest.version}`,
    title: `Otakase ${newest.version} is out`,
    text: 'Open About & updates to install it.',
    action: { kind: 'update', label: 'Update' },
    at: newest.at,
    expires: newest.at + 365 * day,
  } : null;
}

/** GET /v1/notices?os=&v=&updates=&dev=: what this app should list. */
export async function notices(request, env, ctx) {
  const url = new URL(request.url);
  const os = url.searchParams.get('os') || '';
  const version = versionParts(url.searchParams.get('v'));
  // A signed-in app also gets the tests sent to its account. A sign-in that
  // ran out must not hide the rest.
  let account = '';
  if (request.headers.get('authorization')) {
    try { account = (await authorize(request, env)).account; } catch { /* the public ones */ }
  }
  const rows = await env.DB.prepare("SELECT * FROM notices WHERE expires > ? AND account IN ('', ?) ORDER BY id DESC LIMIT 50")
    .bind(now(), account).all();
  const list = rows.results.filter((r) => wanted(r, os, version)).map(shown);
  const update = await updateNotice(url, version, ctx);
  if (update) list.push(update);
  // now: a device with a wrong clock still knows how old each one is.
  return json({ now: now(), notices: list.sort((a, b) => b.at - a.at) });
}

// ---- Called by the bot -----------------------------------------------------

function readAction(value) {
  if (!value || !value.kind) return '';
  if (value.kind === 'update') return JSON.stringify({ kind: 'update', label: 'Update' });
  if (value.kind === 'show') {
    const id = Number(value.anilist_id);
    if (!Number.isInteger(id) || id < 1) throw new HttpError(400, 'That is not an AniList show.');
    return JSON.stringify({ kind: 'show', label: 'Open show', anilist_id: id });
  }
  let link = null;
  try { link = new URL(value.url); } catch { /* answered below */ }
  if (value.kind !== 'link' || !link || link.protocol !== 'https:' || link.port || link.username || !linkHosts.includes(link.hostname)) {
    throw new HttpError(400, `Links can only go to ${linkHosts.join(', ')}.`);
  }
  return JSON.stringify({ kind: 'link', label: 'Open link', url: link.href });
}

function readVersion(value) {
  const text = clip(value, 40).replace(/^v/, '');
  if (text && !versionParts(text)) throw new HttpError(400, `"${text}" is not a version like 26.8.0.`);
  return text;
}

/** Only the owner sends to every app, whatever the bot let through. */
function requireOwner(env, discord) {
  if (!env.ADMIN_DISCORD_ID || discord !== env.ADMIN_DISCORD_ID) throw new HttpError(403, 'Only the owner can send notifications.');
}

export async function botNotices(request, env, accountByDiscord) {
  const url = new URL(request.url);
  if (request.method === 'GET') {
    requireOwner(env, url.searchParams.get('discord'));
    const rows = await env.DB.prepare('SELECT * FROM notices WHERE expires > ? ORDER BY id DESC LIMIT 25').bind(now()).all();
    return json({ notices: rows.results.map((r) => ({ ...shown(r), platforms: r.platforms, from: r.from_version, to: r.to_version, test: r.account !== '' })) });
  }
  if (request.method === 'DELETE') {
    requireOwner(env, url.searchParams.get('discord'));
    const id = /^n(\d{1,12})$/.exec(url.searchParams.get('id') || '');
    if (!id) throw new HttpError(400, 'bad id');
    const r = await env.DB.prepare('DELETE FROM notices WHERE id = ?').bind(Number(id[1])).run();
    return json({ ok: true, removed: r.meta.changes });
  }
  if (request.method !== 'POST') throw new HttpError(404, 'not found');
  const body = await readJSON(request);
  requireOwner(env, body.discord);
  const key = clip(body.key, 64);
  const title = clip(body.title, 80);
  const text = String(body.text ?? '').replace(/[\u0000-\u0009\u000b-\u001f\u007f]/g, '').trim().slice(0, 500);
  if (!key || !title) throw new HttpError(400, 'A notification needs a title.');
  const targets = Array.isArray(body.platforms) ? body.platforms : [];
  if (targets.some((p) => !platforms.includes(p))) throw new HttpError(400, 'bad platform');
  const from = readVersion(body.from);
  const to = readVersion(body.to);
  if (from && to && compareVersions(versionParts(from), versionParts(to)) > 0) throw new HttpError(400, 'The version range is backwards.');
  const action = readAction(body.action);
  let days = Math.min(Math.max(Math.round(Number(body.days) || 14), 1), maxDays);
  let account = '';
  if (body.test === true) {
    account = (await accountByDiscord(env, body.discord))?.id || '';
    if (!account) throw new HttpError(404, 'Sign in to your Otakase account with Discord in the app first.');
    days = 1;
  }
  const at = now();
  await env.DB.batch([
    env.DB.prepare('DELETE FROM notices WHERE expires < ?').bind(at),
    env.DB.prepare('INSERT OR IGNORE INTO notices (key, title, body, action, platforms, from_version, to_version, account, created, expires) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)')
      .bind(key, title, text, action, targets.join(','), from, to, account, at, at + days * day),
  ]);
  const row = await env.DB.prepare('SELECT * FROM notices WHERE key = ?').bind(key).first();
  return json({ notice: shown(row) });
}
