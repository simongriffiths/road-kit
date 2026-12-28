import type { TodoActions } from '../../hooks/useTodos';
import { dateToDueAt } from '../../utils/dates';
import { panel } from '../road/styles';
import { TodoForm } from './TodoForm';

// The card for adding a todo, on Todos and in the welcome. A refusal is shown inside it.
export function AddTodo({ todos, onAdded }: {
  todos: TodoActions;
  onAdded?: (title: string) => void;
}) {
  const { notice } = todos;
  return (
    <section aria-label="Add a todo" className={`${panel} p-4 sm:p-5`}>
      <TodoForm
        idPrefix="add"
        notice={notice?.target === 'add' ? notice.text : undefined}
        onSubmit={async (d) => {
          const { accepted } = await todos.add({
            title: d.title,
            ...(d.notes ? { notes: d.notes } : {}),
            ...(d.date ? { due_at: dateToDueAt(d.date) } : {})
          });
          if (accepted) onAdded?.(d.title);
          return accepted;
        }}
      />
    </section>
  );
}
