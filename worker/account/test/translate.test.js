import { runInDurableObject } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { callJSON, fakeOutside, signedIn } from './helpers.js';
import { maxTexts } from '../src/translate.js';

const users = {
  boss: { id: '111111111111111111', username: 'boss' },
  alice: { id: '222222222222222222', username: 'alice' },
};
let boss;
let run;
const translate = (body, token = boss.access_token) => callJSON('/owner/world/translate', { method: 'POST', body, token });
const answers = (...said) => said.forEach((content) => run.mockResolvedValueOnce({ choices: [{ message: { content } }] }));

beforeEach(async () => {
  fakeOutside({ users });
  boss = await signedIn('discord', 'boss');
  run = vi.spyOn(env.TRANSLATOR, 'run').mockRejectedValue(new Error('not asked for'));
});
afterEach(async () => {
  await runInDurableObject(env.WORLD.get(env.WORLD.idFromName('world')), (_, state) => state.storage.deleteAll());
  vi.restoreAllMocks();
});

describe('the words of the owner in every language', () => {
  it('come back with what was written', async () => {
    answers('```json\n["Labas", "Sveiki, {name}"]\n```');
    const { status, body } = await translate({ texts: ['Hello', 'Welcome, {name}'] });
    expect(status).toBe(200);
    expect(body.said).toEqual([{ en: 'Hello', lt: 'Labas' }, { en: 'Welcome, {name}', lt: 'Sveiki, {name}' }]);
    expect(JSON.parse(run.mock.calls[0][1].messages[1].content)).toEqual(['Hello', 'Welcome, {name}']);
  });

  it('go the other way too', async () => {
    answers('["Hello"]');
    expect((await translate({ texts: ['Labas'], from: 'lt' })).body.said).toEqual([{ lt: 'Labas', en: 'Hello' }]);
  });

  it('are asked for once more when a slot is lost, and then given up', async () => {
    answers('["Sveiki"]', '["Sveiki, {name}"]');
    expect((await translate({ texts: ['Welcome, {name}'] })).body.said[0].lt).toBe('Sveiki, {name}');
    answers('["a", "b"]', 'Sorry');
    expect((await translate({ texts: ['Hello'] })).status).toBe(503);
    expect((await translate({ texts: ['Hello'] })).body.error).toBe('Could not translate now.');
  });

  it('are for the owner only, and not without end', async () => {
    const alice = await signedIn('discord', 'alice');
    expect((await translate({ texts: ['Hello'] }, alice.access_token)).status).toBe(403);
    expect((await translate({ texts: [] })).status).toBe(400);
    expect((await translate({ texts: ['a', ' '] })).status).toBe(400);
    expect((await translate({ texts: Array(maxTexts + 1).fill('a') })).status).toBe(400);
    expect((await translate({ texts: ['a'], from: 'toString' })).status).toBe(400);
    expect(run).not.toHaveBeenCalled();
  });

  it('go to every app beside the plain text', async () => {
    const said = { en: 'Hello', lt: 'Labas', xx: 'no', de: 4 };
    const { body } = await callJSON('/owner/world', { method: 'POST', token: boss.access_token, body: { text: 'Hello', said } });
    expect(body.message).toMatchObject({ text: 'Hello', said: { en: 'Hello', lt: 'Labas' } });
    const asked = await callJSON('/owner/world/question', {
      method: 'POST',
      token: boss.access_token,
      body: { text: 'Next?', said: { lt: 'Kas toliau?' }, answers: [{ kanji: '漫', name: 'Manga', said: { lt: 'Manga (lt)' } }, { kanji: '他', name: 'Other', said: 'x' }] },
    });
    expect(asked.body.question.said).toEqual({ lt: 'Kas toliau?' });
    expect(asked.body.question.answers).toEqual([{ kanji: '漫', name: 'Manga', said: { lt: 'Manga (lt)' } }, { kanji: '他', name: 'Other' }]);
    const opened = await callJSON('/owner/world/question/open', { method: 'POST', token: boss.access_token, body: { answer: 0 } });
    expect(opened.body.gates[0].said).toEqual({ lt: 'Manga (lt)' });
  });
});
