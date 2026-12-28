import { FormEvent, useEffect, useRef, useState } from 'react';
import type { RefObject } from 'react';
import { KeyRound } from 'lucide-react';
import { Link } from 'react-router-dom';

import { usePasskeyChange } from '../../hooks/usePasskeyChange';
import type { PasskeyChange } from '../../hooks/usePasskeyChange';
import { useSignInMethods } from '../../hooks/useSignInMethods';
import { passkeysSupported } from '../../utils/webauthn';
import type { Message } from '../../utils/webauthn';
import { Notice } from '../road/Notice';
import { control } from '../road/styles';
import { Button } from '../ui/button';
import { DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '../ui/dialog';
import { Input } from '../ui/input';
import { Label } from '../ui/label';
import { Skeleton } from '../ui/skeleton';

// What the dialog shows: confirm with a passkey or a password, and then, when adding, create the passkey.
export function PasskeyChangeSteps({ change, warning, cancel, onClose, onDone }: {
  change: PasskeyChange;
  warning: string;
  cancel: RefObject<HTMLButtonElement | null>;
  onClose: () => void;
  onDone: (result: Message) => void;
}) {
  const { options, message, busy, readyToCreate, confirmWithPasskey, confirmWithPassword, create } = usePasskeyChange(change, onDone);
  const methods = useSignInMethods();
  const [passwordChosen, setPasswordChosen] = useState(false);
  const [password, setPassword] = useState('');
  const passwordField = useRef<HTMLInputElement>(null);
  const createButton = useRef<HTMLButtonElement>(null);

  const canUsePasskey = Boolean(options?.passkey) && passkeysSupported();
  const canUsePassword = Boolean(options?.password);
  const withPassword = canUsePassword && (passwordChosen || !canUsePasskey);
  const removing = change.kind === 'remove';

  // Each step replaces the one before it, so focus moves to what comes next. A disabled button cannot
  // take focus, so the first of these waits until the button can be used.
  useEffect(() => { if (readyToCreate && !busy) createButton.current?.focus(); }, [readyToCreate, busy]);
  useEffect(() => {
    if (!readyToCreate) return undefined;
    // Back to the first step, when the confirmation was refused.
    return () => (passwordField.current ?? cancel.current)?.focus();
  }, [cancel, readyToCreate]);
  useEffect(() => { if (passwordChosen) passwordField.current?.focus(); }, [passwordChosen]);

  function handlePassword(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setPassword('');
    void confirmWithPassword(password);
  }

  const newLink = methods?.email
    ? <>You can <Link className="underline underline-offset-3" to="/setup/email">get a new setup link by email</Link>.</>
    : 'Ask your administrator for a new setup link.';

  return (
    <>
      <DialogHeader>
        <DialogTitle className="leading-snug font-semibold [overflow-wrap:anywhere]">
          {removing ? `Remove "${change.passkey.name}"?` : 'Add a passkey'}
        </DialogTitle>
        <DialogDescription>
          {removing ? warning : readyToCreate ? 'Your device will now ask you to create the passkey.' : 'First, confirm that it is you.'}
        </DialogDescription>
      </DialogHeader>

      {message ? <Notice kind={message.kind}>{message.text}</Notice> : null}
      {options === null && !message ? <Skeleton className="h-10 w-full" /> : null}

      {options && !readyToCreate ? (
        <>
          {removing && (canUsePasskey || withPassword) ? <p className="m-0">To remove it, confirm that it is you.</p> : null}
          {withPassword ? (
            <form className="flex flex-col gap-1.5" id="confirm-password" onSubmit={handlePassword}>
              <Label htmlFor="cp-pass">Your password</Label>
              <Input autoComplete="current-password" className={control} id="cp-pass" maxLength={255} onChange={(e) => setPassword(e.target.value)} ref={passwordField} required type="password" value={password} />
            </form>
          ) : null}
          {canUsePasskey && canUsePassword ? (
            <Button className="justify-self-start px-0" disabled={busy} onClick={() => setPasswordChosen(!passwordChosen)} variant="link">
              {passwordChosen ? 'Use a passkey instead' : 'Use your password instead'}
            </Button>
          ) : null}
          {canUsePasskey && !canUsePassword ? (
            <p className="m-0 text-muted-foreground">If you no longer have any of your passkeys, you need a new setup link. {newLink}</p>
          ) : null}
          {!canUsePasskey && !canUsePassword ? (
            <Notice>
              {options.passkey
                ? 'This browser does not support passkeys. To confirm that it is you, use another browser.'
                : <>To add a passkey, you need a new setup link. {newLink}</>}
            </Notice>
          ) : null}
        </>
      ) : null}

      <DialogFooter>
        <Button className={`${control} px-4`} onClick={onClose} ref={cancel} variant="outline">Cancel</Button>
        {readyToCreate ? (
          <Button className={`${control} px-4`} disabled={busy} onClick={() => void create()} ref={createButton}>Create passkey</Button>
        ) : withPassword ? (
          <Button className={`${control} px-4`} disabled={busy} form="confirm-password" type="submit" variant={removing ? 'destructive' : 'default'}>
            {removing ? 'Confirm and remove' : 'Confirm'}
          </Button>
        ) : canUsePasskey ? (
          <Button className={`${control} px-4`} disabled={busy} onClick={() => void confirmWithPasskey()} variant={removing ? 'destructive' : 'default'}>
            <KeyRound /> {removing ? 'Confirm and remove' : 'Confirm with a passkey'}
          </Button>
        ) : null}
      </DialogFooter>
    </>
  );
}
