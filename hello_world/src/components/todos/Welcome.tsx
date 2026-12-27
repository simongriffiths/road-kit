import { useState } from 'react';
import type { ReactNode } from 'react';
import { Check } from 'lucide-react';

import { app } from '../../config/app';
import type { TodoActions } from '../../hooks/useTodos';
import { BrandPanel } from '../road/BrandPanel';
import { ButtonLink } from '../road/ButtonLink';
import { panel } from '../road/styles';
import { AddTodo } from './AddTodo';
import { TodoList, TodoProblems } from './TodoList';

function Step({ number, done, title, children, action }: {
  number: number;
  done?: boolean;
  title: string;
  children: ReactNode;
  action?: ReactNode;
}) {
  return (
    <li className="flex flex-wrap items-center gap-x-4 gap-y-3 border-b border-divider px-4 py-4 last:border-b-0 sm:px-5">
      <span className={`flex size-8 shrink-0 items-center justify-center rounded-full text-sm font-semibold ${done ? 'bg-primary text-primary-foreground' : 'bg-primary-soft'}`}>
        {done ? <><Check aria-hidden="true" className="size-4" strokeWidth={3} /><span className="sr-only">Done</span></> : number}
      </span>
      <div className="min-w-0 flex-1 basis-44">
        <h2 className="m-0 text-base font-semibold">{title}</h2>
        <p className="m-0 mt-0.5 text-sm text-muted-foreground [overflow-wrap:anywhere]">{children}</p>
      </div>
      {action}
    </li>
  );
}

// Home for a person with no todos and no agents: three things to try, with the add box and the list
// they fill. The steps tick as the person does them.
export function Welcome({ todos, agentsOn }: { todos: TodoActions; agentsOn: boolean }) {
  const [added, setAdded] = useState<string | null>(null);
  const [refused, setRefused] = useState(false);
  const items = todos.items ?? [];

  return (
    <>
      <BrandPanel
        description="One list for you and the agents you approve, with the same rules for both."
        title={`Welcome to ${app.name}`}
      />
      <TodoProblems shown={items} todos={todos} />
      <ol className={`m-0 list-none p-0 ${panel}`}>
        <Step done={added !== null} number={1} title="Add your first todo">
          {added === null ? 'Type a title and choose Add.' : `Added: ${added}`}
        </Step>
        <Step done={refused} number={2} title="Add the same title again">The app refuses it and tells you why.</Step>
        {agentsOn ? (
          <Step
            action={<ButtonLink to="/agents" variant="outline">Create an agent</ButtonLink>}
            number={3}
            title="Create an agent"
          >
            Give it a key, and it can use your list under the same rules.
          </Step>
        ) : null}
      </ol>
      <AddTodo
        onAnswer={(title, answer) => {
          if (answer.accepted) setAdded((was) => was ?? title);
          if (answer.rules.includes('TITLE_TAKEN')) setRefused(true);
        }}
        todos={todos}
      />
      <TodoList groups={[{ todos: items }]} label="Your todos" todos={todos} />
    </>
  );
}
