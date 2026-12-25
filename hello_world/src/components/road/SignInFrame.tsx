import type { ReactNode } from 'react';
import { Check } from 'lucide-react';

import { app } from '../../config/app';
import { AppMark } from './AppMark';

// The frame of the pages outside the app shell, sign-in and setup (spec-patch-18 section 7.1): an app
// panel on the left and the page's own content on the right, stacked below 768 px. `brief` leaves
// only the app's name in the panel when stacked, so that a phone shows the content without scrolling.
export function SignInFrame({ children, brief = false }: { children: ReactNode; brief?: boolean }) {
  return (
    <main className="flex min-h-screen flex-col bg-background text-foreground md:flex-row">
      <section className={`flex flex-col gap-10 bg-primary-strong px-8 text-primary-foreground md:w-1/2 md:px-14 md:py-12 ${brief ? 'py-6' : 'py-10'}`}>
        <AppMark inverted />
        <div className={`max-w-md flex-1 flex-col justify-center gap-4 ${brief ? 'hidden md:flex' : 'flex'}`}>
          <h1 className="m-0 text-balance text-4xl font-semibold leading-tight tracking-tight">{app.description}</h1>
          <ul className="m-0 mt-2 flex list-none flex-col gap-3 p-0 text-sm leading-relaxed">
            {app.points.map((p) => (
              <li className="flex items-start gap-3" key={p}>
                <Check aria-hidden="true" className="mt-0.5 size-4 shrink-0" />
                <span>{p}</span>
              </li>
            ))}
          </ul>
        </div>
        <p className={`m-0 text-xs opacity-80 ${brief ? 'hidden md:block' : ''}`}>Built on road-kit: React, ORDS and PL/SQL on Oracle Autonomous Database.</p>
      </section>

      <section className="flex flex-1 items-center justify-center px-6 py-10">
        <div className="flex w-full max-w-sm flex-col gap-4">{children}</div>
      </section>
    </main>
  );
}
