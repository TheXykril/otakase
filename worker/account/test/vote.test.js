import { runDurableObjectAlarm, runInDurableObject } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { call, callJSON, fakeOutside, signedIn } from './helpers.js';
import { maxAnswer, maxAnswers, maxAsked, maxWish } from '../src/vote.js';
import { openedDays, readyDays } from '../src/world.js';

const users = {
  boss: { id: '111111111111111111', username: 'boss' },
  alice: { id: '222222222222222222', username: 'alice' },
};
const answers = [
  { kanji: '漫', name: 'Manga' },
  { kanji: '速', name: 'Faster downloads' },
  { kanji: '他', name: 'Something else', own: true },
];
const day = 24 * 60 * 60 * 1000;
const stub = () => env.WORLD.get(env.WORLD.idFromName('world'));

let boss;
const owner = (path, method, body, token = boss.access_token) => callJSON(`/owner/world${path}`, { method, body, token });
const ask = async (more = {}) => (await owner('/question', 'POST', { text: 'What next?', answers, hours: 48, ...more })).body.question;
const voter = (n) => `phone-${n}`.padEnd(22, '0');
const vote = (question, n, answer, more = {}) => callJSON('/world/vote', { method: 'POST', body: { question: question.id, voter: voter(n), answer, ...more } });

/** What an app that opens now hears first. */
async function frame() {
  const { webSocket } = await call('/world', { headers: { upgrade: 'websocket' } });
  const text = new Promise((resolve) => webSocket.addEventListener('message', (e) => resolve(e.data), { once: true }));
  webSocket.accept();
  const heard = JSON.parse(await text);
  webSocket.close();
  return heard;
}

beforeEach(async () => {
  fakeOutside({ users });
  boss = await signedIn('discord', 'boss');
});
afterEach(async () => {
  await runInDurableObject(stub(), (_, state) => {
    for (const ws of state.getWebSockets()) ws.close();
    return state.storage.deleteAll();
  });
  vi.restoreAllMocks();
});

