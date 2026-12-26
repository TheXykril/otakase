import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import worker from '../src/index.js';
import { base, callJSON, fakeOutside } from './helpers.js';
import { createExecutionContext, waitOnExecutionContext } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { cellOf, readSky } from '../src/sky.js';

let asked, answer;

beforeEach(() => {
  asked = [];
  answer = () => Response.json({ current: { weather_code: 63, cloud_cover: 97, wind_speed_10m: 21.6 } });
  const inner = fakeOutside().getMockImplementation();
  vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
    const request = new Request(input, init), url = new URL(request.url);
    if (!url.hostname.endsWith('open-meteo.com')) return inner(input, init);
    asked.push(request);
    return answer(url);
  });
});
afterEach(() => vi.restoreAllMocks());

/** Asks from a connection that Cloudflare places at [cf]. */
async function from(cf, path = '/v1/sky') {
  const ctx = createExecutionContext();
  const request = new Request(base + path, { cf, headers: { 'cf-connecting-ip': '10.9.8.7', cookie: 'a=b' } });
  const r = await worker.fetch(request, env, ctx);
  await waitOnExecutionContext(ctx);
  return { status: r.status, body: await r.json() };
}

describe('the sky outside', () => {
  it('is the weather around the place of the connection', async () => {
    const r = await from({ latitude: '10.12345', longitude: '20.98765', city: 'Kaunas' });
    expect(r).toEqual({ status: 200, body: { at: [10, 21], place: 'Kaunas', sky: { kind: 'rain', much: 0.7, cloud: 0.97, wind: 22 } } });
    const [ask] = asked;
    expect(ask.url).toContain('latitude=10&longitude=21&');
    expect([...ask.headers.keys()], 'nothing of the person goes along').toEqual([]);
  });

  it('is asked for once per cell', async () => {
    const [a, b, c] = [await from({ latitude: '11.1', longitude: '20.9' }), await from({ latitude: '10.9', longitude: '21.2' }), await from({ latitude: '12', longitude: '21' })];
    expect(a.body.sky).toEqual(b.body.sky);
    expect(c.body.at).toEqual([12, 21]);
    expect(asked).toHaveLength(2);
  });

  it('can be the one of a typed town', async () => {
    const r = await from({ latitude: '10', longitude: '20', city: 'Kaunas' }, '/v1/sky?at=35.7,139.6');
    expect(r.body).toMatchObject({ at: [35.5, 139.5], place: '', sky: { kind: 'rain' } });
    for (const at of ['', 'x,y', '91,0', '0,181', '5']) expect((await from({}, `/v1/sky?at=${at}`)).status).toBe(400);
  });

  it('is empty where the place is not known or the weather does not answer', async () => {
    expect((await from({})).body).toEqual({ at: null, place: '', sky: null });
    answer = () => new Response('busy', { status: 429 });
    expect((await from({ latitude: '-13', longitude: '20' })).body).toEqual({ at: [-13, 20], place: '', sky: null });
    await from({ latitude: '-13', longitude: '20' });
    expect(asked, 'not asked again at once').toHaveLength(1);
  });

  it('lists towns by name', async () => {
    answer = () => Response.json({ results: [
      { name: 'Kaunas', latitude: 54.9, longitude: 23.9, country: 'Lithuania', admin1: 'Kaunas' },
      { name: 'Nowhere' },
    ] });
    const r = await callJSON('/v1/sky/towns?name=Kaun%20as');
    expect(r.body).toEqual({ towns: [{ name: 'Kaunas', land: 'Kaunas, Lithuania', at: [55, 24] }] });
    expect(asked[0].url).toContain('name=Kaun%20as&');
    expect((await callJSON('/v1/sky/towns?name=K')).body).toEqual({ towns: [] });
    answer = () => new Response('no', { status: 500 });
    expect((await callJSON('/v1/sky/towns?name=Elsewhere')).status).toBe(503);
    expect(asked).toHaveLength(2);
  });

  it('knows every weather', () => {
    const kind = (weather_code, cloud_cover = 50) => readSky({ weather_code, cloud_cover, wind_speed_10m: 5 }).kind;
    expect([kind(0, 0), kind(2, 45), kind(2, 80), kind(3, 100)]).toEqual(['clear', 'clear', 'clouds', 'clouds']);
    expect([45, 51, 67, 71, 81, 86, 95, 99].map((code) => kind(code))).toEqual(['fog', 'rain', 'rain', 'snow', 'rain', 'snow', 'thunder', 'thunder']);
    expect(readSky({})).toBeNull();
    expect(readSky(undefined)).toBeNull();
    expect(readSky({ weather_code: 0 })).toEqual({ kind: 'clear', much: 0, cloud: 0, wind: 0 });
  });

  it('rounds a place before anything else', () => {
    expect(cellOf('-0.1', '0.2')).toEqual([0, 0]);
    expect(cellOf('54.6872', '25.2797')).toEqual([54.5, 25.5]);
    expect(cellOf(undefined, undefined)).toBeNull();
    expect(cellOf(null, null)).toBeNull();
  });
});
