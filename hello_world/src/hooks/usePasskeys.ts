import { useCallback, useEffect, useState } from 'react';

import { addPasskey, listPasskeys, newPasskeyChallenge, removePasskey } from '../api/passkeys';
import type { Passkey } from '../api/passkeys';
import { app } from '../config/app';
import { isApiError } from '../types/api';
import { refusalText } from '../utils/outcome';
import { createPasskey, deviceName, passkeyProblem } from '../utils/webauthn';
import type { Message } from '../utils/webauthn';

// The signed-in person's passkeys and what they can do with them (spec-patch-20).
export function usePasskeys() {
  const [passkeys, setPasskeys] = useState<Passkey[] | null>(null);
  const [message, setMessage] = useState<Message | null>(null);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    try {
      setPasskeys((await listPasskeys()).passkeys);
    } catch (e) {
      setMessage({
        kind: 'error',
        text: isApiError(e) && e.status === 403 ? 'You may not manage passkeys here.' : 'Could not load your passkeys.'
      });
    }
  }, []);

  useEffect(() => { void load(); }, [load]);

  async function act(work: () => Promise<Message>) {
    setBusy(true);
    setMessage(null);
    try {
      setMessage(await work());
      await load();
    } catch (e) {
      setMessage(passkeyProblem(e, 'create'));
    } finally {
      setBusy(false);
    }
  }

  const add = (name: string) => act(async () => {
    const passkey = await createPasskey(await newPasskeyChallenge(), app.name);
    const chosen = name.trim() || deviceName();
    const refusal = refusalText(await addPasskey(passkey, chosen));
    return refusal ? { kind: 'error', text: refusal } : { kind: 'info', text: `Added "${chosen}".` };
  });

  const remove = (p: Passkey) => act(async () => {
    const refusal = refusalText(await removePasskey(p.passkey_id));
    return refusal
      ? { kind: 'error', text: refusal }
      : { kind: 'info', text: `Removed "${p.name}". Your device may still offer it until you delete it there too.` };
  });

  return { passkeys, message, busy, add, remove };
}
