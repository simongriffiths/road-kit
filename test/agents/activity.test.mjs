#!/usr/bin/env node
// The list a person shares with their agents, and the activity view, over HTTP. Run by
// bin/run-agent-tests.sh. TEST_AGENT_OWNER (OWNER) makes an agent and a key; the agent's token works
// on OWNER's todos; OWNER reads what both of them did at GET /activity/; another person
// (TEST_AGENT_OTHER) and their agent see none of it, nor does an administrator (TEST_AGENT_ADMIN). The PL/SQL suites demo_todo_api_test and
// demo_activity_api_test cover each rule; this covers the routes, the privilege and the token's scope.
// Needs ORDS_BASE_URL, AUTH_URL, TOKEN_OWNER, TOKEN_OTHER, TOKEN_ADMIN. Keys are never printed.

const base = process.env.ORDS_BASE_URL;
const authUrl = process.env.AUTH_URL;
let pass = 0;
let fail = 0;
const check = (label, cond, detail) => {
  if (cond) { pass++; console.log(`[PASS] ${label}`); } else { fail++; console.log(`[FAIL] ${label}${detail !== undefined ? ` -- ${JSON.stringify(detail).slice(0, 300)}` : ''}`); }
};
const stamp = Date.now();
let seq = 0;
async function call(method, path, token, body) {
  const headers = { ...(token ? { Authorization: `Bearer ${token}` } : {}) };
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  if (method !== 'GET') headers['Idempotency-Key'] = `activity-${stamp}-${++seq}`;
  const res = await fetch(`${base}${path}`, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* not JSON */ }
  return { status: res.status, json, text };
}
const OWNER = process.env.TOKEN_OWNER;
const OTHER = process.env.TOKEN_OTHER;
const ADMIN = process.env.TOKEN_ADMIN;

// An agent of the person, with a key traded for a token.
async function makeAgent(person, name) {
  const made = await call('POST', '/agents/', person, { display_name: name });
  const id = made.json?.result?.agent_id;
  const k = await call('POST', `/agents/${id}/keys/`, person, { name: `${name} key` });
  const res = await fetch(authUrl, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ api_key: k.json?.result?.api_key }) });
  return { id, secret: k.json?.result?.api_key, prefix: k.json?.result?.key_prefix, token: (await res.json()).access_token };
}
const agent = await makeAgent(OWNER, 'agent-test helper');
const stranger = await makeAgent(OTHER, 'agent-test stranger');
check('both agents have a token', Boolean(agent.token && stranger.token));

// --- one list
const title = `agent-test shared ${stamp}`;
let r = await call('POST', '/todos/', OWNER, { title });
const id = r.json?.result?.todo_id;
const ownerToken = r.json?.result?.read_token;
r = await call('GET', '/todos/', agent.token);
const seen = r.json?.items?.find((t) => t.todo_id === id);
check('the agent lists its owner\'s todo', r.status === 200 && seen?.title === title, r.json);
const person = seen?.owner_principal_id;
r = await call('POST', `/todos/${id}/completions/`, agent.token, { read_token: r.json?.read_token });
check('and completes it', r.json?.decision === 'accepted', r.json);
r = await call('GET', `/todos/${id}/`, OWNER);
check('the owner sees it done', r.json?.todo?.status === 'DONE', r.json);
r = await call('POST', `/todos/${id}/reopenings/`, OWNER, { read_token: ownerToken });
check('the owner\'s earlier read token is stale after the agent\'s change', r.json?.rejections?.[0]?.rule_id === 'STALE_TOKEN', r.json);
const agentTitle = `agent-test from the agent ${stamp}`;
r = await call('POST', '/todos/', agent.token, { title: agentTitle });
const agentTodo = r.json?.result?.todo_id;
r = await call('GET', `/todos/${agentTodo}/`, OWNER);
check('a todo the agent adds is on its owner\'s list', r.json?.todo?.owner_principal_id === person, r.json);
r = await call('POST', '/todos/', OWNER, { title: agentTitle });
check('one title for the whole list: TITLE_TAKEN', r.json?.rejections?.[0]?.rule_id === 'TITLE_TAKEN' && r.json.rejections[0].ids?.[0] === agentTodo, r.json);
r = await call('POST', '/todos/', agent.token, { title: 'forged', owner_principal_id: person });
check('the agent may not name an owner: 400', r.status === 400, r.status);
r = await call('GET', `/todos/${id}/`, stranger.token);
check('another person\'s agent: 404', r.status === 404, r.status);
r = await call('GET', `/todos/?owner=${person}`, stranger.token);
check('nor may it ask for the list by owner: 403', r.status === 403, r.status);
r = await call('POST', '/todos/', agent.token, { title: agentTitle });
check('the agent is refused a title that is taken', r.json?.decision === 'rejected', r.json);
const refusedId = r.json?.audit_id;

