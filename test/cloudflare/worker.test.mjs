// The Worker for test.simongriffiths.io, run in Node with a stand-in for fetch, so nothing reaches ORDS. It shows
// what the Worker sends and returns, not what Cloudflare adds around it.
//   node --test test/cloudflare/worker.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const ORDS = 'https://ords.example.test'; // made up
const source = fs.readFileSync(new URL('../../cloudflare/test/worker.js', import.meta.url), 'utf8')
  .replace(/^const ORDS = "https:\/\/[a-z0-9.-]+";$/m, `const ORDS = "${ORDS}";`);
assert.ok(source.includes(ORDS), 'the ORDS address was replaced');
const worker = (await import(`data:text/javascript,${encodeURIComponent(source)}`)).default;
const ME = 'https://test.simongriffiths.io';
const APP = '/ords/hello_api/ui/hello_world/';
const API = '/ords/hello_api/api/v1/';
const AUTH = '/ords/hello_api/jwt-auth/';
const TOKENS = '/ords/hello_api/api-auth/tokens';

// Sends one request through the Worker. calls holds what it sent to ORDS.
async function through(path, init = {}, answer = () => new Response('ok'), base = ME) {
  const calls = [];
  const real = globalThis.fetch;
  globalThis.fetch = async (url, options) => { calls.push({ url: String(url), ...options }); return answer(); };
  try { return { res: await worker.fetch(new Request(base + path, init)), calls }; } finally { globalThis.fetch = real; }
}

test('the short addresses redirect to the app and its setup page', async () => {
  for (const [path, to] of [['/', APP], ['/index.html', APP], ['/?a=1', APP], ['/setup', `${APP}setup`], ['/setup?a=1', `${APP}setup`]]) {
    const { res, calls } = await through(path);
    assert.equal(res.status, 302);
    assert.equal(res.headers.get('location'), to); // no # part: with one, the browser would drop the link's value
    assert.equal(res.headers.get('cache-control'), 'no-store');
    assert.equal(calls.length, 0);
  }
});

test('the app, the API, the sign-in routes and the key exchange are passed on, with the query', async () => {
  for (const path of [APP, `${APP}assets/index-abc.js`, `${APP}setup/email`, `${API}todos/?limit=5&q=a%20b`, `${API}passkeys/1/`,
    `${AUTH}methods`, `${AUTH}login`, `${AUTH}setup/challenge`, `${AUTH}emails`, `${AUTH}.well-known/jwks.json`, TOKENS]) {
    const { res, calls } = await through(path);
    assert.equal(res.status, 200, path);
    assert.deepEqual(calls.map((c) => c.url), [ORDS + path]);
    assert.equal(res.headers.get('x-robots-tag'), 'noindex');
  }
});

test('everything else is 404 and never reaches ORDS', async () => {
  for (const path of ['/robots.txt', '/setup/', '/setup/x', '/toString', '/ords/', '/ords/hello_api/', '/ords/hello_api/deploy/upload', '/ords/road-docs-dev/api/v1/',
    '/ords/sql-developer', `/x${API}todos/`, '/ORDS/hello_api/api/v1/todos/', '/ords/hello_api/api/v1', '/ords/hello_api/api/v10/', '/ords/hello_api/jwt-auth',
    '/ords/hello_api/ui/other/', '/ords/hello_api/api-auth/', `${TOKENS}/`, `${TOKENS}/x`,
    `${API}../../deploy/`, `${AUTH}../deploy/`, `${API}%2e%2e/%2e%2e/deploy/`, `${API}..%2f..%2fdeploy/`, `${API}..%5c..%5cdeploy/`, `${API}..;/..;/deploy/`, `${API}%252e%252e/x`]) {
    const { res, calls } = await through(path);
    assert.equal(res.status, 404, path);
    assert.equal(calls.length, 0, path);
  }
});

test('methods, bodies and the headers the app needs are passed on, and others are not', async () => {
  const body = JSON.stringify({ text: 'Café – ☕' });
  const given = { accept: 'application/json', authorization: 'Bearer t', 'idempotency-key': 'i', 'accept-version': '0', 'content-type': 'application/json' };
  const dropped = { cookie: 'a=1', 'x-forwarded-for': '203.0.113.1', 'cf-connecting-ip': '203.0.113.1', 'x-real-ip': '203.0.113.1', 'x-upload-token': 'u' };
  for (const method of ['POST', 'PUT', 'PATCH', 'DELETE']) {
    const { calls } = await through(`${API}x/`, { method, body, headers: { ...given, ...dropped } });
    assert.equal(calls[0].method, method);
    assert.equal(new TextDecoder().decode(calls[0].body), body);
    assert.deepEqual(Object.fromEntries(calls[0].headers), given);
  }
  for (const method of ['GET', 'HEAD']) assert.equal((await through(`${API}x/`, { method })).calls[0].body, undefined);
});

