// Notifications for the apps. The owner writes one with the bot's /notify;
// open apps hear of it over the connection they keep to the World, closed
// Android phones are woken by a push, and every app can ask GET /v1/notices.
// No sign-in is needed and nothing about who asked is kept. The app decides
// what pops up: it remembers the ids it showed, and old ones only go in its
// inbox.
//
// A newer app version is listed too, made from the release data the update
// check reads, so nobody has to send that by hand. The release workflow says
// when there is one (POST /v1/release).

import { authorize } from './sessions.js';
import { push } from './push.js';
import { hubOf } from './windows.js';
import { world } from './world.js';
import { HttpError, json, readJSON, now, clip } from './util.js';

const day = 24 * 60 * 60 * 1000;
export const maxDays = 30;

/** How old what is known about releases may get before an app's ask renews it. */
const lookAgain = 60 * 60 * 1000;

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
  ...(row.account ? { test: true } : {}),
});

const files = ['latest.json', 'dev.json'];

/** The newest release or dev build on the update site: {version, at}, or null. */
async function askSite(file) {
  for (const host of ['otakase.com', 'otakase.xyverion.com']) {
    try {
      const r = await fetch(`https://${host}/download/${file}`, { signal: AbortSignal.timeout(5000) });
      if (!r.ok) continue;
      const data = await r.json();
      const version = String((data.tag_name === 'dev' ? data.version : data.tag_name) || '').replace(/^v/, '');
      const at = Date.parse(data.published_at || '');
      return versionParts(version) && at ? { version, at } : null;
    } catch { /* try the other address */ }
  }
  return null;
}

/**
 * Asks the update site for both files and keeps the answers. Lists what is
 * newer than before, 'latest' or 'dev', or is null when nothing changed. The
 * first answer ever is no news.
 */
async function lookForReleases(env) {
  // Kept first, so an outage is not asked about by every app.
  await env.DB.batch(files.map((file) => env.DB.prepare(
    'INSERT INTO releases (file, checked) VALUES (?, ?) ON CONFLICT (file) DO UPDATE SET checked = excluded.checked',
  ).bind(file, now())));
  let changed = false;
  const news = [];
  await Promise.all(files.map(async (file) => {
    const found = await askSite(file);
    if (!found) return;
    const { version } = await env.DB.prepare('SELECT version FROM releases WHERE file = ?').bind(file).first();
    if (version === found.version) return;
    // Two looks at once: only one of them changes the row.
    const r = await env.DB.prepare('UPDATE releases SET version = ?, at = ? WHERE file = ? AND version = ?')
      .bind(found.version, found.at, file, version).run();
    if (!r.meta.changes) return;
    changed = true;
    if (version && compareVersions(versionParts(found.version), versionParts(version)) > 0) news.push(file.replace('.json', ''));
  }));
  return changed ? news : null;
}

/**
 * Tells the open apps how the news stands and wakes the closed phones it is
 * about. look asks the update site first; true when there was a new version.
 */
export async function sendNews(env, { about = [], look = false, wake = (what) => push(env).wake(what) } = {}) {
  const versions = look ? await lookForReleases(env) : [];
  if (!versions) return false;
  await world(env).tellNews();
  for (const what of [...about, ...versions]) await wake(what);
  return versions.length > 0;
}

const releaseNotice = ({ version, at }) => ({
  id: `v${version}`,
  title: `Otakase ${version} is out`,
  text: 'Open About & updates to install it.',
  action: { kind: 'update', label: 'Update' },
  at,
  expires: at + 365 * day,
});

/** The releases known now, a dev build marked. */
const readReleases = (rows) => rows.filter((row) => row.version)
  .map((row) => ({ version: row.version, dev: row.file === 'dev.json', notice: releaseNotice(row) }));

/**
 * Everything that is running, for the apps to pick from as [notices] does:
 * each notice with its platforms and versions, and the newest versions.
 */
export async function allNews(env) {
  const [rows, versions] = await env.DB.batch([
    env.DB.prepare("SELECT * FROM notices WHERE expires > ? AND account = '' ORDER BY id DESC LIMIT 50").bind(now()),
    env.DB.prepare('SELECT * FROM releases'),
  ]);
  return {
    notices: rows.results.map((r) => ({ ...shown(r), platforms: r.platforms ? r.platforms.split(',') : [], from: r.from_version, to: r.to_version })),
    releases: readReleases(versions.results),
  };
}

function updateNotice(url, version, rows) {
  if (url.searchParams.get('updates') !== '1' || !version) return null;
  const dev = url.searchParams.get('dev') === '1';
  const newest = readReleases(rows)
    .filter((r) => (dev || !r.dev) && compareVersions(versionParts(r.version), version) > 0)
    .sort((a, b) => compareVersions(versionParts(b.version), versionParts(a.version)))[0];
  return newest?.notice ?? null;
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
  const versions = () => env.DB.prepare('SELECT * FROM releases');
  let [rows, known] = await env.DB.batch([
    env.DB.prepare("SELECT * FROM notices WHERE expires > ? AND account IN ('', ?) ORDER BY id DESC LIMIT 50").bind(now(), account),
    versions(),
  ]);
  if (url.searchParams.get('updates') === '1') {
    // The release workflow says when to look. This is for when it did not.
    const looked = known.results.length ? Math.min(...known.results.map((r) => r.checked)) : 0;
    if (looked < now() - lookAgain) {
      const looking = sendNews(env, { look: true }).catch((e) => console.error('release check', e && e.message));
      if (looked) ctx.waitUntil(looking);
      else {
        await looking;
        known = await versions().all();
      }
    }
  }
  const list = rows.results.filter((r) => wanted(r, os, version)).map(shown);
  const update = updateNotice(url, version, known.results);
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

/** A test goes to the devices of its account, the rest to every app. */
async function tellApps(env, ctx, account, about) {
  const telling = account
    ? hubOf(env, account).fetch('https://hub/notify', { method: 'POST', headers: { 'x-account': account }, body: JSON.stringify({ t: 'notices' }) })
    : sendNews(env, { about });
  // It is in the list by now, so an app that is not reached hears of it later.
  ctx.waitUntil(telling.catch((e) => console.error('telling apps', e && e.message)));
}

export async function botNotices(request, env, ctx, accountByDiscord) {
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
    const gone = await env.DB.prepare('DELETE FROM notices WHERE id = ? RETURNING account').bind(Number(id[1])).all();
    if (gone.results.length) await tellApps(env, ctx, gone.results[0].account, []);
    return json({ ok: true, removed: gone.results.length });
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
  const [, made] = await env.DB.batch([
    env.DB.prepare('DELETE FROM notices WHERE expires < ?').bind(at),
    env.DB.prepare('INSERT OR IGNORE INTO notices (key, title, body, action, platforms, from_version, to_version, account, created, expires) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)')
      .bind(key, title, text, action, targets.join(','), from, to, account, at, at + days * day),
  ]);
  const row = await env.DB.prepare('SELECT * FROM notices WHERE key = ?').bind(key).first();
  // The same draft sent again is no news.
  if (made.meta.changes) await tellApps(env, ctx, account, !targets.length || targets.includes('android') ? ['news'] : []);
  return json({ notice: shown(row) });
}
