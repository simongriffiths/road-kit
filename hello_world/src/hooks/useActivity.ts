import { useEffect, useRef, useState } from 'react';

import { listActivity } from '../api/activity';
import type { ActivityEntry, ActivityFilter, Actor } from '../api/activity';
import { isApiError } from '../types/api';

const problemText = (e: unknown) =>
  (isApiError(e) && e.status === 403 ? 'You are not allowed to see activity.' : 'Could not read the activity.');

// The activity list with its filter and paging. The API does the filtering.
export function useActivity(startWith: number | null) {
  const [filter, setFilterState] = useState<ActivityFilter>({ refusedOnly: false, principalId: startWith });
  // Null until the first answer for this filter. It stays null if that read fails.
  const [items, setItems] = useState<ActivityEntry[] | null>(null);
  const [actors, setActors] = useState<Actor[]>([]);
  const [nextBefore, setNextBefore] = useState<number | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  // Counts the filters. An answer to a filter that is no longer the current one is dropped.
  const latest = useRef(0);

  useEffect(() => {
    const ticket = ++latest.current;
    listActivity(filter)
      .then((r) => {
        if (ticket !== latest.current) return;
        setItems(r.items);
        setActors(r.actors);
        setNextBefore(r.hasMore ? r.next_before : null);
      })
      .catch((e: unknown) => { if (ticket === latest.current) setProblem(problemText(e)); });
  }, [filter]);

  const setFilter = (change: Partial<ActivityFilter>) => {
    setItems(null);
    setNextBefore(null);
    setProblem(null);
    setLoadingMore(false);
    setFilterState({ ...filter, ...change });
  };

  async function showMore() {
    if (nextBefore === null || loadingMore) return;
    const ticket = latest.current;
    setLoadingMore(true);
    try {
      const r = await listActivity(filter, nextBefore);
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

  return { filter, setFilter, items, actors, hasMore: nextBefore !== null, loadingMore, problem, showMore };
}
