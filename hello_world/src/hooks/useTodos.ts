import { useCallback, useEffect, useRef, useState } from 'react';
import { toast } from 'sonner';

import {
  PAGE_SIZE, completeTodo, createTodo, deleteTodo, listTodos, newKey, reopenTodo, reviseTodo
} from '../api/todos';
import type { Todo, TodoFields, TodoStatus } from '../api/todos';
import { isApiError } from '../types/api';
import type { GovernedOutcome } from '../types/api';
import { dueBucket } from '../utils/dates';
import type { DueBucket } from '../utils/dates';
import { isAccepted, isStale, refusalText } from '../utils/outcome';

// The todo list, its read token, paging, tab and search, and the actions (spec-patch-17 3.1 to 3.5).
// Every answer goes through settle(), the one place that reads it. Home and Todos both use this hook.

export interface Settled {
  accepted: boolean;
  // The rules that refused the action.
  rules: string[];
  // From an accepted completion or reopening: a token for the todo as the action left it.
  readToken?: string;
}

// The answer to an action, shown beside what it concerns: the add form, or the todo with this id.
// `stale` is set when the todo had changed after it was read.
export interface TodoNotice {
  target: 'add' | number;
  text: string;
  stale: boolean;
}

export type TodoActions = ReturnType<typeof useTodos>;

const STALE_NOTICE =
  'Someone changed this todo while you were looking. The list now shows the change. If you were editing, '
  + 'your edit is still in the form; save it again if it is still right.';

function errorNotice(e: unknown): string {
  if (isApiError(e)) {
    if (e.status === 403) return 'You are not allowed to do that.';
    if (e.status === 400) return e.message;
  }
  return 'Something went wrong. Nothing was changed by this page; try again.';
}

export function useTodos(pageSize = PAGE_SIZE) {
  const [status, setTabState] = useState<TodoStatus>('OPEN');
  const [query, setQuery] = useState('');
  // Null until the first answer for this tab. It stays null if that read fails.
  const [items, setItems] = useState<Todo[] | null>(null);
  const [readToken, setReadToken] = useState('');
  const [hasMore, setHasMore] = useState(false);
  const [notice, setNotice] = useState<TodoNotice | null>(null);
  const [readProblem, setReadProblem] = useState<string | null>(null);
  const [createKey, setCreateKey] = useState(newKey());
  const loaded = useRef(0);
  const latest = useRef(0);

  // Fetches the first page, or every page seen so far when `keep` is set, so an action does not
  // send the person back to the top of a long list.
  const load = useCallback(async (keep = false) => {
    const ticket = ++latest.current;
    const want = keep ? Math.max(loaded.current, pageSize) : pageSize;
    try {
      const r = await listTodos(status, query, 0, pageSize);
      let all = r.items;
      let more = r.hasMore;
      while (all.length < want && more) {
        const next = await listTodos(status, query, all.length, pageSize);
        all = all.concat(next.items);
        more = next.hasMore;
      }
      if (ticket !== latest.current) return;
      loaded.current = all.length;
      setItems(all);
      setReadToken(r.read_token);
      setHasMore(more);
      setReadProblem(null);
    } catch (e) {
      if (ticket !== latest.current) return;
      setReadProblem(isApiError(e) && e.status === 403 ? 'You are not allowed to see todos.' : 'Could not read your todos.');
    }
  }, [status, query, pageSize]);

  // An action can finish, or be undone, after the tab or the search has changed. It then reloads
  // the list that is on screen.
  const loadShown = useRef(load);
  useEffect(() => {
    loadShown.current = load;
    void load();
  }, [load]);

  const showMore = useCallback(async () => {
    const ticket = latest.current;
    try {
      const r = await listTodos(status, query, loaded.current, pageSize);
      if (ticket !== latest.current) return;
      loaded.current += r.items.length;
      setItems((was) => (was ?? []).concat(r.items));
      setHasMore(r.hasMore);
    } catch {
      if (ticket === latest.current) setReadProblem('Could not read more todos.');
    }
  }, [status, query, pageSize]);

  async function settle(target: TodoNotice['target'], work: () => Promise<GovernedOutcome>): Promise<Settled> {
    try {
      const o = await work();
      if (isAccepted(o)) {
        setNotice(null);
        await loadShown.current(true);
        return { accepted: true, rules: [], readToken: (o.result as { read_token?: string }).read_token };
      }
      const stale = isStale(o);
      setNotice({ target, stale, text: stale ? STALE_NOTICE : refusalText(o) ?? '' });
      await loadShown.current(true);
      return { accepted: false, rules: o.rejections.map((r) => r.rule_id) };
    } catch (e) {
      setNotice({ target, stale: false, text: errorNotice(e) });
      return { accepted: false, rules: [] };
    }
  }

  // The toast that offers to take back the last completion or reopening. Undo sends the token that
  // came with that action's answer. The list's own token is no use to a toast: the one it was made
  // with is stale once the action is done, and a later one would hide a change made since.
  const undoToast = useRef<string | number | null>(null);
  const onScreen = useRef(true);
  const dropUndo = () => { if (undoToast.current !== null) toast.dismiss(undoToast.current); };
  useEffect(() => {
    onScreen.current = true;
    return () => {
      onScreen.current = false;
      dropUndo();
    };
  }, []);

  function offerUndo(text: string, undo: () => Promise<unknown>) {
    if (!onScreen.current) return;
    dropUndo();
    undoToast.current = toast(text, {
      action: { label: 'Undo', onClick: () => void undo() },
      classNames: { actionButton: 'h-11! px-4! sm:h-8! sm:px-3!' },
      duration: 8000
    });
  }

  const add = async (fields: { title: string; notes?: string; due_at?: string }) => {
    const s = await settle('add', () => createTodo(fields, createKey));
    if (s.accepted) setCreateKey(newKey());
    return s;
  };

  const complete = async (id: number) => {
    const s = await settle(id, () => completeTodo(id, readToken));
    const token = s.readToken;
    if (token) offerUndo('Marked as done.', () => settle(id, () => reopenTodo(id, token)));
    return s;
  };

  const reopen = async (id: number) => {
    const s = await settle(id, () => reopenTodo(id, readToken));
    const token = s.readToken;
    if (token) offerUndo('Reopened.', () => settle(id, () => completeTodo(id, token)));
    return s;
  };

  const revise = (id: number, changes: Partial<TodoFields>) => settle(id, () => reviseTodo(id, readToken, changes));
  const remove = (id: number) => settle(id, () => deleteTodo(id, readToken));

  // A todo keeps its place in the list while it is edited. Without this, a due date changed by
  // someone else would move it to another group, and the form and its text would be lost.
  const [held, setHeld] = useState<Record<number, DueBucket>>({});
  const bucketOf = (todo: Todo): DueBucket => held[todo.todo_id] ?? dueBucket(todo.due_at);
  const isHeld = (todo: Todo) => todo.todo_id in held;
  const hold = (todo: Todo) => {
    const id = todo.todo_id;
    setHeld((was) => ({ ...was, [id]: dueBucket(todo.due_at) }));
    return () => setHeld(({ [id]: _, ...rest }) => rest);
  };

  const clearNotice = () => setNotice(null);
  const setTab = (s: TodoStatus) => {
    if (s === status) return;
    setNotice(null);
    setReadProblem(null);
    setItems(null);
    setTabState(s);
  };

  return {
    status, query, items, hasMore, notice, readProblem,
    setTab, setQuery, showMore, clearNotice, bucketOf, isHeld, hold,
    add, revise, complete, reopen, remove
  };
}
