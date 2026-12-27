import type { ReactNode } from 'react';

// The content of a page that is one list or form: 800 px at most, so that a row's text and its
// buttons stay close together on a wide screen.
export function PageColumn({ children }: { children: ReactNode }) {
  return <div className="flex w-full max-w-[50rem] flex-col gap-6">{children}</div>;
}