describe('the question', () => {
  it('reaches every app, and one vote each is counted', async () => {
    const question = await ask();
    expect(question).toMatchObject({ text: 'What next?', answers, votes: [0, 0, 0] });
    expect(question.until - question.at).toBe(2 * day);
    expect((await frame()).question).toEqual(question);

    expect((await vote(question, 1, 0)).body.question.votes).toEqual([1, 0, 0]);
    await vote(question, 2, 0);
    expect((await vote(question, 3, 1)).body.question.votes).toEqual([2, 1, 0]);
    expect((await vote(question, 2, 1)).body.question.votes).toEqual([1, 2, 0]);
    expect((await vote(question, 2, 1)).body.question.votes).toEqual([1, 2, 0]);
    expect((await owner('', 'GET')).body.question.votes).toEqual([1, 2, 0]);
  });

  it('tells the new count to open apps once, not for every vote', async () => {
    const question = await ask();
    const { webSocket } = await call('/world', { headers: { upgrade: 'websocket' } });
    const heard = [];
    webSocket.addEventListener('message', (e) => {
      const said = JSON.parse(e.data);
      if (said.t === 'world') heard.push(said.question.votes);
    });
    webSocket.accept();
    for (let i = 0; i < 5; i++) await vote(question, i, i % 2);
    expect(await runDurableObjectAlarm(stub())).toBe(true);
    expect(await runDurableObjectAlarm(stub())).toBe(false);
    await vi.waitFor(() => expect(heard).toEqual([[0, 0, 0], [3, 2, 0]]));
  });

  it('shows the owner what people wrote, and nobody whose it is', async () => {
    const question = await ask();
    await vote(question, 1, 2, { wish: ' Bigger letters on TV ' });
    await vote(question, 2, 2, { wish: 'A sleep timer' });
    await vote(question, 3, 0, { wish: 'not asked for' });
    const { body } = await owner('/wishes', 'GET');
    expect([...body.wishes].sort()).toEqual(['A sleep timer', 'Bigger letters on TV']);
    expect(JSON.stringify([body, (await owner('', 'GET')).body, await frame()])).not.toContain('phone-');

    await vote(question, 1, 0);
    expect((await owner('/wishes', 'GET')).body.wishes).toEqual(['A sleep timer']);
    await ask({ text: 'And now?' });
    expect((await owner('/wishes', 'GET')).body.wishes).toEqual([]);
  });

  it('ends with its time, with an opened gate and when it is taken back', async () => {
    const first = await ask({ hours: 1 });
    vi.spyOn(Date, 'now').mockReturnValue(first.until + 1);
    expect((await vote(first, 1, 0)).status).toBe(409);
    expect((await frame()).question.id, 'the owner still has to open a gate').toBe(first.id);
    vi.restoreAllMocks();
    fakeOutside({ users });

    const second = await ask();
    expect((await vote(first, 1, 0)).status).toBe(409);
    expect((await vote(second, 1, 3)).status).toBe(409);
    await owner('/question/open', 'POST', { answer: 0 });
    expect((await vote(second, 1, 0)).status).toBe(409);

    const third = await ask();
    expect((await owner('/question', 'DELETE')).body.question).toBeNull();
    expect((await vote(third, 1, 0)).status).toBe(409);
    expect((await owner('/wishes', 'GET')).body.wishes).toEqual([]);
  });

  it('opens a gate for everybody, and later says that it is ready', async () => {
    const question = await ask();
    expect((await owner('/question/open', 'POST', { answer: 7 })).status).toBe(409);
    const { body } = await owner('/question/open', 'POST', { answer: 1 });
    expect(body.question.opened).toBe(1);
    const [gate] = body.gates;
    expect(gate).toMatchObject({ id: question.id, answer: 1, kanji: '速', name: 'Faster downloads', ready: false });
    expect(gate.until - gate.at).toBe(openedDays * day);
    expect((await frame()).gates).toEqual([gate]);
    expect((await owner('/question/open', 'POST', { answer: 0 })).status).toBe(409);

    await ask({ text: 'And now?' });
    const ready = (await owner(`/gates/${gate.id}`, 'POST')).body.gates;
    expect(ready).toEqual([{ ...gate, ready: true, until: expect.any(Number) }]);
    expect(ready[0].until).toBeGreaterThan(Date.now() + (readyDays - 1) * day);
    expect((await owner(`/gates/${gate.id}`, 'DELETE')).body.gates).toEqual([]);
    expect((await owner(`/gates/${gate.id}`, 'POST')).status).toBe(404);
  });

  it('listens to the owner only', async () => {
    const alice = await signedIn('discord', 'alice');
    for (const [path, method] of [['/question', 'POST'], ['/question', 'DELETE'], ['/question/open', 'POST'], ['/gates/x', 'POST'], ['/gates/x', 'DELETE'], ['/wishes', 'GET']]) {
      const body = method === 'POST' ? { text: 'Hi', answers, answer: 0 } : undefined;
      expect((await owner(path, method, body, alice.access_token)).status, path).toBe(403);
      expect((await callJSON(`/owner/world${path}`, { method, body })).status, path).toBe(401);
    }
    expect((await frame()).question).toBeNull();
  });

  it('refuses what no app could ask or answer', async () => {
    const bad = [
      {}, { text: ' ' }, { text: 'x'.repeat(maxAsked + 1) }, { answers: 'x' }, { answers: answers.slice(1, 2) },
      { answers: Array(maxAnswers + 1).fill(answers[0]) }, { answers: [answers[0], null] }, { answers: [answers[0], { kanji: '速', name: '' }] },
      { answers: [answers[0], { kanji: '速', name: 'x'.repeat(maxAnswer + 1) }] },
      ...['', 'A', '漫漫', undefined, ['漫']].map((kanji) => ({ answers: [answers[0], { kanji, name: 'B' }] })),
    ];
    for (const more of bad.slice(1)) expect((await owner('/question', 'POST', { text: 'Q?', answers, ...more })).status, JSON.stringify(more).slice(0, 80)).toBe(400);
    expect((await owner('/question', 'POST', bad[0])).status).toBe(400);

    const question = await ask();
    for (const more of [{ voter: 'me' }, { voter: undefined }, { voter: ['x'.repeat(22)] }, { answer: '0' }, { answer: -1 }, { question: 7 }, { wish: 'x'.repeat(maxWish + 1), answer: 2 }]) {
      expect((await vote(question, 1, 0, more)).status, JSON.stringify(more).slice(0, 80)).toBe(400);
    }
    expect((await owner('', 'GET')).body.question.votes).toEqual([0, 0, 0]);
  });

  it('stops one address that votes without end', async () => {
    const question = await ask();
    let last;
    for (let i = 0; i < 61; i++) {
      last = await callJSON('/world/vote', { method: 'POST', headers: { 'cf-connecting-ip': '10.8.8.8' }, body: { question: question.id, voter: voter(i), answer: 0 } });
    }
    expect(last.status).toBe(429);
  });
});
