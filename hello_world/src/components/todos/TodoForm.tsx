import { FormEvent, useRef, useState } from 'react';

import { control } from '../road/styles';
import { Notice } from '../road/Notice';
import { Button } from '../ui/button';
import { Input } from '../ui/input';
import { Label } from '../ui/label';
import { Textarea } from '../ui/textarea';

// The fields of a todo, shared by the add form and the row's edit form (spec-patch-17 3.2, 3.3).
// It keeps what the person typed until the owner of the form says it was accepted, so a refusal or
// a stale token never loses their text. The answer to it is shown under the fields.

export interface TodoDraft {
  title: string;
  notes: string;
  date: string;
}

const EMPTY: TodoDraft = { title: '', notes: '', date: '' };

interface TodoFormProps {
  idPrefix: string;
  // The todo to edit. Without it the form adds one: it starts as a title box, and clears itself
  // when the todo is accepted.
  editing?: TodoDraft;
  notice?: string;
  // Resolves true when the change was accepted.
  onSubmit: (draft: TodoDraft) => Promise<boolean>;
  onCancel?: () => void;
}

export function TodoForm({ idPrefix, editing, notice, onSubmit, onCancel }: TodoFormProps) {
  const [draft, setDraft] = useState<TodoDraft>(editing ?? EMPTY);
  const [more, setMore] = useState(Boolean(editing));
  const [busy, setBusy] = useState(false);
  const title = useRef<HTMLInputElement>(null);

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    setBusy(true);
    const accepted = await onSubmit({ ...draft, title: draft.title.trim() });
    setBusy(false);
    if (accepted && !editing) {
      setDraft(EMPTY);
      setMore(false);
      title.current?.focus();
    }
  }

  const submit = (
    <Button className={`${control} px-4 data-disabled:opacity-60`} disabled={busy} focusableWhenDisabled type="submit">
      {editing ? (busy ? 'Saving…' : 'Save') : (busy ? 'Adding…' : 'Add')}
    </Button>
  );

  return (
    <form className="flex flex-col gap-3" onSubmit={(e) => void handleSubmit(e)}>
      <div className="flex flex-col gap-1.5">
        <Label className={editing ? undefined : 'sr-only'} htmlFor={`${idPrefix}-title`}>{editing ? 'Title' : 'New todo'}</Label>
        <div className="flex gap-2.5">
          <Input
            autoFocus={Boolean(editing)}
            className={control}
            id={`${idPrefix}-title`}
            maxLength={200}
            onChange={(e) => setDraft({ ...draft, title: e.target.value })}
            placeholder={editing ? undefined : 'Add a todo'}
            ref={title}
            required
            value={draft.title}
          />
          {editing ? null : submit}
        </div>
      </div>
      {more ? (
        <div className="flex flex-wrap gap-3">
          <div className="flex min-w-48 flex-[3_1_16rem] flex-col gap-1.5">
            <Label htmlFor={`${idPrefix}-notes`}>Notes (optional)</Label>
            <Textarea
              autoFocus={!editing}
              id={`${idPrefix}-notes`}
              maxLength={4000}
              onChange={(e) => setDraft({ ...draft, notes: e.target.value })}
              rows={2}
              value={draft.notes}
            />
          </div>
          <div className="flex flex-[1_1_10rem] flex-col gap-1.5">
            <Label htmlFor={`${idPrefix}-due`}>Due date (optional)</Label>
            <Input
              className={control}
              id={`${idPrefix}-due`}
              onChange={(e) => setDraft({ ...draft, date: e.target.value })}
              type="date"
              value={draft.date}
            />
          </div>
        </div>
      ) : (
        <Button className="-my-1 h-11 self-start px-2.5 text-primary sm:h-8" onClick={() => setMore(true)} type="button" variant="ghost">
          Add notes or a date
        </Button>
      )}
      {notice ? <Notice kind="warning">{notice}</Notice> : null}
      {editing ? (
        <div className="flex gap-2">
          {submit}
          <Button className={`${control} px-4`} onClick={onCancel} type="button" variant="ghost">Cancel</Button>
        </div>
      ) : null}
    </form>
  );
}
