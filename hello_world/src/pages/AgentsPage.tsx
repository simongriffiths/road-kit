import { FormEvent, useCallback, useEffect, useState } from 'react';

import { createAgent, createKey, listAgents, newKey, retireAgent, revokeKey } from '../api/agents';
import type { Agent, AgentKey } from '../api/agents';
import { Bot } from 'lucide-react';
import { Link } from 'react-router-dom';

import { NewKeyPanel } from '../components/agents/NewKeyPanel';
import type { NewKey } from '../components/agents/NewKeyPanel';
import { ConfirmDialog } from '../components/road/ConfirmDialog';
import type { ConfirmRequest } from '../components/road/ConfirmDialog';
import { EmptyState } from '../components/road/EmptyState';
import { Notice } from '../components/road/Notice';
import { PageColumn } from '../components/road/PageColumn';
import { PageHeader } from '../components/road/PageHeader';
import { StatusBadge } from '../components/road/StatusBadge';
import { control, panel } from '../components/road/styles';
import { Button } from '../components/ui/button';
import { Input } from '../components/ui/input';
import { Skeleton } from '../components/ui/skeleton';
import { pageTitle } from '../config/app';
import { isApiError } from '../types/api';
import type { GovernedOutcome } from '../types/api';
import { showDateTime } from '../utils/dates';

// My agents (spec-patch-15 section 4.6). A person creates agents of their own, each its own identity
// that they own, and keys for them; a key is shown once and never again. Holders of
// road.api_key.manage switch to All agents, to see and revoke everyone's.

const when = (iso: string | null) => (iso ? showDateTime(iso) : 'never');
const refusal = (o: GovernedOutcome) => (o.decision === 'rejected' ? o.rejections.map((r) => r.message).join(' ') : null);

