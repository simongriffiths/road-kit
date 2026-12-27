import { useEffect, useRef } from 'react';
import type { ReactNode } from 'react';

import type { Todo } from '../../api/todos';
import type { TodoActions } from '../../hooks/useTodos';
import { DataList } from '../road/DataList';
import { Notice } from '../road/Notice';
import { panel } from '../road/styles';
import { TodoRow } from './TodoRow';

export interface TodoGroup {
  label?: string;
  todos: Todo[];
}

const STALE_AND_GONE =
  'Someone changed this todo while you were looking, so your change was not made. It is no longer in this list.';

// What a page says at its top: a list that could not be read, and the answer about a todo whose row
// is not on the page. Every other answer is shown beside the add form or in the row it concerns.
export function TodoProblems({ todos, shown }: { todos: TodoActions; shown: Todo[] }) {
  const { notice, readProblem } = todos;
  const rowGone = notice && notice.target !== 'add' && !shown.some((t) => t.todo_id === notice.target);
  return (
    <>
      {readProblem ? <Notice kind="warning">{readProblem}</Notice> : null}
      {rowGone ? <Notice kind="warning">{notice.stale ? STALE_AND_GONE : notice.text}</Notice> : null}
    </>
  );
}

// Rows of todos in one card, or `empty` when there are none.
export function TodoList({ todos, groups, label, empty }: {
  todos: TodoActions;
  groups: TodoGroup[];
  label: string;
  empty?: ReactNode;
}) {
  const box = useRef<HTMLDivElement>(null);
  const acted = useRef<{ id: number; next?: number } | null>(null);
  const ids = groups.flatMap((g) => g.todos.map((t) => t.todo_id));

  // A todo that is completed, reopened or deleted leaves the list, and the browser then drops the
  // focus that was in its row. This moves it to the next todo, or to the list when there is none. A
  // todo that moves to another group keeps the focus.
  const order = groups.map((g) => `${g.label}:${g.todos.map((t) => t.todo_id).join()}`).join();
  useEffect(() => {
    const last = acted.current;
    acted.current = null;
    if (!last || document.activeElement !== document.body) return;
    const id = ids.includes(last.id) ? last.id : last.next;
    const target = box.current?.querySelector<HTMLElement>(`[data-testid="todo-${id}"] [role="checkbox"]`);
    (target ?? box.current)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [order]);

  function act<T>(id: number, work: () => T): T {
    const at = ids.indexOf(id);
    acted.current = { id, next: ids[at + 1] ?? ids[at - 1] };
    return work();
  }

  const row = (todo: Todo) => {
    const id = todo.todo_id;
    return (
      <TodoRow
        key={id}
        notice={todos.notice?.target === id ? todos.notice.text : undefined}
        onCancelEdit={todos.clearNotice}
        onEdit={() => todos.hold(todo)}
        onRemove={() => act(id, () => todos.remove(id))}
        onRevise={(changes) => act(id, () => todos.revise(id, changes))}
        onToggle={() => act(id, () => (todo.status === 'DONE' ? todos.reopen(id) : todos.complete(id)))}
        todo={todo}
      />
    );
  };

  return (
    <div className="rounded-xl outline-none focus-visible:ring-3 focus-visible:ring-ring/50" ref={box} tabIndex={-1}>
      {ids.length > 0
        ? <DataList groups={groups.map((g) => ({ label: g.label, rows: g.todos.map(row) }))} label={label} />
        : empty ? <div className={panel}>{empty}</div> : null}
    </div>
  );
}
