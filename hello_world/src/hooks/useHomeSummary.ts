import { useEffect, useState } from 'react';

import { listAgents } from '../api/agents';
import type { Agent } from '../api/agents';
import { listTodos } from '../api/todos';
import { dueBucket } from '../utils/dates';
import { useTodos } from './useTodos';

// What Home shows (spec-patch-18 section 7.2): the counts and the due list come from one read of
// up to 100 open todos, the API's maximum, so a long list is said to be cut off, not guessed at.

export const HOME_LIMIT = 100;

// 'off' means that this person cannot have agents here, or that the list could not be read.
export type HomeAgents = Agent[] | 'reading' | 'off';

export function useHomeSummary() {
  const todos = useTodos(HOME_LIMIT);
  const [agents, setAgents] = useState<HomeAgents>('reading');
  // Null until it is decided. It is decided once, so the welcome stays while the person tries its
  // steps, until they leave the page.
  const [firstVisit, setFirstVisit] = useState<boolean | null>(null);

  useEffect(() => {
    listAgents()
      .then((r) => setAgents(r.agents.length === 0 && !r.self_serve ? 'off' : r.agents))
      .catch(() => setAgents('off'));
  }, []);

  // A first visit is a person with no open todos, no done todos and no agents. Done todos are read
  // only when the other two are empty. If todos cannot be read, it is not taken for a first visit.
  const { items, readProblem } = todos;
  useEffect(() => {
    if (firstVisit !== null) return undefined;
    if (readProblem || (items && items.length > 0) || (Array.isArray(agents) && agents.length > 0)) {
      setFirstVisit(false);
      return undefined;
    }
    if (items === null || agents === 'reading') return undefined;
    let current = true;
    listTodos('DONE', '', 0, 1)
      .then((r) => { if (current) setFirstVisit(r.items.length === 0); })
      .catch(() => { if (current) setFirstVisit(false); });
    return () => { current = false; };
  }, [agents, firstVisit, items, readProblem]);

  const open = items ?? [];
  const overdue = open.filter((t) => dueBucket(t.due_at) === 'overdue');
  const today = open.filter((t) => dueBucket(t.due_at) === 'today');

  // The first eight, overdue first. A todo that is being edited stays in the list until the edit ends.
  const due = [
    ...open.filter((t) => todos.bucketOf(t) === 'overdue'),
    ...open.filter((t) => todos.bucketOf(t) === 'today')
  ];

  return {
    todos,
    agents,
    firstVisit,
    counts: items && { open: open.length, today: today.length, overdue: overdue.length },
    dueList: due.filter((t, i) => i < 8 || todos.isHeld(t))
  };
}
