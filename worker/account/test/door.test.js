import { afterEach, describe, expect, it, vi } from 'vitest';
import { callJSON, fakeOutside, signedIn } from './helpers.js';

const users = { alice: { id: '222222222222222222', username: 'alice' }, bob: { id: '333333333333333333', username: 'bob' } };
const address = 'tv:APA91b'.padEnd(40, 'x');
afterEach(() => vi.restoreAllMocks());

/** Google's push service. Returns the addresses it was asked to wake. */
function outside(status = () => 201) {
  const rung = [];
  const spy = fakeOutside({ users });
  const inner = spy.getMockImplementation();
  spy.mockImplementation(async (input, init) => {
    const request = new Request(input, init);
    const url = new URL(request.url);
    if (url.hostname !== 'fcm.googleapis.com') return inner(input, init);
    rung.push({ address: url.pathname.split('/').pop(), ttl: request.headers.get('ttl') });
    return new Response(null, { status: status() });
  });
  return rung;
}

const key = async () => (await callJSON('/v1/push')).body.key;
const post = (path, who, body) => callJSON(path, { method: 'POST', token: who.access_token, body });

describe('a closed TV', () => {
  it('opens for a phone of its account, and for nobody else', async () => {
    const rung = outside();
    const tv = await signedIn('discord', 'alice', { name: 'TV', is_tv: true });
    const phone = await signedIn('discord', 'alice');
    const stranger = await signedIn('discord', 'bob');
    expect((await post('/devices/ring', phone, { remote: 'tv-1' })).body.ring).toBe('none');
    expect((await post('/devices/door', tv, { address, key: await key(), remote: 'tv-1' })).status).toBe(200);
    expect((await post('/devices/ring', stranger, { remote: 'tv-1' })).body.ring).toBe('none');
    expect(rung).toEqual([]);
    expect((await post('/devices/ring', phone, { remote: 'tv-1' })).body.ring).toBe('rung');
    expect(rung).toEqual([{ address, ttl: '60' }]);
  });

  it('is forgotten when it says so, leaves the account, or Google lost it', async () => {
    let status = 201;
    outside(() => status);
    const tv = await signedIn('discord', 'alice', { name: 'TV', is_tv: true });
    const phone = await signedIn('discord', 'alice');
    const keep = async () => post('/devices/door', tv, { address, key: await key(), remote: 'tv-2' });
    const ring = async () => (await post('/devices/ring', phone, { remote: 'tv-2' })).body.ring;
    await keep();
    await post('/devices/door', tv, { off: true });
    expect(await ring()).toBe('none');
    await keep();
    status = 500;
    expect(await ring()).toBe('failed');
    status = 410;
    expect(await ring()).toBe('none');
    status = 201;
    expect(await ring()).toBe('none');
    await keep();
    expect((await callJSON(`/devices/${tv.device_id}`, { method: 'DELETE', token: phone.access_token })).status).toBe(200);
    expect(await ring()).toBe('none');
  });

  it('refuses addresses that are none, an old key and too many rings', async () => {
    outside();
    const tv = await signedIn('discord', 'alice', { name: 'TV', is_tv: true });
    expect((await post('/devices/door', tv, { address: '../x', key: await key(), remote: 'tv-3' })).status).toBe(400);
    expect((await post('/devices/door', tv, { address, key: await key(), remote: 'a b' })).status).toBe(400);
    expect((await post('/devices/door', tv, { address, key: 'old', remote: 'tv-3' })).status).toBe(409);
    const answers = [];
    for (let i = 0; i < 7; i++) answers.push((await post('/devices/ring', tv, { remote: 'tv-3' })).status);
    expect(answers).toEqual([200, 200, 200, 200, 200, 200, 429]);
  });
});
