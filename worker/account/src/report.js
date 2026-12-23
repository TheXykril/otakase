// Report a problem in the app: files the member's words and the app log as
// an issue in the private repository REPORT_REPO, with REPORT_TOKEN, a
// token that may only write that repository's issues. No sign-in is needed,
// so the sender is limited by address and all senders together by day.

import { HttpError, json, readJSON, sha256, clientIP, now, clip } from './util.js';

const day = 24 * 60 * 60 * 1000;
const perSender = 5;
const perDay = 100;

const maxBody = 1024 * 1024;
const maxLog = 260 * 1024;
/** GitHub takes 65536 characters in one issue or comment. */
const commentSize = 60000;

/**
 * The app takes private data out before it sends a log. This catches what
 * an app with a bug there would let through.
 */
export function scrub(text) {
  return text
    .replace(/\beyJ[\w-]{6,}(?:\.[\w-]*){0,2}/g, '[token]')
    .replace(/\b(Bearer|Basic) +[\w.~+/=-]{6,}/gi, '$1 [removed]')
    .replace(/\b((?:access_|refresh_)?token|authorization|password|secret|api_?key|cookie)(["']?[:=] ?["']?)(?!\[removed\]|Bearer|Basic)[^\s"',;&}]+/gi, '$1$2[removed]')
    .replace(/[\w.+-]{1,64}@[\w-]{1,63}(?:\.[\w-]{1,63})+/g, '[email]')
    .replace(/(\/home\/|\/Users\/|\b[A-Za-z]:\\Users\\)[^/\\\s:"']+/g, '~')
    .replace(/(^|[^\w.-])(?!127\.|0\.0\.0\.0)\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}(?![\w-]|\.\d)/gm, '$1[ip]');
}

const text = (value, max) => (typeof value === 'string' ? value : '').replace(/[\u0000-\u0008\u000b-\u001f\u007f]/g, '').trim().slice(0, max);

/** Shows a member's words as they typed them: no mentions, HTML or images. */
export function plain(value) {
  return value.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/@/g, '@\u200b').replace(/([\\`*_[\]#|~!])/g, '\\$1').replace(/\n/g, '  \n');
}

const block = (value) => `~~~~text\n${value.replace(/~{4,}/g, '~~~')}\n~~~~`;

/** Cuts a log into parts of at most size, between lines where it can. */
export function split(log, size = commentSize) {
  const parts = [];
  let rest = log;
  while (rest.length > size) {
    const line = rest.lastIndexOf('\n', size);
    const at = line > size / 2 ? line : size;
    parts.push(rest.slice(0, at));
    rest = rest.slice(at).replace(/^\n/, '');
  }
  if (rest) parts.push(rest);
  return parts;
}

async function github(env, path, body) {
  let response;
  try {
    response = await fetch(`https://api.github.com/repos/${env.REPORT_REPO}${path}`, {
      method: 'POST',
      headers: {
        accept: 'application/vnd.github+json',
        authorization: `Bearer ${env.REPORT_TOKEN}`,
        'content-type': 'application/json',
        'user-agent': 'otakase-reports',
        'x-github-api-version': '2022-11-28',
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(15000),
    });
  } catch (e) {
    console.error('report: GitHub not reached', e && e.message);
    return null;
  }
  if (!response.ok) {
    console.error('report: GitHub answered', response.status);
    return null;
  }
  return response.json();
}

export async function takeReport(request, env) {
  if (!env.REPORT_TOKEN || !env.REPORT_REPO) throw new HttpError(503, 'Reports cannot be sent right now. Try again later.');
  const body = await readJSON(request, maxBody);
  const title = clip(body.title, 100);
  if (!title) throw new HttpError(400, 'Say in a few words what went wrong.');
  if (typeof body.id !== 'string' || !/^[0-9a-f]{32}$/.test(body.id)) throw new HttpError(400, 'bad request');

  const at = now();
  const sender = await sha256(`${env.JWT_SECRET}|report|${clientIP(request)}`);
  const [, known, mine, all] = await env.DB.batch([
    env.DB.prepare('DELETE FROM reports WHERE created < ?').bind(at - day),
    env.DB.prepare('SELECT number FROM reports WHERE id = ?').bind(body.id),
    env.DB.prepare('SELECT COUNT(*) AS n FROM reports WHERE sender = ?').bind(sender),
    env.DB.prepare('SELECT COUNT(*) AS n FROM reports'),
  ]);
  // Sent again because the answer got lost on the way.
  if (known.results[0]?.number) return json({ number: known.results[0].number });
  if (!known.results.length) {
    if (mine.results[0].n >= perSender) throw new HttpError(429, 'You sent 5 reports today. Try again tomorrow.');
    if (all.results[0].n >= perDay) throw new HttpError(429, 'Too many reports came in today. Try again tomorrow.');
    await env.DB.prepare('INSERT OR IGNORE INTO reports (id, sender, created) VALUES (?, ?, ?)').bind(body.id, sender, at).run();
  }

  const os = { android: 'Android', linux: 'Linux', macos: 'macOS', windows: 'Windows' }[body.os] || 'Other';
  const system = os === 'Android' && body.tv === true ? 'Android TV' : os;
  const words = text(body.text, 4000);
  const details = scrub(text(body.details, 8000));
  const log = split(scrub(text(body.log, maxLog)));
  const facts = [
    `App: ${clip(body.version, 40) || 'unknown'}`,
    `System: ${system}`,
    clip(body.device, 120) && `Device: ${clip(body.device, 120)}`,
    details,
  ].filter(Boolean).join('\n');
  const issue = await github(env, '/issues', {
    title: `[${system}] ${title.replace(/@/g, '@\u200b')}`,
    body: [
      '### What happened', words ? plain(words) : 'Nothing written.',
      '### App', block(facts),
      log.length ? 'The app log is in the comments below.' : 'No log was sent.',
    ].join('\n\n'),
    labels: ['report', ...(body.crash === true ? ['crash'] : [])],
  });
  if (!issue || !issue.number) throw new HttpError(502, 'The report was not sent. Try again later.');
  await env.DB.prepare('UPDATE reports SET number = ? WHERE id = ?').bind(issue.number, body.id).run();

  let whole = true;
  for (const [i, part] of log.entries()) {
    const comment = { body: `Log ${i + 1} of ${log.length}\n\n${block(part)}` };
    const path = `/issues/${issue.number}/comments`;
    if (!(await github(env, path, comment)) && !(await github(env, path, comment))) whole = false;
  }
  return json({ number: issue.number, log: whole });
}
