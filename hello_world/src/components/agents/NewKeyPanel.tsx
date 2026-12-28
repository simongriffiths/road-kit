import type { ReactNode } from 'react';
import { useEffect, useRef } from 'react';

import { app } from '../../config/app';
import { getOrdsBaseUrl } from '../../config/runtime';
import { Notice } from '../road/Notice';
import { panel } from '../road/styles';
import { Button } from '../ui/button';
import { CopyBlock } from './CopyBlock';

export interface NewKey {
  keyId: number;
  keyName: string;
  secret: string;
  agentId: number;
  agentName: string;
  // What `whoami` prints for this agent.
  agentSubject: string;
}

function Step({ number, title, children }: { number: number; title: string; children: ReactNode }) {
  return (
    <li className="flex flex-col gap-2">
      <h3 className="m-0 text-sm font-semibold">{number}. {title}</h3>
      {children}
    </li>
  );
}

// How to connect an agent with the key that was just made (spec-patch-15 section 4.6). The key is
// held in the page's state only, and is gone when the panel closes.
export function NewKeyPanel({ made, onDone }: { made: NewKey; onDone: () => void }) {
  const section = useRef<HTMLElement>(null);

  useEffect(() => {
    section.current?.focus({ preventScroll: true });
    section.current?.scrollIntoView({ block: 'start' });
  }, []);

  return (
    <section
      aria-labelledby="new-key-title"
      className={`flex scroll-mt-4 flex-col gap-5 p-4 outline-none focus-visible:ring-3 focus-visible:ring-ring/50 sm:p-5 ${panel}`}
      data-testid="new-key"
      ref={section}
      tabIndex={-1}
    >
      <div className="flex flex-col gap-1.5">
        <h2 className="m-0 text-base font-semibold [overflow-wrap:anywhere]" id="new-key-title">Connect {made.agentName} with the key "{made.keyName}"</h2>
        <p className="m-0 text-sm text-muted-foreground">
          You need a terminal on the computer where the agent runs. It must have Node.js and a copy of {app.cli.folder}.{' '}
          <a className="font-medium text-primary underline underline-offset-4" href={app.cli.setupUrl} rel="noreferrer" target="_blank">
            How to set this up<span className="sr-only"> (opens in a new tab)</span>
          </a>
        </p>
      </div>
      <ol className="m-0 flex list-none flex-col gap-5 p-0">
        <Step number={1} title={`In the ${app.cli.folder} folder, run this command`}>
          <CopyBlock label="Copy command" name="Copy command to sign in" value={`${app.cli.command} login --url ${getOrdsBaseUrl()}`} />
        </Step>
        <Step number={2} title="Paste this key when it asks">
          <CopyBlock label="Copy key" name="Copy key" testId="new-key-value" value={made.secret} />
          <Notice kind="warning" quiet>This key is shown only once. Copy it before you close this panel.</Notice>
        </Step>
        <Step number={3} title="Check that it worked">
          <CopyBlock label="Copy command" name="Copy command to check" value={`${app.cli.command} whoami`} />
          <p className="m-0 text-sm text-muted-foreground [overflow-wrap:anywhere]">It should show {made.agentSubject}, which is the ID of {made.agentName}.</p>
        </Step>
      </ol>
      <Button className="h-11 self-start px-4 sm:h-9" onClick={onDone}>Done</Button>
    </section>
  );
}
