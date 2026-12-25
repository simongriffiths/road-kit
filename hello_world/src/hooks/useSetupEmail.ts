import { useState } from 'react';

import { requestSetupEmail } from '../api/auth';
import { isApiError } from '../types/api';

// Asking for a setup link by email (spec-patch-20 part 2). `sentTo` is only what the person typed:
// neither the API nor this app says whether an account has that address.
export function useSetupEmail() {
  const [busy, setBusy] = useState(false);
  const [sentTo, setSentTo] = useState<string | null>(null);
  const [refused, setRefused] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function send(email: string) {
    setBusy(true);
    setError(null);
    try {
      await requestSetupEmail(email);
      setSentTo(email);
    } catch (e) {
      const status = isApiError(e) ? e.status : 0;
      if (status === 403) setRefused(true);
      else setError(status === 400 ? 'Type your email address.' : 'The request did not go through. Check your connection and try again.');
    } finally {
      setBusy(false);
    }
  }

  return { busy, sentTo, refused, error, send, again: () => setSentTo(null) };
}
