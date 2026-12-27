import { useRef } from 'react';
import type { RefObject } from 'react';

import { Button } from '../ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '../ui/dialog';
import { control } from './styles';

export interface ConfirmRequest {
  title: string;
  text: string;
  confirmLabel: string;
  onConfirm: () => void;
}

// Asks before an action that cannot be undone. It is open while there is a request. Cancel has the
// focus when it opens. Closing it returns focus to `returnFocusTo`, or to where focus was.
export function ConfirmDialog({ request, onClose, returnFocusTo }: {
  request: ConfirmRequest | null;
  onClose: () => void;
  returnFocusTo?: RefObject<HTMLElement | null>;
}) {
  const cancel = useRef<HTMLButtonElement>(null);
  // The last request stays on screen while the dialog fades out.
  const last = useRef(request);
  if (request) last.current = request;
  const shown = last.current;

  return (
    <Dialog onOpenChange={(open) => { if (!open) onClose(); }} open={request !== null}>
      <DialogContent finalFocus={returnFocusTo} initialFocus={cancel} showCloseButton={false}>
        <DialogHeader>
          <DialogTitle className="leading-snug font-semibold [overflow-wrap:anywhere]">{shown?.title}</DialogTitle>
          <DialogDescription>{shown?.text}</DialogDescription>
        </DialogHeader>
        <DialogFooter>
          <Button className={`${control} px-4`} onClick={onClose} ref={cancel} variant="outline">Cancel</Button>
          <Button className={`${control} px-4`} onClick={() => { onClose(); shown?.onConfirm(); }} variant="destructive">{shown?.confirmLabel}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
