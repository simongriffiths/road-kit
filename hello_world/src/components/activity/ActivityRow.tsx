import { Bot } from 'lucide-react';

import type { ActivityEntry } from '../../api/activity';
import { showDateTime, showTime } from '../../utils/dates';
import { Notice } from '../road/Notice';

// What each action is called: after it was done, and after "tried to" when it was refused.
const VERBS = new Map<string, [done: string, tried: string]>(Object.entries({
  'todos.create': ['added', 'add'],
  'todos.revise': ['changed', 'change'],
  'todos.complete': ['completed', 'complete'],
  'todos.reopen': ['reopened', 'reopen'],
  'todos.delete': ['deleted', 'delete'],
  'agents.create': ['created', 'create'],
  'agents.retire': ['retired', 'retire'],
  'api_keys.create': ['created', 'create'],
  'api_keys.delete': ['revoked', 'revoke']
}));

function subjectText(subject: ActivityEntry['subject'] | null): string {
  const name = subject?.name;
  switch (subject?.kind) {
    case 'todo': return name ? `"${name}"` : 'a todo';
    case 'agent': return name ? `the agent "${name}"` : 'an agent';
    case 'api_key': return name ? `the key "${name}"` : 'a key';
    default: return name ? `"${name}"` : 'something';
  }
}

// The sentence after the actor's name. An action this page does not know is called a change.
function sentence(e: ActivityEntry): string {
  const refused = e.decision === 'rejected';
  // A purge covers many todos, so it has no subject to name.
  if (e.action_id === 'todos.purge') return refused ? 'tried to clear out old todos' : 'cleared out old todos';
  const [done, tried] = VERBS.get(e.action_id) ?? ['made a change to', 'make a change to'];
  return `${refused ? `tried to ${tried}` : done} ${subjectText(e.subject)}`;
}

// One decision: who, what they did, when, and the database's reason if it was refused.
// `you` is the signed-in person's initials, shown on their own entries.
export function ActivityRow({ entry, you }: { entry: ActivityEntry; you: string }) {
  const { actor } = entry;
  const agent = actor.kind === 'agent';
  return (
    <li
      className="flex items-start gap-3 border-b border-divider px-4 py-3 outline-none last:border-b-0 focus-visible:bg-hover sm:px-5"
      data-testid={`activity-${entry.decision_id}`}
      tabIndex={-1}
    >
      <span
        aria-hidden="true"
        className={`flex size-8 shrink-0 items-center justify-center bg-primary-soft text-xs font-bold text-primary-strong ${agent ? 'rounded-lg' : 'rounded-full'}`}
      >
        {agent ? <Bot className="size-4" /> : you}
      </span>
      <div className="flex min-w-0 flex-1 flex-col gap-2 pt-1">
        <div className="flex items-baseline gap-3">
          <p className="m-0 min-w-0 flex-1 text-[15px] [overflow-wrap:anywhere]">
            <strong className="font-semibold">{agent ? actor.name : 'You'}</strong> {sentence(entry)}
          </p>
          <time className="shrink-0 text-[13px] text-muted-foreground" dateTime={entry.decided_at} title={showDateTime(entry.decided_at)}>
            {showTime(entry.decided_at)}
          </time>
        </div>
        {entry.decision === 'rejected' ? (
          <Notice kind="warning" quiet>
            <strong className="font-semibold">Refused.</strong> {entry.rejections.map((r) => r.message).join(' ')}
          </Notice>
        ) : null}
      </div>
    </li>
  );
}