export function AgentsPage() {
  const [agents, setAgents] = useState<Agent[] | null>(null);
  const [all, setAll] = useState(false);
  const [canSeeAll, setCanSeeAll] = useState(false);
  const [selfServe, setSelfServe] = useState(true);
  const [notice, setNotice] = useState<string | null>(null);
  const [name, setName] = useState('');
  const [agentKey, setAgentKey] = useState(newKey());
  const [keyNames, setKeyNames] = useState<Record<number, string>>({});
  const [confirming, setConfirming] = useState<ConfirmRequest | null>(null);
  const [made, setMade] = useState<NewKey | null>(null);

  const load = useCallback(async () => {
    try {
      const r = await listAgents(all);
      setAgents(r.agents);
      setSelfServe(r.self_serve);
    } catch (e) {
      setNotice(isApiError(e) && e.status === 403 ? 'You may not manage agents here.' : 'Could not load your agents.');
      setAgents([]);
    }
  }, [all]);

  useEffect(() => { document.title = pageTitle(all ? 'All agents' : 'My agents'); }, [all]);

  useEffect(() => {
    void load();
    void listAgents(true).then(() => setCanSeeAll(true)).catch(() => setCanSeeAll(false));
  }, [load]);

  async function act(work: () => Promise<GovernedOutcome>, done?: string) {
    try {
      const o = await work();
      setNotice(refusal(o) ?? done ?? null);
      await load();
      return o;
    } catch (e) {
      setNotice(isApiError(e) ? e.message : 'Something went wrong.');
      return null;
    }
  }

  async function handleAgent(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const o = await act(() => createAgent(name.trim(), agentKey), `Created ${name.trim()}.`);
    if (o?.decision === 'accepted') {
      setName('');
      setAgentKey(newKey());
    }
  }

  async function handleKey(event: FormEvent<HTMLFormElement>, agent: Agent) {
    event.preventDefault();
    const keyName = (keyNames[agent.agent_id] ?? '').trim();
    const o = await act(() => createKey(agent.agent_id, keyName));
    if (o?.decision === 'accepted') {
      const { key_id: keyId, api_key: secret } = o.result as { key_id: number; api_key?: string };
      setMade(secret ? { keyId, keyName, secret, agentId: agent.agent_id, agentName: agent.display_name, agentSubject: agent.subject } : null);
      setKeyNames({ ...keyNames, [agent.agent_id]: '' });
    }
  }

  // Forgets the key, and moves the focus from the closed panel to the agent it was made for.
  function closeKey() {
    const card = made ? document.getElementById(`agent-${made.agentId}`) : null;
    setMade(null);
    card?.focus();
  }

  function handleRevoke(agent: Agent, k: AgentKey) {
    setConfirming({
      title: `Revoke "${k.name}" (${k.key_prefix}...)?`,
      text: 'Tools using it stop within 15 minutes.',
      confirmLabel: 'Revoke',
      onConfirm: () => void act(() => revokeKey(agent.agent_id, k.key_id), `Revoked "${k.name}".`)
    });
  }

  function handleRetire(agent: Agent) {
    setConfirming({
      title: `Retire ${agent.display_name}?`,
      text: 'Its keys stop working and it cannot be used again.',
      confirmLabel: 'Retire',
      onConfirm: () => void act(() => retireAgent(agent.agent_id), `Retired ${agent.display_name}.`)
    });
  }

  return (
    <PageColumn>
      <PageHeader
        description="Create an agent, such as Claude Code, and give it a key for each place it runs. You can revoke a key at any time."
        title={all ? 'All agents' : 'My agents'}
      />
      {canSeeAll ? (
        <label className="flex items-center gap-2 text-sm">
          <input checked={all} className="size-4 accent-primary" onChange={(e) => setAll(e.target.checked)} type="checkbox" />
          Show every agent
        </label>
      ) : null}

      {notice ? <Notice kind="warning">{notice}</Notice> : null}

      {made ? <NewKeyPanel key={made.keyId} made={made} onDone={closeKey} /> : null}

      {selfServe && !all ? (
        <form className={`flex flex-wrap items-end gap-3 p-4 sm:p-5 ${panel}`} onSubmit={(e) => void handleAgent(e)}>
          <label className="flex min-w-56 flex-1 flex-col gap-1.5 text-sm font-medium">
            New agent
            <Input className={control} maxLength={80} onChange={(e) => setName(e.target.value)} placeholder="My Claude Code" required value={name} />
          </label>
          <Button className={`${control} px-4`} type="submit">Create agent</Button>
        </form>
      ) : null}
      {!selfServe ? <p className="m-0 text-sm text-muted-foreground">Agents are not switched on in this application.</p> : null}

      {agents === null ? <Skeleton className="h-32 w-full rounded-xl" /> : null}
      {agents?.length === 0 ? (
        <div className={panel}><EmptyState icon={<Bot className="size-5" />}>No agents yet.</EmptyState></div>
      ) : null}
      {agents?.map((a) => (
        <section aria-label={a.display_name} className={`flex flex-col gap-4 p-4 outline-none focus-visible:ring-3 focus-visible:ring-ring/50 sm:p-5 ${panel}`} data-testid={`agent-${a.agent_id}`} id={`agent-${a.agent_id}`} key={a.agent_id} tabIndex={-1}>
          <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
            <div className="flex w-full min-w-0 items-center gap-3 sm:w-auto">
              <h2 className="m-0 min-w-0 text-base font-semibold [overflow-wrap:anywhere]">{a.display_name}</h2>
              <StatusBadge kind={a.status === 'ACTIVE' ? 'success' : 'neutral'}>{a.status.toLowerCase()}</StatusBadge>
            </div>
            <div className="flex w-full flex-wrap items-center gap-x-3 gap-y-1 sm:w-auto sm:flex-1 sm:basis-80 sm:flex-nowrap">
              <span className="min-w-0 basis-full text-xs text-muted-foreground [overflow-wrap:anywhere] sm:flex-1 sm:basis-0">{a.subject}{a.owner ? `, owned by ${a.owner}` : ', shared'}</span>
              <div className="flex shrink-0 items-center gap-3 empty:hidden">
                {all ? null : <Link aria-label={`See activity of ${a.display_name}`} className="text-[13px] font-medium" state={{ principalId: a.agent_id }} to="/activity">See activity</Link>}
                {a.status === 'ACTIVE' ? <Button onClick={() => handleRetire(a)} size="sm" variant="outline">Retire</Button> : null}
              </div>
            </div>
          </div>
          {(a.keys ?? []).length > 0 ? (
            <ul className="m-0 list-none overflow-hidden rounded-lg border border-divider p-0">
              {(a.keys ?? []).map((k) => (
                <li className="flex flex-wrap items-center gap-x-4 gap-y-1 border-b border-divider px-3.5 py-2.5 text-sm last:border-b-0" key={k.key_id}>
                  <span className="min-w-0 flex-1 basis-40 font-medium [overflow-wrap:anywhere]">{k.name}</span>
                  <code className="font-mono text-xs">{k.key_prefix}...</code>
                  <span className="text-xs text-muted-foreground">last used {when(k.last_used_at)}</span>
                  {k.revoked_at
                    ? <StatusBadge>revoked</StatusBadge>
                    : <Button onClick={() => handleRevoke(a, k)} size="sm" variant="ghost">Revoke</Button>}
                </li>
              ))}
            </ul>
          ) : null}
          {a.status === 'ACTIVE' ? (
            <form className="flex flex-wrap items-end gap-3" onSubmit={(e) => void handleKey(e, a)}>
              <label className="flex min-w-56 flex-1 flex-col gap-1.5 text-sm font-medium">
                Where the key will be used
                <Input
                  aria-label={`Key name for ${a.display_name}`}
                  className={control}
                  maxLength={80}
                  onChange={(e) => setKeyNames({ ...keyNames, [a.agent_id]: e.target.value })}
                  placeholder="the MacBook"
                  required
                  value={keyNames[a.agent_id] ?? ''}
                />
              </label>
              <Button className={`${control} px-4`} type="submit">Create a key</Button>
              <p className="m-0 w-full text-xs text-muted-foreground">A key is for an agent that runs on a computer with a terminal.</p>
            </form>
          ) : null}
        </section>
      ))}
      <ConfirmDialog onClose={() => setConfirming(null)} request={confirming} />
    </PageColumn>
  );
}