test('the Origin of this address becomes the ORDS one, and no other Origin is changed', async () => {
  for (const [given, sent] of [[ME, ORDS], ['https://evil.example', 'https://evil.example'], ['http://test.simongriffiths.io', 'http://test.simongriffiths.io'],
    [`${ME}.evil.example`, `${ME}.evil.example`], ['null', 'null'], [null, null]]) {
    const { calls } = await through(`${AUTH}login`, { method: 'POST', body: '{}', headers: given === null ? {} : { origin: given } });
    assert.equal(calls[0].headers.get('origin'), sent);
  }
});

test('Cloudflare keeps nothing, and no redirect is followed', async () => {
  for (const path of [`${APP}assets/a-abc.js`, APP, `${API}todos/`, `${AUTH}methods`]) {
    const { calls } = await through(path);
    assert.equal(calls[0].cache, 'no-store');
    assert.equal(calls[0].redirect, 'manual');
    assert.equal(calls[0].cf, undefined);
  }
});

test('the browser keeps hashed files for a year, and asks again for everything else in the app', async () => {
  const YEAR = 'public, max-age=31536000, immutable';
  for (const [path, status, type, sent] of [
    [`${APP}assets/index-abc.js`, 200, 'text/javascript', YEAR],
    [`${APP}assets/index-abc.css`, 200, 'text/css', YEAR],
    [`${APP}assets/gone-abc.js`, 200, 'Text/HTML;charset=utf-8', 'no-cache'], // ORDS answered with the app's page
    [`${APP}assets/odd-abc.js`, 200, null, 'no-cache'],
    [`${APP}assets/gone-abc.js`, 404, 'application/json', 'no-cache'],
    [APP, 200, 'text/html', 'no-cache'],
    [`${APP}setup`, 200, 'text/html', 'no-cache'],
  ]) {
    for (const given of [null, 'max-age=14400']) {
      const { res } = await through(path, {}, () => {
        const answer = new Response(new Uint8Array([120]), { status });
        if (type) answer.headers.set('content-type', type);
        if (given) answer.headers.set('cache-control', given);
        return answer;
      });
      assert.equal(res.headers.get('cache-control'), sent, `${status} ${type} ${path}`);
    }
  }
});

test('an API or sign-in answer keeps its status, body and cache rule, or gets no-store', async () => {
  for (const path of [`${API}session/me/`, `${AUTH}login`, TOKENS]) {
    for (const [given, sent] of [[null, 'no-store'], ['no-store', 'no-store'], ['private, max-age=5', 'private, max-age=5']]) {
      const { res } = await through(path, {}, () => new Response('{"error":"x"}', { status: 401, headers: given ? { 'cache-control': given } : {} }));
      assert.equal(res.status, 401);
      assert.equal(await res.text(), '{"error":"x"}');
      assert.equal(res.headers.get('cache-control'), sent);
    }
  }
});

test('a Location naming the ORDS address is rewritten, and others are not', async () => {
  for (const [given, sent] of [
    [`${ORDS}${APP}?a=1#b`, `${APP}?a=1#b`],
    [`${ORDS.toUpperCase().replace('HTTPS', 'https')}:443${APP}`, APP],
    [APP, APP],
    ['https://other.example/x', 'https://other.example/x'],
  ]) {
    const { res } = await through(APP, {}, () => new Response(null, { status: 302, headers: { location: given } }));
    assert.equal(res.status, 302);
    assert.equal(res.headers.get('location'), sent);
  }
});

test('http goes to https before anything is passed on, and a failure to reach ORDS is a plain 502', async () => {
  const plain = await through('/setup', {}, undefined, 'http://test.simongriffiths.io');
  assert.equal(plain.res.status, 301);
  assert.equal(plain.res.headers.get('location'), `${ME}/setup`);
  assert.equal(plain.calls.length, 0);
  const down = await through(`${API}x/`, {}, () => { throw new Error('secret detail'); });
  assert.equal(down.res.status, 502);
  assert.doesNotMatch(await down.res.text(), /secret|example|oracle/);
});
