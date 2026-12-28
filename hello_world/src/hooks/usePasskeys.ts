import { useCallback, useEffect, useState } from 'react';

import { listPasskeys } from '../api/passkeys';
import type { Passkey } from '../api/passkeys';
import { isApiError } from '../types/api';
import type { Message } from '../utils/webauthn';

// The signed-in person's passkeys (spec-patch-20). usePasskeyChange adds and removes them.
export function usePasskeys() {
  const [passkeys, setPasskeys] = useState<Passkey[] | null>(null);
  const [message, setMessage] = useState<Message | null>(null);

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

  // Shows what a change did, and reads the list again.
  const refresh = useCallback((result: Message) => {
    setMessage(result);
    void load();
  }, [load]);

  return { passkeys, message, refresh };
}
