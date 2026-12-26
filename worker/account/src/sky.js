// The weather outside, for the sky around an app's Home. An app asks about
// once an hour. Where it is comes from its connection, only roughly, or from
// a town that was typed in. No sign-in is needed and nothing about who asked
// is kept: a place is rounded to a cell of about 50 km before anything is
// done with it, and only the weather of that cell is cached.
//
// Weather and towns come from Open-Meteo (CC BY 4.0), which sees the cell and
// never the app.

import { HttpError, RateLimit, clientIP, clip, json } from './util.js';

/** How long the weather of a cell is kept, and how long that it was not to be had. */
const keptFor = 45 * 60;
const failedFor = 10 * 60;
const townsKeptFor = 24 * 60 * 60;

export const skyKinds = ['clear', 'clouds', 'rain', 'thunder', 'snow', 'fog'];

/** Sky and how much of it, by the weather codes of the WMO from 45 on. */
const codes = {
  45: ['fog', 0.8], 48: ['fog', 1],
  51: ['rain', 0.2], 53: ['rain', 0.3], 55: ['rain', 0.45], 56: ['rain', 0.3], 57: ['rain', 0.45],
  61: ['rain', 0.4], 63: ['rain', 0.7], 65: ['rain', 1], 66: ['rain', 0.5], 67: ['rain', 0.9],
  71: ['snow', 0.4], 73: ['snow', 0.7], 75: ['snow', 1], 77: ['snow', 0.4],
  80: ['rain', 0.5], 81: ['rain', 0.75], 82: ['rain', 1],
  85: ['snow', 0.5], 86: ['snow', 1],
  95: ['thunder', 0.7], 96: ['thunder', 0.85], 99: ['thunder', 1],
};

// People behind one mobile network share an address, so this is wide.
const askLimit = new RateLimit(120, 10 * 60 * 1000);

/** A latitude and a longitude rounded to their cell, or null. */
export function cellOf(lat, lon) {
  const at = [lat, lon].map((n) => (n === null || n === undefined || n === '' ? NaN : Number(n)));
  if (!at.every(Number.isFinite) || Math.abs(at[0]) > 90 || Math.abs(at[1]) > 180) return null;
  // Adding 0 turns -0 into 0.
  return at.map((n) => Math.round(n * 2) / 2 + 0);
}

/** What Open-Meteo says now as {kind, much, cloud, wind}, or null. */
export function readSky(now) {
  if (!Number.isInteger(now?.weather_code)) return null;
  const share = (n) => Math.min(Math.max(Number(n) || 0, 0), 1);
  const cloud = share(now.cloud_cover / 100);
  const [kind, much] = codes[now.weather_code] ?? [cloud < 0.6 ? 'clear' : 'clouds', cloud];
  return { kind, much, cloud, wind: Math.min(Math.max(Math.round(Number(now.wind_speed_10m) || 0), 0), 200) };
}

/** An answer of Open-Meteo made smaller with [read], kept in Cloudflare's cache. */
async function asked(url, name, ttl, read, ctx) {
  const cache = caches.default;
  const key = new Request(`https://account.otakase.com/v1/sky/${name}`);
  const hit = await cache.match(key);
  if (hit) return hit.json();
  let found = null;
  try {
    const r = await fetch(url, { signal: AbortSignal.timeout(5000) });
    if (r.ok) found = read(await r.json());
  } catch { /* the app keeps what it had */ }
  const age = found ? ttl : failedFor;
  ctx.waitUntil(cache.put(key, new Response(JSON.stringify(found), { headers: { 'cache-control': `public, max-age=${age}` } })));
  return found;
}

function weather([lat, lon], ctx) {
  const url = `https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}&current=weather_code,cloud_cover,wind_speed_10m`;
  return asked(url, `cell/${lat},${lon}`, keptFor, (said) => readSky(said.current), ctx);
}

/**
 * GET /v1/sky: the weather where the app is, or at ?at=<latitude>,<longitude>.
 * The app works out sunrise and sunset from the cell by itself.
 */
export async function skyHere(request, ctx, url) {
  if (!askLimit.allow(clientIP(request))) throw new HttpError(429, 'Too many tries. Wait a few minutes.');
  const typed = url.searchParams.get('at');
  const at = typed === null ? cellOf(request.cf?.latitude, request.cf?.longitude) : cellOf(...typed.split(',', 2));
  if (!at && typed !== null) throw new HttpError(400, 'bad place');
  return json({
    at,
    place: typed === null ? clip(request.cf?.city, 60) : '',
    sky: at && (await weather(at, ctx)),
  });
}

/** GET /v1/sky/towns?name=: towns with that name, the biggest ones first. */
export async function skyTowns(request, ctx, url) {
  if (!askLimit.allow(clientIP(request))) throw new HttpError(429, 'Too many tries. Wait a few minutes.');
  const name = clip(url.searchParams.get('name'), 60);
  if (name.length < 2) return json({ towns: [] });
  const search = `https://geocoding-api.open-meteo.com/v1/search?name=${encodeURIComponent(name)}&count=8&language=en&format=json`;
  const read = (said) => (said.results ?? []).flatMap((town) => {
    const at = cellOf(town.latitude, town.longitude);
    return at ? [{ name: clip(town.name, 60), land: clip([town.admin1, town.country].filter(Boolean).join(', '), 90), at }] : [];
  });
  const towns = await asked(search, `towns/${encodeURIComponent(name.toLowerCase())}`, townsKeptFor, read, ctx);
  if (!towns) throw new HttpError(503, 'The list of towns does not answer. Try again later.');
  return json({ towns });
}
