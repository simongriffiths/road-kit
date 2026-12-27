import { useEffect, useState } from 'react';
import { ListChecks, Search } from 'lucide-react';
import { useLocation } from 'react-router-dom';

import { EmptyState } from '../components/road/EmptyState';
import { PageColumn } from '../components/road/PageColumn';
import { PageHeader } from '../components/road/PageHeader';
import { SegmentedControl } from '../components/road/SegmentedControl';
import { control } from '../components/road/styles';
import { AddTodo } from '../components/todos/AddTodo';
import { TodoList, TodoProblems } from '../components/todos/TodoList';
import type { TodoGroup } from '../components/todos/TodoList';
import { Button } from '../components/ui/button';
import { Input } from '../components/ui/input';
import { Skeleton } from '../components/ui/skeleton';
import { pageTitle } from '../config/app';
import { useTodos } from '../hooks/useTodos';
import type { DueBucket } from '../utils/dates';

// Todos (spec-patch-17, restyled by spec-patch-18 section 7.3). The client side of the governed todo
// surface that agents also use: a refusal is an answer shown to the person, a stale token keeps
// their edit, a create is replayed safely. The list, the read token and the actions live in useTodos.

const GROUPS: { bucket: DueBucket; label: string }[] = [
  { bucket: 'overdue', label: 'Overdue' },
  { bucket: 'today', label: 'Today' },
  { bucket: 'later', label: 'Later' },
  { bucket: 'none', label: 'No date' }
];

const SEARCH_DELAY_MS = 250;

export function TodosPage() {
  const t = useTodos();
  const { setQuery } = t;
  const location = useLocation();
  const [search, setSearch] = useState('');

  useEffect(() => { document.title = pageTitle('Todos'); }, []);

  // Home's Add todo link asks for the add box.
  useEffect(() => {
    if ((location.state as { addTodo?: boolean } | null)?.addTodo) document.getElementById('add-title')?.focus();
  }, [location]);

  // The database does the search. It is asked when the typing pauses.
  useEffect(() => {
    const timer = setTimeout(() => setQuery(search.trim()), SEARCH_DELAY_MS);
    return () => clearTimeout(timer);
  }, [search, setQuery]);

  const items = t.items ?? [];
  const kind = t.status === 'OPEN' ? 'open' : 'done';
  const groups: TodoGroup[] = t.status === 'DONE'
    ? [{ todos: items }]
    : GROUPS
      .map((g) => ({ label: g.label, todos: items.filter((x) => t.bucketOf(x) === g.bucket) }))
      .filter((g) => g.todos.length > 0);

  return (
    <PageColumn>
      <PageHeader title="Todos" />
      <TodoProblems shown={items} todos={t} />

      <AddTodo
        onAnswer={(_, answer) => {
          // Show the list the new todo is in.
          if (!answer.accepted) return;
          setSearch('');
          t.setTab('OPEN');
        }}
        todos={t}
      />

      <div className="flex flex-wrap items-center gap-3">
        <SegmentedControl
          label="Show"
          onChange={t.setTab}
          options={[{ value: 'OPEN', label: 'Open' }, { value: 'DONE', label: 'Done' }]}
          value={t.status}
        />
        <div className="relative ml-auto min-w-0 flex-1 basis-36 sm:max-w-72" role="search">
          <Search aria-hidden="true" className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
          <Input
            aria-label="Search titles"
            className={`${control} bg-card pl-9`}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Search titles"
            type="search"
            value={search}
          />
        </div>
      </div>

      {t.items ? (
        <TodoList
          empty={(
            <EmptyState icon={<ListChecks className="size-5" />}>
              {t.query ? `No ${kind} todos match "${t.query}".` : `No ${kind} todos.`}
            </EmptyState>
          )}
          groups={groups}
          label={t.status === 'OPEN' ? 'Open todos' : 'Done todos'}
          todos={t}
        />
      ) : null}
      {t.items === null && !t.readProblem ? <Skeleton className="h-48 w-full rounded-xl" /> : null}
      {t.hasMore ? <Button className={`${control} self-start px-4`} onClick={() => void t.showMore()} variant="outline">Show more</Button> : null}
    </PageColumn>
  );
}
