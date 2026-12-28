import { useEffect, useRef, useState } from 'react';

import { listActivity } from '../api/activity';
import type { ActivityEntry, Actor } from '../api/activity';
import { isApiError } from '../types/api';

const problemText = (e: unknown) =>
  (isApiError(e) && e.status === 403 ? 'You are not allowed to see activity.' : 'Could not read the activity.');

// The activity list, for everyone or for one actor, with its paging. The API does the filtering.
export function useActivity(startWith: number | null) {
  // One actor, or null for everyone.
  const [who, setWhoState] = useState(startWith);
  // Null until the first answer for this choice. It stays null if that read fails.
  const [items, setItems] = useState<ActivityEntry[] | null>(null);
  const [actors, setActors] = useState<Actor[]>([]);
  const [nextBefore, setNextBefore] = useState<number | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  // Counts the choices. An answer to a choice that is no longer the current one is dropped.
  const latest = useRef(0);

  useEffect(() => {
    const ticket = ++latest.current;
    listActivity(who)
      .then((r) => {
        if (ticket !== latest.current) return;
        setItems(r.items);
        setActors(r.actors);
        setNextBefore(r.hasMore ? r.next_before : null);
      })
      .catch((e: unknown) => { if (ticket === latest.current) setProblem(problemText(e)); });
  }, [who]);

  const setWho = (principalId: number | null) => {
    setItems(null);
    setNextBefore(null);
    setProblem(null);
    setLoadingMore(false);
    setWhoState(principalId);
  };

  async function showMore() {
    if (nextBefore === null || loadingMore) return;
    const ticket = latest.current;
    setLoadingMore(true);
    try {
      const r = await listActivity(who, nextBefore);
      if (ticket !== latest.current) return;
      setItems((was) => (was ?? []).concat(r.items));
      setNextBefore(r.hasMore ? r.next_before : null);
      setProblem(null);
    } catch (e) {
      if (ticket === latest.current) setProblem(problemText(e));
    } finally {
      if (ticket === latest.current) setLoadingMore(false);
    }
  }

  return { who, setWho, items, actors, hasMore: nextBefore !== null, loadingMore, problem, showMore };
}
