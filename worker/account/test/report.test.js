import { env } from 'cloudflare:test';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { callJSON } from './helpers.js';
import { plain, scrub, split } from '../src/report.js';

afterEach(() => vi.restoreAllMocks());

/** Fakes GitHub's issues. fail(path, count) may answer a status instead. */
function fakeGitHub(fail = () => 0) {
  const calls = [];
  vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
    const request = new Request(input, init);
    const path = new URL(request.url).pathname;
    calls.push({ path, auth: request.headers.get('authorization'), body: await request.json() });
    const status = fail(path, calls.length);
    if (status) return new Response('no', { status });
    return Response.json({ number: 7 }, { status: 201 });
  });
  return calls;
}

let ids = 0;
const report = (extra = {}) => ({
  id: (++ids).toString(16).padStart(32, '0'),
  title: 'Episode 3 stops',
  text: 'It stops after a minute',
  details: 'Quality: 1080',
  log: 'line one\nline two',
  version: '26.7.0',
  os: 'android',
  tv: true,
  device: 'Sony BRAVIA, Android 9',
  ...extra,
});
const send = (body, ip = '203.0.113.5') => callJSON('/report', { method: 'POST', body, headers: { 'cf-connecting-ip': ip } });

describe('problem reports', () => {
  it('files an issue with the words, the facts and the log', async () => {
    const calls = fakeGitHub();
    const r = await send(report());
    expect(r).toEqual({ status: 200, body: { number: 7, log: true } });
    expect(calls.map((c) => c.path)).toEqual(['/repos/owner/private-repo/issues', '/repos/owner/private-repo/issues/7/comments']);
    expect(calls[0].auth).toBe('Bearer report-token');
    expect(calls[0].body.title).toBe('[Android TV] Episode 3 stops');
    expect(calls[0].body.labels).toEqual(['report']);
    expect(calls[0].body.body).toContain('It stops after a minute');
    expect(calls[0].body.body).toContain('Device: Sony BRAVIA, Android 9');
    expect(calls[1].body.body).toContain('line one\nline two');
  });

  it('keeps every part under the size GitHub takes', async () => {
    const calls = fakeGitHub();
    await send(report({ log: 'a line of the log that is long\n'.repeat(8000), crash: true }));
    expect(calls.length).toBe(6);
    for (const c of calls) expect(c.body.body.length).toBeLessThan(65536);
    expect(calls[0].body.labels).toEqual(['report', 'crash']);
  });

  it('files a report sent twice once', async () => {
    const calls = fakeGitHub();
    const body = report();
    await send(body);
    expect((await send(body)).body.number).toBe(7);
    expect(calls.filter((c) => c.path.endsWith('/issues'))).toHaveLength(1);
  });

  it('says so when GitHub refuses, and files the next try', async () => {
    let down = true;
    fakeGitHub(() => (down ? 500 : 0));
    const body = report();
    expect((await send(body)).status).toBe(502);
    down = false;
    expect((await send(body)).body.number).toBe(7);
  });

  it('tries a log part again and tells when it is missing', async () => {
    let refused = 0;
    fakeGitHub((path) => (path.endsWith('/comments') && refused++ === 0 ? 502 : 0));
    expect((await send(report())).body.log).toBe(true);
    vi.restoreAllMocks();
    fakeGitHub((path) => (path.endsWith('/comments') ? 502 : 0));
    expect((await send(report())).body).toEqual({ number: 7, log: false });
  });

  it('limits one sender, not the others, and keeps no address', async () => {
    fakeGitHub();
    for (let i = 0; i < 5; i++) expect((await send(report())).status).toBe(200);
    expect((await send(report())).status).toBe(429);
    expect((await send(report(), '203.0.113.9')).status).toBe(200);
    const rows = await env.DB.prepare('SELECT * FROM reports').all();
    expect(JSON.stringify(rows.results)).not.toContain('203.0.113');
    await env.DB.prepare('UPDATE reports SET created = 1').run();
    expect((await send(report())).status).toBe(200);
  });

  it('refuses reports without a title or id', async () => {
    const calls = fakeGitHub();
    expect((await send(report({ title: ' ' }))).status).toBe(400);
    expect((await send(report({ id: 'x' }))).status).toBe(400);
    expect(calls).toHaveLength(0);
  });
});

describe('report text', () => {
  it('takes out private data an app let through', () => {
    const out = scrub('token=abc123def Authorization: Bearer abcdef123456 a@b.co 192.168.1.20 127.0.0.1 /home/sam/x eyJhbGciOi.eyJzdWIi.sig "password": "hunter2"');
    for (const secret of ['abc123def', 'abcdef123456', 'a@b.co', '192.168', 'sam', 'eyJ', 'hunter2']) expect(out).not.toContain(secret);
    expect(out).toContain('127.0.0.1');
  });

  it('is quick on a full log', () => {
    const log = '2026-12-23 09:39:01.123 http: GET https://example.to/api/*/list?* answered 403 after 230 ms\n'.repeat(2700);
    const started = performance.now();
    scrub(log);
    expect(performance.now() - started).toBeLessThan(500);
  });

  it('shows words as typed, without mentions', () => {
    expect(plain('hi @someone <img src=x> ![a](b)')).toBe('hi @\u200bsomeone &lt;img src=x> \\!\\[a\\](b)');
  });

  it('cuts between lines', () => {
    expect(split('aaaa\nbbbb\ncccc', 10)).toEqual(['aaaa\nbbbb', 'cccc']);
    expect(split('', 10)).toEqual([]);
  });
});
