import { useEffect } from 'react';
import { Bot, CircleCheck, Plus } from 'lucide-react';
import { Link } from 'react-router-dom';

import { BrandPanel, onBrandPanel } from '../components/road/BrandPanel';
import { ButtonLink } from '../components/road/ButtonLink';
import { EmptyState } from '../components/road/EmptyState';
import { panel } from '../components/road/styles';
import { TodoList, TodoProblems } from '../components/todos/TodoList';
import { Welcome } from '../components/todos/Welcome';
import { Skeleton } from '../components/ui/skeleton';
import { pageTitle } from '../config/app';
import { HOME_LIMIT, useHomeSummary } from '../hooks/useHomeSummary';
import type { HomeAgents } from '../hooks/useHomeSummary';
import { showDateTime } from '../utils/dates';

// Home (spec-patch-18 section 7.2): what needs doing today, and the agents. Counts come from one
// read of up to 100 open todos, and the page says so when there are more. A person who has never
// used the app sees the welcome.

function greeting(now = new Date()): string {
  const h = now.getHours();
  return h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
}

const todosAre = (n: number) => (n === 1 ? '1 todo is' : `${n} todos are`);

function dueSummary(today: number, overdue: number): string {
  if (today === 0 && overdue === 0) return 'Nothing is due today.';
  if (overdue === 0) return `${todosAre(today)} due today.`;
  if (today === 0) return `${todosAre(overdue)} overdue.`;
  return `${todosAre(today)} due today and ${overdue} ${overdue === 1 ? 'is' : 'are'} overdue.`;
}

function Count({ label, value, alert }: { label: string; value: string; alert?: boolean }) {
  return (
    <div className={`flex min-w-0 flex-col-reverse justify-end rounded-lg px-3 py-2.5 sm:px-4 sm:py-3 ${alert ? 'bg-error-bg text-error-fg' : 'bg-primary-foreground/10 dark:bg-card'}`}>
      <dt className="text-[13px]">{label}</dt>
      <dd className="m-0 text-2xl font-semibold tracking-tight sm:text-3xl">{value}</dd>
    </div>
  );
}

function AgentsCard({ agents }: { agents: Exclude<HomeAgents, 'off'> }) {
  const active = agents === 'reading' ? [] : agents.filter((a) => a.status === 'ACTIVE');
  return (
    <section className={`flex min-w-0 flex-[1_1_18rem] flex-col gap-3 p-4 sm:p-5 ${panel}`}>
      <h2 className="m-0 text-base font-semibold">Agents</h2>
      {agents === 'reading' ? <Skeleton className="h-16 w-full" /> : null}
      {agents !== 'reading' && active.length === 0 ? (
        <>
          <p className="m-0 text-sm text-muted-foreground">You have no agents yet. An agent can use your list with its own key.</p>
          <ButtonLink className="self-start" to="/agents" variant="outline">Create an agent</ButtonLink>
        </>
      ) : null}
      {active.map((a) => {
        const used = (a.keys ?? []).map((k) => k.last_used_at).filter((d) => d !== null).sort().pop();
        return (
          <div className="flex items-start gap-3" key={a.agent_id}>
            <span aria-hidden="true" className="flex size-8 shrink-0 items-center justify-center rounded-lg bg-secondary"><Bot className="size-4" /></span>
            <span className="flex min-w-0 flex-col">
              <span className="text-sm font-medium [overflow-wrap:anywhere]">{a.display_name}</span>
              <span className="text-[13px] text-muted-foreground">{used ? `Key last used ${showDateTime(used)}` : 'Not used yet'}</span>
            </span>
          </div>
        );
      })}
      {active.length > 0 ? <Link className="text-sm font-medium" to="/agents">Manage agents</Link> : null}
    </section>
  );
}

export function HomePage() {
  const { todos, agents, firstVisit, counts, dueList } = useHomeSummary();
  useEffect(() => { document.title = pageTitle(); }, []);

  // Nothing is said until it is known which of the two pages this is. For a person with todos that
  // takes only the read of their todos.
  if (firstVisit === null) {
    return (
      <>
        <h1 className="sr-only">Home</h1>
        <Skeleton className="h-64 w-full rounded-xl" />
        <Skeleton className="h-40 w-full rounded-xl" />
      </>
    );
  }
  if (firstVisit) return <Welcome agentsOn={agents !== 'off'} todos={todos} />;

  const failed = counts === null && todos.readProblem !== null;
  const waiting = failed ? '–' : '…';

  return (
    <>
      <BrandPanel
        action={<ButtonLink className={onBrandPanel} state={{ addTodo: true }} to="/todos"><Plus /> Add todo</ButtonLink>}
        description={counts ? dueSummary(counts.today, counts.overdue) : failed ? undefined : 'Reading your todos…'}
        eyebrow={new Date().toLocaleDateString(undefined, { weekday: 'long', day: 'numeric', month: 'long' })}
        title={greeting()}
      >
        <div>
          <dl className="m-0 grid grid-cols-3 gap-2 sm:gap-3">
            <Count label="Open" value={counts ? (todos.hasMore ? `${HOME_LIMIT}+` : String(counts.open)) : waiting} />
            <Count label="Due today" value={counts ? String(counts.today) : waiting} />
            <Count alert={Boolean(counts?.overdue)} label="Overdue" value={counts ? String(counts.overdue) : waiting} />
          </dl>
          {todos.hasMore ? <p className="m-0 mt-2.5 text-[13px]">Due today and overdue are counted from your latest {HOME_LIMIT} open todos.</p> : null}
        </div>
      </BrandPanel>

      <TodoProblems shown={dueList} todos={todos} />

      <div className="flex flex-wrap items-start gap-6">
        {failed ? null : (
          <div className="min-w-0 flex-[999_1_28rem]">
            <div className="mb-3 flex items-center gap-3">
              <h2 className="m-0 flex-1 text-base font-semibold">Due now</h2>
              <Link className="text-sm font-medium" to="/todos">All todos</Link>
            </div>
            {counts ? (
              <TodoList
                empty={<EmptyState icon={<CircleCheck className="size-5" />}>Nothing is due today or overdue.</EmptyState>}
                groups={[{ todos: dueList }]}
                label="Due now"
                todos={todos}
              />
            ) : <Skeleton className="h-40 w-full rounded-xl" />}
          </div>
        )}
        {agents === 'off' ? null : <AgentsCard agents={agents} />}
      </div>
    </>
  );
}
