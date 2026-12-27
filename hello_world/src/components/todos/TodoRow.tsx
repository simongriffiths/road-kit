import { useEffect, useRef, useState } from 'react';
import { Ellipsis, Pencil, Trash2 } from 'lucide-react';

import type { Todo, TodoFields } from '../../api/todos';
import type { Settled } from '../../hooks/useTodos';
import { dateToDueAt, dueAtToDate, dueBucket, showShortDate } from '../../utils/dates';
import { ConfirmDialog } from '../road/ConfirmDialog';
import { DataRow } from '../road/DataList';
import { Notice } from '../road/Notice';
import { StatusBadge } from '../road/StatusBadge';
import { Button } from '../ui/button';
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from '../ui/dropdown-menu';
import { TodoForm } from './TodoForm';
import type { TodoDraft } from './TodoForm';
import { TodoTick } from './TodoTick';

// One todo: a circle to complete or reopen it, its title, first line of notes, due date and menu, or
// its edit form (spec-patch-17 3.1, 3.3, 3.4). The form stays open after a stale-token answer, with
// the person's text in it. The answer to an action on this todo is shown in its row.

interface TodoRowProps {
  todo: Todo;
  notice?: string;
  onToggle: () => Promise<Settled>;
  onRemove: () => Promise<Settled>;
  onRevise: (changes: Partial<TodoFields>) => Promise<Settled>;
  onCancelEdit: () => void;
  // Called when an edit begins. It returns what to call when the edit ends.
  onEdit: () => () => void;
}

function DueBadge({ todo }: { todo: Todo }) {
  if (todo.status === 'DONE' || !todo.due_at) return null;
  const bucket = dueBucket(todo.due_at);
  if (bucket === 'overdue') return <StatusBadge kind="error">Overdue, {showShortDate(todo.due_at)}</StatusBadge>;
  if (bucket === 'today') return <StatusBadge kind="info">Today</StatusBadge>;
  return <StatusBadge>{showShortDate(todo.due_at)}</StatusBadge>;
}

export function TodoRow({ todo, notice, onToggle, onRemove, onRevise, onCancelEdit, onEdit }: TodoRowProps) {
  // The values the edit started from. A save sends only what the person changed from them, so it
  // does not put back an old value over someone else's change.
  const [editing, setEditing] = useState<TodoDraft | null>(null);
  const [toggling, setToggling] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const menu = useRef<HTMLButtonElement>(null);
  const wasEditing = useRef(false);
  const done = todo.status === 'DONE';

  const isEditing = editing !== null;
  useEffect(() => (
    isEditing ? onEdit() : undefined
    // eslint-disable-next-line react-hooks/exhaustive-deps
  ), [isEditing]);

  useEffect(() => {
    if (wasEditing.current && !editing) menu.current?.focus();
    wasEditing.current = editing !== null;
  }, [editing]);

  async function toggle() {
    if (toggling) return;
    setToggling(true);
    await onToggle();
    setToggling(false);
  }

  async function save(from: TodoDraft, draft: TodoDraft) {
    const changes: Partial<TodoFields> = {};
    if (draft.title !== from.title) changes.title = draft.title;
    if (draft.notes !== from.notes) changes.notes = draft.notes === '' ? null : draft.notes;
    if (draft.date !== from.date) changes.due_at = draft.date === '' ? null : dateToDueAt(draft.date);
    if (Object.keys(changes).length === 0) {
      cancel();
      return true;
    }
    const s = await onRevise(changes);
    if (s.accepted) setEditing(null);
    return s.accepted;
  }

  function cancel() {
    setEditing(null);
    onCancelEdit();
  }

  if (editing) {
    return (
      <li className="border-b border-divider px-4 py-4 last:border-b-0 sm:px-5" data-testid={`todo-${todo.todo_id}`}>
        <TodoForm
          editing={editing}
          idPrefix={`edit-${todo.todo_id}`}
          notice={notice}
          onCancel={cancel}
          onSubmit={(draft) => save(editing, draft)}
        />
      </li>
    );
  }

  return (
    <DataRow
      actions={(
        <>
          <DropdownMenu>
            <DropdownMenuTrigger
              aria-label={`Edit or delete ${todo.title}`}
              ref={menu}
              render={<Button className="-mr-2 size-11 sm:size-9" size="icon" variant="ghost" />}
            >
              <Ellipsis aria-hidden="true" />
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="w-40">
              <DropdownMenuItem
                className="min-h-11 sm:min-h-9"
                onClick={() => setEditing({ title: todo.title, notes: todo.notes ?? '', date: dueAtToDate(todo.due_at) })}
              >
                <Pencil /> Edit
              </DropdownMenuItem>
              <DropdownMenuItem className="min-h-11 sm:min-h-9" onClick={() => setConfirming(true)} variant="destructive">
                <Trash2 /> Delete
              </DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
          <ConfirmDialog
            onClose={() => setConfirming(false)}
            request={confirming ? {
              title: `Delete "${todo.title}"?`,
              text: 'You cannot undo this.',
              confirmLabel: 'Delete',
              onConfirm: () => void onRemove()
            } : null}
            returnFocusTo={menu}
          />
        </>
      )}
      badge={<DueBadge todo={todo} />}
      leading={<TodoTick checked={done !== toggling} onPress={() => void toggle()} title={todo.title} />}
      note={notice ? <Notice kind="warning">{notice}</Notice> : undefined}
      secondary={todo.notes ? todo.notes.split('\n')[0] : undefined}
      testId={`todo-${todo.todo_id}`}
      title={done ? <span className="text-muted-foreground line-through">{todo.title}</span> : todo.title}
    />
  );
}
