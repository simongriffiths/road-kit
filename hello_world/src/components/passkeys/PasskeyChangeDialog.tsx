import { useRef } from 'react';

import type { PasskeyChange } from '../../hooks/usePasskeyChange';
import type { Message } from '../../utils/webauthn';
import { Dialog, DialogContent } from '../ui/dialog';
import { PasskeyChangeSteps } from './PasskeyChangeSteps';

// Open while there is a change to make. The steps start again each time it opens.
export function PasskeyChangeDialog({ change, warning, onClose, onDone }: {
  change: PasskeyChange | null;
  warning: string;
  onClose: () => void;
  onDone: (result: Message) => void;
}) {
  const cancel = useRef<HTMLButtonElement>(null);
  // The last change stays on screen while the dialog fades out.
  const last = useRef(change);
  if (change) last.current = change;

  return (
    <Dialog onOpenChange={(open) => { if (!open) onClose(); }} open={change !== null}>
      <DialogContent initialFocus={cancel} showCloseButton={false}>
        {last.current ? (
          <PasskeyChangeSteps cancel={cancel} change={last.current} onClose={onClose} onDone={onDone} warning={warning} />
        ) : null}
      </DialogContent>
    </Dialog>
  );
}
