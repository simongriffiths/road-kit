// Due dates are dates, not times (spec-patch-17 7.7). The page sends local midnight with the
// browser's offset and shows the date only.

const pad = (n: number) => String(n).padStart(2, '0');

export function dateToDueAt(date: string): string {
  const [y, m, d] = date.split('-').map(Number);
  const local = new Date(y, m - 1, d);
  const offset = -local.getTimezoneOffset();
  const sign = offset < 0 ? '-' : '+';
  const abs = Math.abs(offset);
  return `${date}T00:00:00${sign}${pad(Math.floor(abs / 60))}:${pad(abs % 60)}`;
}

export function dueAtToDate(dueAt: string | null): string {
  if (!dueAt) return '';
  const d = new Date(dueAt);
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

// Where a due date falls against today, in the browser's time zone (spec-patch-18 section 7.3).
export type DueBucket = 'overdue' | 'today' | 'later' | 'none';

export function dueBucket(dueAt: string | null, now = new Date()): DueBucket {
  if (!dueAt) return 'none';
  const due = dueAtToDate(dueAt);
  const today = dueAtToDate(now.toISOString());
  if (due < today) return 'overdue';
  return due === today ? 'today' : 'later';
}

// The two ways the app writes a date, in the browser's locale: "25 Dec", and "25 Dec, 14:05" for a
// moment. The year is added when it is not this year.
const dayParts = (d: Date): Intl.DateTimeFormatOptions => ({
  day: 'numeric',
  month: 'short',
  ...(d.getFullYear() === new Date().getFullYear() ? {} : { year: 'numeric' })
});

export function showShortDate(value: string | Date): string {
  const d = new Date(value);
  return d.toLocaleDateString(undefined, dayParts(d));
}

export function showTime(value: string | Date): string {
  return new Date(value).toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
}

// A heading for a day: "Today", "Yesterday" or "Friday 25 December".
export function showDay(value: string | Date, now = new Date()): string {
  const d = new Date(value);
  const yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
  if (d.toDateString() === now.toDateString()) return 'Today';
  if (d.toDateString() === yesterday.toDateString()) return 'Yesterday';
  return d.toLocaleDateString(undefined, { weekday: 'long', ...dayParts(d), month: 'long' });
}

export function showDateTime(value: string | Date): string {
  const d = new Date(value);
  return d.toLocaleString(undefined, { ...dayParts(d), hour: '2-digit', minute: '2-digit' });
}
