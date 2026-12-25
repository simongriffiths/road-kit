import { useCallback, useEffect, useState } from 'react';
import { useLocation } from 'react-router-dom';

import { setupChallenge, setupPasskey } from '../api/auth';
import { app } from '../config/app';
import { isApiError } from '../types/api';
import { setToken } from '../utils/auth';
import { createPasskey, deviceName, passkeyProblem } from '../utils/webauthn';
import type { Message, PasskeyCreationOptions } from '../utils/webauthn';

// A setup link (spec-patch-20). Its value is after the # in the address. Whoever has it can sign in as
// the person, so it is taken out of the address bar at once and kept only in this page's memory.

export type SetupState =
  | { step: 'none' }
  | { step: 'checking' }
  | { step: 'ready'; person: PasskeyCreationOptions['user'] }
  | { step: 'refused' }
  | { step: 'failed'; text: string };

const isRefusedLink = (e: unknown) => isApiError(e) && e.error === 'invalid_link';

export function useSetupLink() {
  const location = useLocation();
  const [link, setLink] = useState<string | null>(null);
  const [state, setState] = useState<SetupState>({ step: 'none' });
  const [message, setMessage] = useState<Message | null>(null);
  const [busy, setBusy] = useState(false);

  // Runs again when another link is opened in the same tab, which changes the address without a reload.
  useEffect(() => {
    const value = window.location.hash.slice(1);
    if (!value) return;
    window.history.replaceState(window.history.state, '', `${window.location.pathname}${window.location.search}`);
    setMessage(null);
    setLink(value);
  }, [location]);

  // Asks whom the link is for. This does not use up the link and creates nothing.
  const check = useCallback(async (value: string, current: () => boolean) => {
    setState({ step: 'checking' });
    try {
      const { user } = await setupChallenge(value);
      if (current()) setState({ step: 'ready', person: user });
    } catch (e) {
      if (!current()) return;
      setState(isRefusedLink(e)
        ? { step: 'refused' }
        : { step: 'failed', text: isApiError(e) && e.status === 403 ? e.message : 'Could not check the link. Check your connection and try again.' });
    }
  }, []);

  useEffect(() => {
    if (!link) return undefined;
    let current = true;
    void check(link, () => current);
    return () => { current = false; };
  }, [link, check]);

  // Creates the passkey and signs the person in, replacing any token this browser held. The challenge
  // is a new one, because the one from check() may have expired while the page was open.
  async function create(): Promise<boolean> {
    if (!link) return false;
    setBusy(true);
    setMessage(null);
    try {
      const passkey = await createPasskey(await setupChallenge(link), app.name);
      setToken((await setupPasskey(link, passkey, deviceName())).access_token);
      return true;
    } catch (e) {
      if (isRefusedLink(e)) setState({ step: 'refused' });
      else setMessage(passkeyProblem(e, 'create'));
      return false;
    } finally {
      setBusy(false);
    }
  }

  return { state, message, busy, create, retry: () => { if (link) void check(link, () => true); } };
}