// --- the activity view
r = await call('GET', '/activity/', OWNER);
const view = r.json;
const latest = view?.items?.[0];
check('GET /activity/: 200, with the standard fields', r.status === 200 && view.contract_version && view.as_at && view.scope && view.limit === 25, r.json);
check('newest first: the agent\'s refusal, with its rule and the title',
  latest?.decision_id === refusedId && latest.actor.kind === 'agent' && latest.actor.principal_id === agent.id && latest.actor.name === 'agent-test helper'
  && latest.decision === 'rejected' && latest.rejections?.[0]?.rule_id === 'TITLE_TAKEN' && latest.rejections[0].message
  && latest.subject.kind === 'todo' && latest.subject.name === agentTitle, latest);
check('an item has exactly the fields of the contract',
  JSON.stringify(Object.keys(latest ?? {}).sort()) === JSON.stringify(['action_id', 'actor', 'decided_at', 'decision', 'decision_id', 'rejections', 'subject']), Object.keys(latest ?? {}));
const made = view?.items?.find((i) => i.action_id === 'agents.create');
const keyed = view?.items?.find((i) => i.action_id === 'api_keys.create');
check('making an agent and a key is there, by name',
  made?.subject?.kind === 'agent' && made.subject.name === 'agent-test helper' && made.actor.kind === 'you'
  && keyed?.subject?.kind === 'api_key' && keyed.subject.name === 'agent-test helper key' && keyed.rejections.length === 0, { made, keyed });
check('no key, prefix or idempotency key', !r.text.includes(agent.secret) && !r.text.includes(agent.prefix) && !r.text.includes(`activity-${stamp}`));
check('actors: you first, then your agent', view?.actors?.[0]?.kind === 'you' && view.actors[0].principal_id === person && view.actors.some((a) => a.principal_id === agent.id && a.kind === 'agent'), view?.actors);
check('the other person\'s agent is not there', !r.text.includes('agent-test stranger'));

r = await call('GET', '/activity/?decision=rejected', OWNER);
check('refusals only', r.json?.items?.length >= 3 && r.json.items.every((i) => i.decision === 'rejected' && i.rejections.length > 0), r.json?.items?.length);
r = await call('GET', `/activity/?principal_id=${agent.id}`, OWNER);
check('one actor only', r.json?.items?.length >= 3 && r.json.items.every((i) => i.actor.principal_id === agent.id), r.json?.items?.length);

const all = (await call('GET', '/activity/?limit=100', OWNER)).json?.items?.map((i) => i.decision_id) ?? [];
const paged = [];
let before = '';
let pages = 0;
do {
  r = await call('GET', `/activity/?limit=3${before}`, OWNER);
  paged.push(...(r.json?.items ?? []).map((i) => i.decision_id));
  before = r.json?.next_before ? `&before=${r.json.next_before}` : '';
  pages++;
} while (r.json?.hasMore && pages < 40);
check('pages of three add up to the whole, in order', pages > 1 && r.json?.next_before === null && JSON.stringify(paged) === JSON.stringify(all), { pages, paged: paged.length, all: all.length });

for (const [label, query] of [['another decision value', 'decision=accepted'], ['a before that is no number', 'before=abc'], ['a principal_id that is no number', 'principal_id=abc']]) {
  r = await call('GET', `/activity/?${query}`, OWNER);
  check(`${label}: 400`, r.status === 400, r.status);
}
const foreign = await call('GET', `/activity/?principal_id=${stranger.id}`, OWNER);
const nobody = await call('GET', '/activity/?principal_id=999999999999', OWNER);
check('another person\'s agent and one that does not exist: the same 400', foreign.status === 400 && nobody.status === 400 && foreign.json?.message === nobody.json?.message, { foreign: foreign.json, nobody: nobody.json });

r = await call('GET', '/activity/', OTHER);
check('another person sees only their own', r.status === 200 && !r.text.includes(title) && !r.text.includes('agent-test helper'), r.status);
r = await call('GET', '/activity/', ADMIN);
check('so does an administrator', r.status === 200 && !r.text.includes(title) && !r.json.actors.some((a) => a.principal_id === agent.id), r.status);
r = await call('GET', '/activity/', agent.token);
check('an agent\'s token does not reach it', r.status === 401 || r.status === 403, r.status);
r = await call('GET', '/activity/', null);
check('nor does a request with no token: 401', r.status === 401, r.status);

console.log(`[INFO] shared list and activity over HTTP: ${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
