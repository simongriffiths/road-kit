import { useEffect, useState } from 'react';
import { Check, Copy } from 'lucide-react';

import { Button } from '../ui/button';

const SHOWN_MS = 2000;

// A value to copy, with its button. The result is shown here and announced, and never goes through
// a toast, because the value may be a key. `name` is the button's accessible name: it starts with
// `label`, and tells this button from the others in the panel.
export function CopyBlock({ value, label, name, testId }: { value: string; label: string; name: string; testId?: string }) {
  const [result, setResult] = useState<'copied' | 'failed' | null>(null);

  useEffect(() => {
    if (result !== 'copied') return;
    const timer = window.setTimeout(() => setResult(null), SHOWN_MS);
    return () => window.clearTimeout(timer);
  }, [result]);

  async function copy() {
    setResult(null);
    try {
      await navigator.clipboard.writeText(value);
      setResult('copied');
    } catch {
      setResult('failed');
    }
  }

  return (
    <div className="flex flex-col gap-2">
      <div className="flex flex-col items-start gap-2 sm:flex-row sm:items-center">
        <code className="block w-full min-w-0 flex-1 rounded-md border border-divider bg-muted px-3 py-2 font-mono text-xs text-foreground [overflow-wrap:anywhere]" data-testid={testId}>{value}</code>
        <Button aria-label={name} className="h-11 min-w-38 sm:h-8" onClick={() => void copy()} variant="outline">
          {result === 'copied' ? <><Check /> Copied</> : <><Copy /> {label}</>}
        </Button>
      </div>
      <span className="sr-only" role="status">{result === 'copied' ? 'Copied' : ''}</span>
      {result === 'failed' ? <p className="m-0 text-sm text-error-fg" role="alert">Could not copy. Select the text and copy it yourself.</p> : null}
    </div>
  );
}
