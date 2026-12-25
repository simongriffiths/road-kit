import { useEffect } from 'react';
import { KeyRound } from 'lucide-react';
import { Link, useNavigate } from 'react-router-dom';

import { Notice } from '../components/road/Notice';
import { SignInFrame } from '../components/road/SignInFrame';
import { Button } from '../components/ui/button';
import { Skeleton } from '../components/ui/skeleton';
import { pageTitle } from '../config/app';
import { useSetupLink } from '../hooks/useSetupLink';
import { useSignInMethods } from '../hooks/useSignInMethods';
import { passkeysSupported } from '../utils/webauthn';

// Where a setup link opens (spec-patch-20 section 2). It is outside the signed-in area, and works
// whether or not this browser is already signed in. Nothing is created until the button is pressed.
export function SetupPage() {
  const navigate = useNavigate();
  const { state, message, busy, create, retry } = useSetupLink();
  const methods = useSignInMethods();

  useEffect(() => { document.title = pageTitle('Set up your passkey'); }, []);

  async function handleCreate() {
    if (await create()) navigate('/', { replace: true });
  }

  const canEmail = Boolean(methods?.email && methods.passkey);
  const person = state.step === 'ready' ? state.person : null;

  return (
    <SignInFrame>
      <div>
        <h2 className="m-0 text-2xl font-semibold tracking-tight">Set up your passkey</h2>
        <p className="mt-1.5 text-sm text-muted-foreground">
          A passkey signs you in with your face, your fingerprint or your device's PIN. There is no password to remember.
        </p>
      </div>

      {state.step === 'none' ? (
        <Notice>
          {canEmail
            ? <>Open your setup link again. If you do not have one, <Link to="/setup/email">get a link by email</Link>.</>
            : 'Open the setup link that your administrator gave you. If you do not have one, ask them for it.'}
        </Notice>
      ) : null}
      {state.step === 'checking' ? <Skeleton className="h-24 w-full" /> : null}
      {state.step === 'refused' ? (
        <Notice kind="error">
          This link has expired or has already been used.{' '}
          {canEmail ? <Link to="/setup/email">Get a new link by email</Link> : 'Ask your administrator for a new one'}.
        </Notice>
      ) : null}
      {state.step === 'failed' ? (
        <>
          <Notice kind="error">{state.text}</Notice>
          <Button className="h-10 text-sm" onClick={retry} variant="outline">Try again</Button>
        </>
      ) : null}

      {person ? (
        <>
          <div className="rounded-xl border border-border bg-card px-4 py-3">
            <div className="text-xs text-muted-foreground">This link is for</div>
            <div className="text-sm font-semibold [overflow-wrap:anywhere]">{person.display_name}</div>
            {person.name !== person.display_name ? (
              <div className="text-[13px] text-muted-foreground [overflow-wrap:anywhere]">{person.name}</div>
            ) : null}
          </div>
          {message ? <Notice kind={message.kind}>{message.text}</Notice> : null}
          {passkeysSupported() ? (
            <Button className="h-10 text-sm" disabled={busy} onClick={() => void handleCreate()}>
              <KeyRound /> {busy ? 'Waiting for your device…' : 'Create a passkey'}
            </Button>
          ) : (
            <Notice>This browser does not support passkeys. Open the link in another browser.</Notice>
          )}
        </>
      ) : null}

      <p className="m-0 text-[13px] text-muted-foreground">
        If you already have a passkey, <Link to="/login">sign in</Link>.
      </p>
    </SignInFrame>
  );
}
