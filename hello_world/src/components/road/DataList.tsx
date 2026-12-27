import type { ReactNode } from 'react';

import { panel } from './styles';

export interface DataGroup {
  label?: string;
  // The number beside the label: the number of rows unless given, and none if null.
  count?: number | null;
  rows: ReactNode[];
}

// A list of rows, optionally in groups with a header each. Each row is a <li> made with DataRow, or
// by the caller.
export function DataList({ groups, label }: { groups: DataGroup[]; label: string }) {
  return (
    <div className={`overflow-hidden ${panel}`}>
      {groups.map((g, i) => (
        <section aria-label={g.label ? (g.count === null ? g.label : `${g.label}, ${g.rows.length}`) : label} className="border-b border-divider last:border-b-0" key={g.label ?? i}>
          {g.label ? (
            <div className="flex items-center gap-2 border-b border-divider bg-raised px-4 py-2 text-xs font-semibold text-ink-soft sm:px-5">
              <h2 className="m-0 flex-1 text-xs font-semibold">{g.label}</h2>
              {g.count === null ? null : <span className="font-medium text-muted-foreground">{g.count ?? g.rows.length}</span>}
            </div>
          ) : null}
          <ul className="m-0 list-none p-0">{g.rows}</ul>
        </section>
      ))}
    </div>
  );
}

// The badge is beside the text, and under it below 640 px, so that a phone does not squeeze the
// title. Actions that do not fit wrap under the text, and the page never scrolls sideways. `note` is
// a message about this row, shown below it.
export function DataRow({ testId, leading, title, secondary, badge, actions, note }: {
  testId?: string;
  leading?: ReactNode;
  title: ReactNode;
  secondary?: ReactNode;
  badge?: ReactNode;
  actions?: ReactNode;
  note?: ReactNode;
}) {
  return (
    <li className="flex flex-col gap-2 border-b border-divider px-4 py-2.5 last:border-b-0 hover:bg-hover sm:px-5" data-testid={testId}>
      <div className="flex flex-wrap items-center gap-x-2 gap-y-2 sm:min-h-10">
        {leading}
        <div className="flex min-w-0 flex-1 basis-32 flex-col items-start gap-x-3.5 gap-y-1.5 sm:flex-row sm:items-center">
          <div className="flex w-full min-w-0 flex-col gap-0.5 sm:flex-1">
            <span className="text-[15px] font-medium [overflow-wrap:anywhere]">{title}</span>
            {secondary ? <span className="text-[13px] text-muted-foreground [overflow-wrap:anywhere]">{secondary}</span> : null}
          </div>
          {badge}
        </div>
        {actions ? <div className="flex flex-wrap items-center gap-1.5">{actions}</div> : null}
      </div>
      {note}
    </li>
  );
}
