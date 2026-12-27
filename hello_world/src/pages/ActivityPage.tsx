import { useEffect, useRef } from 'react';
import { Activity } from 'lucide-react';
import { useLocation, useOutletContext } from 'react-router-dom';

import type { ActivityEntry } from '../api/activity';
import { ActivityRow } from '../components/activity/ActivityRow';
import { DataList } from '../components/road/DataList';
import type { DataGroup } from '../components/road/DataList';
import type { ShellContext } from '../components/road/AppShell';
import { EmptyState } from '../components/road/EmptyState';
import { Notice } from '../components/road/Notice';
import { PageColumn } from '../components/road/PageColumn';
import { PageHeader } from '../components/road/PageHeader';
import { SegmentedControl } from '../components/road/SegmentedControl';
import { control, panel } from '../components/road/styles';
import { Button } from '../components/ui/button';
import { Skeleton } from '../components/ui/skeleton';
import { pageTitle } from '../config/app';
import { useActivity } from '../hooks/useActivity';
import { showDay } from '../utils/dates';
import { initials } from '../utils/initials';

// Activity: what the person and their agents did, from the database's own record of its decisions.
// Refused actions are listed with the reason the database gave.

function byDay(items: ActivityEntry[], you: string): DataGroup[] {
  const days = new Map<string, ActivityEntry[]>();
  for (const e of items) {
    const day = showDay(e.decided_at);
    days.set(day, [...(days.get(day) ?? []), e]);
  }
  // No count: the last day may go on under Show more.
  return [...days].map(([label, entries]) => ({
    label,
    count: null,
    rows: entries.map((e) => <ActivityRow entry={e} key={e.decision_id} you={you} />)
  }));
}

export function ActivityPage() {
  // An agent's card on My agents links here with that agent chosen.
  const location = useLocation();
  const a = useActivity((location.state as { principalId?: number } | null)?.principalId ?? null);
  const { principal } = useOutletContext<ShellContext>();
  const { items, filter } = a;
  const list = useRef<HTMLDivElement>(null);
  const firstNew = useRef<number | null>(null);

  useEffect(() => { document.title = pageTitle('Activity'); }, []);

  // After Show more, focus goes to the first entry that was added.
  useEffect(() => {
    if (firstNew.current === null || !items || items.length <= firstNew.current) return;
    list.current?.querySelectorAll('li')[firstNew.current]?.focus();
    firstNew.current = null;
  }, [items]);

  const filtered = filter.refusedOnly || filter.principalId !== null;
  const nothingYet = items?.length === 0 && !filtered;
  const agents = a.actors.filter((x) => x.kind === 'agent');
  const you = a.actors.find((x) => x.kind === 'you');

  return (
    <PageColumn>
      <PageHeader description="What you and your agents did, including changes that were refused." title="Activity" />

      {nothingYet ? null : (
        <div className="flex flex-wrap items-center gap-3">
          <SegmentedControl
            label="Show"
            onChange={(v) => a.setFilter({ refusedOnly: v === 'refused' })}
            options={[{ value: 'all', label: 'Everything' }, { value: 'refused', label: 'Refused' }]}
            value={filter.refusedOnly ? 'refused' : 'all'}
          />
          {agents.length > 0 ? (
            <label className="ml-auto flex min-w-0 flex-1 basis-32 items-center gap-2 text-sm text-muted-foreground sm:max-w-64">
              Who
              <select
                className={`${control} w-full min-w-0 flex-1 rounded-lg border border-input bg-card px-2.5 text-base text-foreground outline-none focus-visible:border-ring focus-visible:ring-3 focus-visible:ring-ring/50 md:text-sm`}
                onChange={(e) => a.setFilter({ principalId: e.target.value === '' ? null : Number(e.target.value) })}
                value={filter.principalId ?? ''}
              >
                <option value="">Everyone</option>
                {you ? <option value={you.principal_id}>You</option> : null}
                {agents.map((x) => <option key={x.principal_id} value={x.principal_id}>{x.name}</option>)}
              </select>
            </label>
          ) : null}
        </div>
      )}

      {/* Tells a screen reader that a filter, or Show more, has changed the list. */}
      <p className="sr-only" role="status">
        {items ? `Showing ${items.length} ${items.length === 1 ? 'entry' : 'entries'}.` : ''}
      </p>

      {items === null && !a.problem ? <Skeleton className="h-64 w-full rounded-xl" /> : null}
      {items?.length === 0 ? (
        <div className={panel}>
          <EmptyState icon={<Activity className="size-5" />}>
            {filtered ? 'Nothing matches.' : 'Nothing has happened yet. Add a todo, and it will appear here.'}
          </EmptyState>
        </div>
      ) : null}
      {items && items.length > 0 ? <div ref={list}><DataList groups={byDay(items, initials(principal))} label="Activity" /></div> : null}
      {a.problem ? <Notice kind="warning">{a.problem}</Notice> : null}
      {a.hasMore ? (
        <Button
          className={`${control} self-start px-4 data-disabled:opacity-60`}
          disabled={a.loadingMore}
          focusableWhenDisabled
          onClick={() => { firstNew.current = items?.length ?? null; void a.showMore(); }}
          variant="outline"
        >
          {a.loadingMore ? 'Loading…' : 'Show more'}
        </Button>
      ) : null}
    </PageColumn>
  );
}
