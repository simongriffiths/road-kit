#!/usr/bin/env node
// Passkeys over HTTP (spec-patch-20). Run by test/endpoint/passkeys.endpoint.sh, which makes the test
// people TEST_PASSKEY_ONE and TEST_PASSKEY_TWO and removes them. Each key pair is made here, for one
// run, and signs what a browser and a device would sign. Links, tokens and keys are never printed.
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync, spawn } from 'node:child_process';

const { AUTH_BASE_URL, ORDS_BASE_URL, PROJECT_ROOT, ROAD_ENV_NAME, PASSKEY_ORIGIN, PASSKEY_DOMAIN, PASSKEY_FIRST_DECISION, PASSKEY_REFUSALS_ROOM, PASSKEY_TEST_PASSWORD } = process.env;
const b64 = (bytes) => Buffer.from(bytes).toString('base64url');
const sha256 = (data) => crypto.createHash('sha256').update(data).digest();

// ---- the database, through run-sql.sh's query mode, which keeps no log
function sql(text) {
  const file = path.join(PROJECT_ROOT, 'tmp', `passkeys_test_${process.pid}.sql`);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, `whenever sqlerror exit failure rollback\nset heading off feedback off pagesize 0 serveroutput on\n${text}\n`, { mode: 0o600 });
  try {
    return execFileSync(path.join(PROJECT_ROOT, 'bin/run-sql.sh'), ['--query', '--env', ROAD_ENV_NAME, '--script', file],
      { cwd: PROJECT_ROOT, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  } finally {
    fs.rmSync(file, { force: true });
  }
}
const newLink = () => b64(crypto.randomBytes(32));
const insertLink = (link, subject, minutes) => `insert into signin_links (link_hash, principal_id, expires_at)
select hextoraw('${sha256(link).toString('hex')}'), principal_id, systimestamp + numtodsinterval(${minutes}, 'MINUTE')
  from road_principals where subject = '${subject}';`;

// ---- HTTP
async function call(method, url, body, headers = {}) {
  const res = await fetch(url, {
    method,
    headers: { ...(body === undefined ? {} : { 'Content-Type': 'application/json' }), ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let json;
  try { json = JSON.parse(text); } catch { json = null; }
  return { status: res.status, json, text };
}
const pub = (route, body) => call('POST', `${AUTH_BASE_URL}/jwt-auth/${route}`, body);
const as = (token) => (method, route, body) => call(method, `${ORDS_BASE_URL}/passkeys/${route}`, body,
  { Authorization: `Bearer ${token}`, ...(method === 'GET' ? {} : { 'Idempotency-Key': crypto.randomUUID() }) });
// Why the latest confirmation of a person was refused, which only the database knows.
const lastReason = (subject) => /^REASON=(\w*)/m.exec(sql(`select 'REASON=' || max(json_value(d.rejections, '$[0].rule_id'))
  keep (dense_rank last order by d.decision_id) from road_decisions d join road_principals p on p.principal_id = d.principal_id
 where d.action_id = 'passkeys.confirm' and p.subject = '${subject}';`))[1];
function notConfirmed(res) {
  assert.equal(res.status, 200, res.text);
  assert.equal(res.json.decision, 'rejected', res.text);
  assert.deepEqual(res.json.rejections, [{ rule_id: 'CONFIRMATION_REFUSED', message: 'We could not confirm that it is you. Try again.', retryable: true }]);
}
function accepted(res) {
  assert.equal(res.json?.decision, 'accepted', res.text);
  return res.json.result;
}

// ---- a device
function clientData(type, challenge, origin = PASSKEY_ORIGIN) {
  return Buffer.from(JSON.stringify({ type, challenge, origin, crossOrigin: false }));
}
const authData = (domain) => Buffer.concat([sha256(domain), Buffer.from([0x05]), Buffer.alloc(4)]);
function newPasskey(options, extra = {}) {
  const { publicKey, privateKey } = crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' });
  const id = b64(crypto.randomBytes(20));
  return {
    id, privateKey,
    body: {
      credential_id: id,
      client_data_json: b64(clientData('webauthn.create', options.challenge)),
      authenticator_data: b64(authData(options.domain)),
      public_key: b64(publicKey.export({ type: 'spki', format: 'der' })),
      public_key_algorithm: -7,
      ...extra,
    },
  };
}
function signIn(passkey, options, { origin, tamper } = {}) {
  const client = clientData('webauthn.get', options.challenge, origin);
  const auth = authData(options.domain);
  const signature = crypto.sign('sha256', Buffer.concat([auth, sha256(client)]), passkey.privateKey);
  if (tamper) signature[signature.length - 1] ^= 1;
  return { credential_id: passkey.id, client_data_json: b64(client), authenticator_data: b64(auth), signature: b64(signature) };
}
// The answer of one of the caller's passkeys to a new challenge, as the confirmation of a change.
async function confirmWith(api, passkey, extra) {
  const res = await api('GET', 'confirm/');
  assert.equal(res.status, 200, res.text);
  return signIn(passkey, res.json.passkey, extra);
}
async function signinOptions() {
  const res = await pub('passkey/challenge', {});
  assert.equal(res.status, 200, res.text);
  return res.json;
}

let passed = 0;
async function test(name, fn) {
  console.log(`[TEST] passkeys: ${name}`);
  await fn();
  console.log('[PASS] as expected');
  passed += 1;
}
const refusals = [];
// Every refusal looks the same from outside. The reasons are checked against the database at the end.
function refused(res, reason) {
  assert.equal(res.status, 401, res.text);
  assert.deepEqual(res.json, { error: 'invalid_passkey', error_description: 'The passkey was not accepted' });
  refusals.push(reason);
}
function isToken(res) {
  assert.equal(res.status, 200, `HTTP ${res.status} ${res.json?.error ?? ''}`);
  assert.deepEqual(Object.keys(res.json).sort(), ['access_token', 'expires_in', 'kid', 'token_type']);
  assert.equal(res.json.token_type, 'Bearer');
  return res.json.access_token;
}

const linkOne = newLink();
const linkTwo = newLink();
const linkOld = newLink();
const linkSpare = newLink();
sql(`${insertLink(linkOne, 'TEST_PASSKEY_ONE', 60)}
${insertLink(linkTwo, 'TEST_PASSKEY_TWO', 60)}
${insertLink(linkOld, 'TEST_PASSKEY_TWO', -1)}
${insertLink(linkSpare, 'TEST_PASSKEY_ONE', 60)}
commit;`);

const EMAIL_ON = (await call('GET', `${AUTH_BASE_URL}/jwt-auth/methods`)).json.email;
assert.equal(typeof EMAIL_ON, 'boolean');
// How many emails of a kind the database holds for a person, in any state.
const queued = (kind, subject) => Number(/^COUNT=(\d+)/m.exec(sql(`select 'COUNT=' || count(*) from email_queue q
  join road_principals p on p.principal_id = q.principal_id where q.kind = '${kind}' and p.subject = '${subject}';`))[1]);

let one; let two; let tokenOne; let tokenTwo; let extraId;

await test('a setup link adds a passkey and signs the person in', async () => {
  const options = await pub('setup/challenge', { link: linkOne });
  assert.equal(options.status, 200, options.text);
  assert.equal(options.json.user.name, 'test_passkey_one@road-kit.test');
  one = newPasskey(options.json, { link: linkOne, name: 'First' });
  tokenOne = isToken(await pub('setup/passkey', one.body));
  const mine = await as(tokenOne)('GET', '');
  assert.equal(mine.status, 200, mine.text);
  assert.deepEqual(mine.json.passkeys.map((p) => [p.name, p.last_used_at]), [['First', null]]);
});

await test('a used link and an expired link are refused', async () => {
  refused(await pub('setup/passkey', one.body), 'LINK_USED');
  assert.equal((await pub('setup/challenge', { link: linkOne })).status, 401);
  refusals.push('LINK_USED');
  const expired = await pub('setup/challenge', { link: linkOld });
  assert.equal(expired.status, 401);
  assert.equal(expired.json.error, 'invalid_link');
  refusals.push('LINK_EXPIRED');
});

await test('using a link stops the person\'s other links', async () => {
  assert.equal((await pub('setup/challenge', { link: linkSpare })).json.error, 'invalid_link');
  refusals.push('LINK');
});

await test('a passkey signs in, with the token a password gives', async () => {
  const options = await signinOptions();
  const body = signIn(one, options);
  const scope = (t) => JSON.parse(Buffer.from(t.split('.')[1], 'base64url')).scope.split(' ').sort();
  const token = isToken(await pub('passkey/login', body));
  const password = await pub('login', { username: 'TEST_PASSKEY_ONE', password: PASSKEY_TEST_PASSWORD });
  assert.equal(password.status, 200, 'password sign-in');
  assert.deepEqual(scope(token), scope(password.json.access_token));
  assert.equal((await as(token)('GET', '')).json.passkeys[0].last_used_at !== null, true);
  refused(await pub('passkey/login', body), 'CHALLENGE'); // used
});

await test('an altered signature, a wrong challenge and another web address are refused', async () => {
  const options = await signinOptions();
  refused(await pub('passkey/login', signIn(one, options, { tamper: true })), 'SIGNATURE');
  refused(await pub('passkey/login', signIn(one, { ...options, challenge: b64(crypto.randomBytes(32)) })), 'CHALLENGE');
  refused(await pub('passkey/login', signIn(one, options, { origin: 'https://evil.example' })), 'ORIGIN');
  isToken(await pub('passkey/login', signIn(one, options))); // the refusals did not use the challenge
});

await test('a signed-in person adds and removes a passkey', async () => {
  const api = as(tokenOne);
  const options = await api('GET', 'challenge/');
  assert.equal(options.status, 200, options.text);
  assert.deepEqual(options.json.exclude, [one.id]);
  const extra = newPasskey(options.json);
  const ways = await api('GET', 'confirm/');
  assert.deepEqual([ways.json.passkey.credential_ids, ways.json.passkey.domain, ways.json.password, ways.json.expires_in],
    [[one.id], PASSKEY_DOMAIN, true, 300]);

  notConfirmed(await api('POST', '', extra.body)); // a token alone
  assert.equal(lastReason('TEST_PASSKEY_ONE'), 'NO_CONFIRMATION');
  const confirmation = await confirmWith(api, one);
  extraId = accepted(await api('POST', '', { ...extra.body, confirmation })).passkey_id;
  isToken(await pub('passkey/login', signIn(extra, await signinOptions())));

  const setup = await pub('setup/challenge', { link: linkTwo });
  two = newPasskey(setup.json, { link: linkTwo });
  tokenTwo = isToken(await pub('setup/passkey', two.body));
  const other = as(tokenTwo);
  const notTheirs = await other('POST', `${extraId}/remove/`, { confirmation: await confirmWith(other, two) });
  assert.equal(notTheirs.json?.rejections?.[0].rule_id, 'PASSKEY_NOT_FOUND', notTheirs.text);
  assert.equal((await other('GET', 'confirm/')).json.password, false); // they have none

  notConfirmed(await api('POST', `${extraId}/remove/`, {}));
  notConfirmed(await api('POST', `${extraId}/remove/`, { confirmation })); // used
  assert.equal(lastReason('TEST_PASSKEY_ONE'), 'CHALLENGE');
  accepted(await api('POST', `${extraId}/remove/`, { confirmation: await confirmWith(api, one) }));
  refused(await pub('passkey/login', signIn(extra, await signinOptions())), 'UNKNOWN_PASSKEY');
  assert.ok([404, 405].includes((await api('DELETE', `${extraId}/`)).status), 'the old route is gone');
});

await test('only the person\'s own passkey and a challenge made to confirm are accepted', async () => {
  const api = as(tokenOne);
  const removeOne = async (confirmation, reason) => {
    const id = (await api('GET', '')).json.passkeys[0].passkey_id;
    notConfirmed(await api('POST', `${id}/remove/`, { confirmation }));
    assert.equal(lastReason('TEST_PASSKEY_ONE'), reason);
  };
  await removeOne(await confirmWith(api, two), 'UNKNOWN_PASSKEY');
  await removeOne(await confirmWith(as(tokenTwo), two), 'CHALLENGE_OWNER');
  await removeOne(await confirmWith(api, one, { tamper: true }), 'SIGNATURE');
  await removeOne(await confirmWith(api, one, { origin: 'https://evil.example' }), 'ORIGIN');
  await removeOne(signIn(one, await signinOptions()), 'PURPOSE');
  refused(await pub('passkey/login', await confirmWith(api, one)), 'PURPOSE'); // nor does one to confirm sign in
  assert.equal((await api('GET', '')).json.passkeys.length, 1);
});

await test('one confirmation sent twice at once makes one change', async () => {
  const api = as(tokenOne);
  const challenge = async () => (await api('GET', 'challenge/')).json;
  const passkeys = [newPasskey(await challenge()), newPasskey(await challenge())];
  const confirmation = await confirmWith(api, one);
  const results = await Promise.all(passkeys.map((p) => api('POST', '', { ...p.body, confirmation })));
  const [made] = results.filter((r) => r.json?.decision === 'accepted');
  assert.equal(results.filter((r) => r.json?.decision === 'accepted').length, 1);
  notConfirmed(results.find((r) => r !== made));
  accepted(await api('POST', `${made.json.result.passkey_id}/remove/`, { confirmation: await confirmWith(api, one) }));
});

await test('two passkeys added at once cannot pass the limit of 10', async () => {
  const api = as(tokenOne);
  sql(`insert into passkey_credentials (principal_id, credential_id, public_key, name)
select p.principal_id, 'limit' || n.column_value, c.public_key, 'Limit'
  from road_principals p join passkey_credentials c on c.principal_id = p.principal_id
 cross join table(sys.odcinumberlist(1, 2, 3, 4, 5, 6, 7, 8)) n where p.subject = 'TEST_PASSKEY_ONE';
commit;`);
  assert.equal((await api('GET', '')).json.passkeys.length, 9);
  const bodies = [];
  for (let i = 0; i < 2; i += 1) {
    bodies.push({ ...newPasskey((await api('GET', 'challenge/')).json).body, confirmation: await confirmWith(api, one) });
  }
  const results = await Promise.all(bodies.map((body) => api('POST', '', body)));
  assert.deepEqual(results.map((r) => r.json?.rejections?.[0].rule_id ?? r.json?.decision).sort(), ['PASSKEY_LIMIT', 'accepted'], results.map((r) => r.text).join());
  assert.equal((await api('GET', '')).json.passkeys.length, 10);
  sql(`delete from passkey_credentials where name = 'Limit' and principal_id =
  (select principal_id from road_principals where subject = 'TEST_PASSKEY_ONE');
commit;`);
  accepted(await api('POST', `${results.find((r) => r.json.decision === 'accepted').json.result.passkey_id}/remove/`,
    { confirmation: await confirmWith(api, one) }));
});

await test('of two links used at once, one works', async () => {
  const links = [newLink(), newLink()];
  sql(`${links.map((link) => insertLink(link, 'TEST_PASSKEY_ONE', 60)).join('\n')}\ncommit;`);
  const bodies = [];
  for (const link of links) bodies.push(newPasskey((await pub('setup/challenge', { link })).json, { link }).body);
  const results = await Promise.all(bodies.map((body) => pub('setup/passkey', body)));
  assert.deepEqual(results.map((r) => r.status).sort(), [200, 401], results.map((r) => r.json?.error).join());
  refusals.push('LINK');
  const api = as(tokenOne);
  const added = (await api('GET', '')).json.passkeys.find((p) => p.name !== 'First');
  accepted(await api('POST', `${added.passkey_id}/remove/`, { confirmation: await confirmWith(api, one) }));
});

await test('a password confirms, and five wrong ones lock it', async () => {
  const api = as(tokenOne);
  const add = async (password) => api('POST', '', { ...newPasskey((await api('GET', 'challenge/')).json).body, confirmation: { password } });
  const { passkey_id: id } = accepted(await add(PASSKEY_TEST_PASSWORD));
  const remove = (password) => api('POST', `${id}/remove/`, { confirmation: { password } });
  for (let i = 0; i < 5; i += 1) notConfirmed(await (i % 2 ? add : remove)('not-the-password'));
  notConfirmed(await remove(PASSKEY_TEST_PASSWORD));
  assert.equal(lastReason('TEST_PASSKEY_ONE'), 'PASSWORD');
  assert.equal((await pub('login', { username: 'TEST_PASSKEY_ONE', password: PASSKEY_TEST_PASSWORD })).status, 401, 'the lock is the one for signing in');
  sql(`delete from jwt_scaffold_login_failures where username = 'TEST_PASSKEY_ONE';
commit;`);
  accepted(await remove(PASSKEY_TEST_PASSWORD));
});

await test('nobody can list passkeys without a token', async () => {
  assert.equal((await call('GET', `${ORDS_BASE_URL}/passkeys/`)).status, 401);
});

// Agents are off until an application sets agents.role (deploy/create/95_data.sql), and then nobody can make one.
const agentsOn = /AGENTS=on/.test(sql(`select 'AGENTS=' || case when max(config_value) is null then 'off' else 'on' end
  from road_config where config_key = 'agents.role';`));
if (!agentsOn) console.log('[INFO] Agents are off (agents.role is not set) - the agent passkey test is skipped');
else await test('an agent cannot add a passkey', async () => {
  const auth = { Authorization: `Bearer ${tokenOne}` };
  const agent = await call('POST', `${ORDS_BASE_URL}/agents/`, { display_name: 'Passkey test agent' }, { ...auth, 'Idempotency-Key': crypto.randomUUID() });
  assert.equal(agent.json?.decision, 'accepted', agent.text);
  const key = await call('POST', `${ORDS_BASE_URL}/agents/${agent.json.result.agent_id}/keys/`, { name: 'test' }, { ...auth, 'Idempotency-Key': crypto.randomUUID() });
  assert.equal(key.json?.decision, 'accepted', 'making the key');
  const secret = Object.values(key.json.result).find((v) => typeof v === 'string' && v.length > 48);
  const session = await call('POST', `${AUTH_BASE_URL}/api-auth/tokens`, { api_key: secret });
  assert.equal(session.status, 200, 'the agent signs in');
  for (const [method, route] of [['GET', 'challenge/'], ['GET', 'confirm/'], ['POST', ''], ['POST', `${extraId}/remove/`]]) {
    const res = await as(session.json.access_token)(method, route, method === 'POST' ? {} : undefined);
    assert.ok([401, 403].includes(res.status), `agent ${method}: HTTP ${res.status}`);
  }
});

sql(`update road_config set config_value = 'off' where config_key = 'signin.password';
update road_principals set status = 'SUSPENDED' where subject = 'TEST_PASSKEY_TWO';
commit;`);

await test('with passwords off, the right password gets the answer for a wrong one', async () => {
  const methods = await call('GET', `${AUTH_BASE_URL}/jwt-auth/methods`);
  assert.deepEqual(methods.json, { password: false, passkey: true, passkey_domain: PASSKEY_DOMAIN, email: EMAIL_ON });
  const right = await pub('login', { username: 'TEST_PASSKEY_ONE', password: PASSKEY_TEST_PASSWORD });
  const wrong = await pub('login', { username: 'TEST_PASSKEY_ONE', password: 'not-the-password' });
  assert.equal(right.status, 401);
  assert.equal(right.text, wrong.text);
  assert.equal(right.json.error, 'invalid_credentials');
  isToken(await pub('passkey/login', signIn(one, await signinOptions())));
  const api = as(tokenOne);
  assert.equal((await api('GET', 'confirm/')).json.password, false);
  notConfirmed(await api('POST', `${extraId}/remove/`, { confirmation: { password: PASSKEY_TEST_PASSWORD } }));
});

await test('a suspended person is refused', async () => {
  refused(await pub('passkey/login', signIn(two, await signinOptions())), 'NOT_ACTIVE');
  assert.equal((await as(tokenTwo)('GET', '')).status, 401);
});

if (EMAIL_ON) {
  // TEST_PASSKEY_TWO is suspended by now.
  await test('asking for an email link says the same to everyone, and queues at most 3 an hour', async () => {
    const answers = [];
    for (const email of ['TEST_PASSKEY_ONE@road-kit.test', 'nobody@road-kit.test', 'test_passkey_two@road-kit.test', 'x',
      ...Array(3).fill('test_passkey_one@road-kit.test')]) {
      const res = await pub('setup/email', { email });
      assert.equal(res.status, 200, res.text);
      answers.push(res.text);
    }
    assert.equal(new Set(answers).size, 1);
    assert.equal(queued('setup_link', 'TEST_PASSKEY_ONE'), 3);
    assert.equal(queued('setup_link', 'TEST_PASSKEY_TWO'), 0);
    // Six were added by now, and 5 is the most in 24 hours.
    assert.equal(queued('passkey_added', 'TEST_PASSKEY_ONE'), 5);
    assert.equal((await pub('setup/email', {})).status, 400);
  });

  await test('asking for a link does not wait for a locked person, and queues nothing', async () => {
    sql(`delete from email_queue where kind = 'setup_link' and principal_id =
  (select principal_id from road_principals where subject = 'TEST_PASSKEY_ONE');
commit;`);
    const person = "select principal_id from road_principals where subject = 'TEST_PASSKEY_ONE' for update";
    const file = path.join(PROJECT_ROOT, 'tmp', `passkeys_lock_${process.pid}.sql`);
    fs.writeFileSync(file, `${person};\nexec dbms_session.sleep(25)\nrollback;\n`, { mode: 0o600 });
    const holder = spawn(path.join(PROJECT_ROOT, 'bin/run-sql.sh'), ['--query', '--env', ROAD_ENV_NAME, '--script', file],
      { cwd: PROJECT_ROOT, stdio: 'ignore' });
    let released = false;
    const ended = new Promise((resolve) => { holder.on('exit', () => { released = true; resolve(); }); });
    try {
      const free = () => /principal=\d/.test(sql(`begin for p in (${person} skip locked) loop
  dbms_output.put_line('principal=' || p.principal_id); end loop; rollback; end;\n/`));
      while (free()) assert.ok(!released, 'the lock was never held');
      const start = Date.now();
      const res = await pub('setup/email', { email: 'test_passkey_one@road-kit.test' });
      assert.equal(res.status, 200, res.text);
      assert.ok(!released && Date.now() - start < 5000, 'it waited for the lock');
    } finally {
      await ended;
      fs.rmSync(file, { force: true });
    }
    assert.equal(queued('setup_link', 'TEST_PASSKEY_ONE'), 0);
  });
} else {
  await test('with email off, asking for an email link is refused', async () => {
    const res = await pub('setup/email', { email: 'test_passkey_one@road-kit.test' });
    assert.equal(res.status, 403, res.text);
    assert.equal(res.json.error, 'email_off');
    assert.equal(queued('setup_link', 'TEST_PASSKEY_ONE') + queued('passkey_added', 'TEST_PASSKEY_ONE'), 0);
  });
}

await test('the page about emails answers GET and a one-click unsubscribe POST alike', async () => {
  const page = await call('GET', `${AUTH_BASE_URL}/jwt-auth/emails`);
  const post = await fetch(`${AUTH_BASE_URL}/jwt-auth/emails`, { method: 'POST', body: new URLSearchParams({ 'List-Unsubscribe': 'One-Click' }) });
  assert.equal(page.status, 200, page.text);
  assert.match(page.text, /no mailing list/);
  assert.equal(post.status, 200);
  assert.match(post.headers.get('content-type'), /^text\/html; *charset=utf-8/i);
  assert.equal(post.headers.get('set-cookie'), null);
  assert.equal(await post.text(), page.text);
});

// Only as many as the database still records. Someone else's refusal in between does no harm.
await test('the database holds the reason for each refusal', async () => {
  const expected = refusals.slice(0, Number(PASSKEY_REFUSALS_ROOM));
  if (expected.length < refusals.length) {
    console.log(`[INFO] the limit on recorded refusals leaves room for ${expected.length} of ${refusals.length}`);
  }
  const out = sql(`select 'REASON=' || json_value(rejections, '$[0].rule_id') from road_decisions
 where decision_id > ${Number(PASSKEY_FIRST_DECISION)} and principal_id is null
   and action_id in ('passkeys.signin', 'passkeys.setup') order by decision_id;`);
  const reasons = [...out.matchAll(/^REASON=(\w+)/gm)].map((m) => m[1]);
  let next = 0;
  for (const reason of reasons) if (reason === expected[next]) next += 1;
  assert.equal(next, expected.length, `recorded: ${reasons}; expected, in this order: ${expected}`);
});

console.log(`[INFO] passkeys.test.mjs: ${passed} passed, 0 failed`);
