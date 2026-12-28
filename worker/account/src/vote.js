// The owner's question to everybody. An app votes without a sign-in, under a
// code in place of a name; the owner sees counts and wishes, never the codes.

import { HttpError, RateLimit, clientIP, clip, json, readJSON } from './util.js';
import { readSaid } from './translate.js';
import { maxBody, readFinish, requireOwner, standsFor, world } from './world.js';

export const maxAsked = 80;
export const maxAnswer = 24;
export const maxAnswers = 6;
export const maxWish = 140;

// A family or a school behind one address votes from it too.
const voteLimit = new RateLimit(60, 10 * 60 * 1000);

const letters = (value) => [...value].length;
const matches = (value, form) => typeof value === 'string' && form.test(value);

/** What the owner asks, with two to six answers, each on its own gate. */
function readQuestion(body) {
  const text = clip(body.text, 400);
  if (!text) throw new HttpError(400, 'Write a question first.');
  if (letters(text) > maxAsked) throw new HttpError(400, `A question has at most ${maxAsked} letters.`);
  if (!Array.isArray(body.answers) || body.answers.length < 2 || body.answers.length > maxAnswers) {
    throw new HttpError(400, `A question has 2 to ${maxAnswers} answers.`);
  }
  const answers = body.answers.map((answer) => {
    const name = clip(answer?.name, 200);
    if (!name) throw new HttpError(400, 'An answer has no name.');
    if (letters(name) > maxAnswer) throw new HttpError(400, `An answer has at most ${maxAnswer} letters.`);
    if (!matches(answer.kanji, /^\p{Script=Han}$/u)) throw new HttpError(400, 'An answer has no kanji.');
    return { kanji: answer.kanji, name, ...readSaid(answer.said, 2 * maxAnswer), ...(answer.own === true ? { own: true } : {}) };
  });
  return { text, ...readSaid(body.said, 2 * maxAsked), answers, ...readFinish(body.finish) };
}

/** POST /world/vote: an app's vote, or its change of mind. */
export async function castVote(request, env) {
  if (!voteLimit.allow(clientIP(request))) throw new HttpError(429, 'Too many votes from here. Wait a few minutes.');
  const { question, voter, answer, wish } = await readJSON(request, 4 * 1024);
  if (typeof question !== 'string' || !matches(voter, /^[\w-]{20,64}$/) || !Number.isInteger(answer) || answer < 0) {
    throw new HttpError(400, 'bad vote');
  }
  const words = clip(wish, 1000);
  if (letters(words) > maxWish) throw new HttpError(400, `A wish has at most ${maxWish} letters.`);
  const counted = await world(env).vote({ question, voter, answer, wish: words });
  if (!counted) throw new HttpError(409, 'This vote is over.');
  return json({ question: counted });
}

/**
 * /owner/world/question: POST asks everybody, DELETE takes it back with all
 * votes. POST to /owner/world/question/open opens the gate of an answer.
 */
export async function ownerQuestion(request, env, open = false) {
  await requireOwner(request, env);
  if (request.method === 'DELETE' && !open) return json(await world(env).ask(null));
  if (request.method !== 'POST') throw new HttpError(404, 'not found');
  const body = await readJSON(request, maxBody);
  if (!open) return json(await world(env).ask(standsFor(body.hours, readQuestion(body))));
  const state = Number.isInteger(body.answer) ? await world(env).open(body.answer) : null;
  if (!state) throw new HttpError(409, 'That gate is not there any more.');
  return json(state);
}

/**
 * /owner/world/gates/<id>: POST tells those who voted for it that it is
 * ready, DELETE forgets it.
 */
export async function ownerGate(request, env, id) {
  await requireOwner(request, env);
  if (!['POST', 'DELETE'].includes(request.method)) throw new HttpError(404, 'not found');
  const state = await world(env).finish(id, request.method === 'POST');
  if (!state) throw new HttpError(404, 'That gate is not there any more.');
  return json(state);
}

/** GET /owner/world/wishes: what people wrote, without names. */
export async function ownerWishes(request, env) {
  await requireOwner(request, env);
  return json({ wishes: await world(env).wishes() });
}
