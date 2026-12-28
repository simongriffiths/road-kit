import { useCallback, useEffect, useState } from 'react';

import { addPasskey, newConfirmOptions, newPasskeyChallenge, removePasskey } from '../api/passkeys';
import type { Confirmation, ConfirmOptions, Passkey } from '../api/passkeys';
import { app } from '../config/app';
import { refusalText } from '../utils/outcome';
import { askForPasskey, createPasskey, deviceName, passkeyProblem } from '../utils/webauthn';
import type { Message, PasskeyResponse } from '../utils/webauthn';

export type PasskeyChange = { kind: 'add'; name: string } | { kind: 'remove'; passkey: Passkey };

// The steps to add or remove a passkey: the person confirms that it is them, and then the change is sent
// with that confirmation. Adding has a step in between, because Safari allows each passkey prompt only
// soon after a click of its own. onDone gets the message to show when the steps are over.
export function usePasskeyChange(change: PasskeyChange, onDone: (result: Message) => void) {
  const [options, setOptions] = useState<ConfirmOptions | null>(null);
  const [confirmation, setConfirmation] = useState<Confirmation | null>(null);
  // Kept if the confirmation is refused, so that the device does not have to make another.
  const [made, setMade] = useState<PasskeyResponse | null>(null);
  const [message, setMessage] = useState<Message | null>(null);
  const [busy, setBusy] = useState(false);

  // A challenge works once and expires, so each new attempt needs new options.
  const loadOptions = useCallback(async () => {
    try {
      setOptions(await newConfirmOptions());
    } catch (e) {
      setMessage(passkeyProblem(e, 'sign-in'));
    }
  }, []);

  useEffect(() => { void loadOptions(); }, [loadOptions]);

  async function attempt(step: 'create' | 'sign-in', work: () => Promise<void>) {
    setBusy(true);
    setMessage(null);
    try {
      await work();
    } catch (e) {
      setMessage(passkeyProblem(e, step));
      if (step === 'sign-in') await loadOptions();
    } finally {
      setBusy(false);
    }
  }

  async function send(proof: Confirmation, passkey: PasskeyResponse | null) {
    const name = change.kind === 'add' ? change.name.trim() || deviceName() : change.passkey.name;
    const outcome = change.kind === 'remove'
      ? await removePasskey(change.passkey.passkey_id, proof)
      : await addPasskey(passkey!, name, proof);
    const refusal = refusalText(outcome);
    if (outcome.decision === 'rejected' && outcome.rejections.some((r) => r.rule_id === 'CONFIRMATION_REFUSED')) {
      setConfirmation(null);
      setMessage({ kind: 'error', text: refusal! });
      await loadOptions();
    } else if (refusal) {
      onDone({ kind: 'error', text: refusal });
    } else {
      onDone({
        kind: 'info',
        text: change.kind === 'add'
          ? `Added "${name}".`
          : `Removed "${name}". Your device may still offer it until you delete it there too.`
      });
    }
  }

  async function use(proof: Confirmation) {
    if (change.kind === 'add' && !made) setConfirmation(proof);
    else await send(proof, made);
  }

  return {
    options,
    message,
    busy,
    // True when the person has confirmed and the device can now make the passkey.
    readyToCreate: confirmation !== null,
    confirmWithPasskey: () => attempt('sign-in', async () => use(await askForPasskey(options!.passkey!))),
    confirmWithPassword: (password: string) => attempt('sign-in', () => use({ password })),
    create: () => attempt('create', async () => {
      const passkey = made ?? await createPasskey(await newPasskeyChallenge(), app.name);
      setMade(passkey);
      await send(confirmation!, passkey);
    })
  };
}
