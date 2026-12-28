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

// Home for a person with no todos and no agents: two things to do, with the add box and the list
// they fill. The steps tick as the person does them.
export function Welcome({ todos, agentsOn }: { todos: TodoActions; agentsOn: boolean }) {
  const [added, setAdded] = useState<string | null>(null);
  const items = todos.items ?? [];

  return (
    <>
      <BrandPanel
        description="Keep track of what needs doing, and let your agents help."
        title={`Welcome to ${app.name}`}
      />
      <TodoProblems shown={items} todos={todos} />
      <ol className={`m-0 list-none p-0 ${panel}`}>
        <Step done={added !== null} number={1} title="Add your first todo">
          {added === null ? 'Type a title and choose Add.' : `Added: ${added}`}
        </Step>
        {agentsOn ? (
          <Step
            action={<ButtonLink to="/agents" variant="outline">Create an agent</ButtonLink>}
            number={2}
            title="Create an agent"
          >
            An agent, such as Claude Code, can add and complete todos on your list.
          </Step>
        ) : null}
      </ol>
      <AddTodo onAdded={(title) => setAdded((was) => was ?? title)} todos={todos} />
      <TodoList groups={[{ todos: items }]} label="Your todos" todos={todos} />
    </>
  );
}
