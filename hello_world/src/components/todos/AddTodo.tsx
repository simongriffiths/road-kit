import type { Settled, TodoActions } from '../../hooks/useTodos';
import { dateToDueAt } from '../../utils/dates';
import { panel } from '../road/styles';
import { TodoForm } from './TodoForm';

// The card for adding a todo, on Todos and in the welcome. A refusal is shown inside it.
export function AddTodo({ todos, onAnswer }: {
  todos: TodoActions;
  onAnswer?: (title: string, answer: Settled) => void;
}) {
  const { notice } = todos;
  return (
    <section aria-label="Add a todo" className={`${panel} p-4 sm:p-5`}>
      <TodoForm
        idPrefix="add"
        notice={notice?.target === 'add' ? notice.text : undefined}
        onSubmit={async (d) => {
          const answer = await todos.add({
            title: d.title,
            ...(d.notes ? { notes: d.notes } : {}),
            ...(d.date ? { due_at: dateToDueAt(d.date) } : {})
          });
          onAnswer?.(d.title, answer);
          return answer.accepted;
        }}
      />
    </section>
  );
}
