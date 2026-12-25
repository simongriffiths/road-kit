import { FormEvent, useEffect, useState } from 'react';
import { KeyRound } from 'lucide-react';
import { Link, Navigate, useLocation, useNavigate } from 'react-router-dom';

import { loginRequest, passkeyChallenge, passkeyLogin } from '../api/auth';
import { Notice } from '../components/road/Notice';
import { SignInFrame } from '../components/road/SignInFrame';
import { Button } from '../components/ui/button';
import { Input } from '../components/ui/input';
import { Label } from '../components/ui/label';
import { Skeleton } from '../components/ui/skeleton';
import { pageTitle } from '../config/app';
import { useSignInMethods } from '../hooks/useSignInMethods';
import { isApiError } from '../types/api';
import type { LoginResponse } from '../types/api';
import { getToken, setToken } from '../utils/auth';
import { askForPasskey, passkeyProblem, passkeysSupported } from '../utils/webauthn';
import type { Message } from '../utils/webauthn';

// Sign in (spec-patch-18 section 7.1, spec-patch-20). Shows the ways of signing in that the API says
// are on. The scaffold is the only profile this build signs in with.
export function LoginPage() {
  const location = useLocation();
  const navigate = useNavigate();
  const methods = useSignInMethods();
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [submitting, setSubmitting] = useState<'password' | 'passkey' | null>(null);
  const [message, setMessage] = useState<Message | null>(null);

  useEffect(() => { document.title = pageTitle('Sign in'); }, []);

  if (getToken()) {
    return <Navigate replace to="/" />;
  }

  const from = typeof location.state?.from === 'string' ? location.state.from : '/';

  async function signIn(
    way: 'password' | 'passkey',
    work: () => Promise<LoginResponse>,
    problem: (error: unknown) => Message
  ) {
    setSubmitting(way);
    setMessage(null);
    try {
      setToken((await work()).access_token);
      navigate(from, { replace: true });
    } catch (error) {
      setMessage(problem(error));
    } finally {
      setSubmitting(null);
    }
  }

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    void signIn('password', () => loginRequest(username, password), (error) => ({
      kind: 'error', text: isApiError(error) ? error.message : 'Sign in failed unexpectedly.'
    }));
  }

  function handlePasskey() {
    void signIn(
      'passkey',
      async () => passkeyLogin(await askForPasskey(await passkeyChallenge())),
      (error) => passkeyProblem(error, 'sign-in')
    );
  }

  return (
    <SignInFrame>
      <div>
        <h2 className="m-0 text-2xl font-semibold tracking-tight">Sign in</h2>
        <p className="mt-1.5 text-sm text-muted-foreground">Use the account your administrator gave you.</p>
      </div>
      {message ? <Notice kind={message.kind}>{message.text}</Notice> : null}
      {methods === null ? <Skeleton className="h-10 w-full" /> : null}

      {methods?.passkey ? (
        <div className="flex flex-col gap-2.5">
          {passkeysSupported() ? (
            <Button className="h-10 text-sm" disabled={submitting !== null} onClick={handlePasskey}>
              <KeyRound /> {submitting === 'passkey' ? 'Waiting for your passkey…' : 'Sign in with a passkey'}
            </Button>
          ) : (
            <Notice>
              This browser does not support passkeys. Use another browser{methods.password ? ', or sign in with your password' : ''}.
            </Notice>
          )}
          <p className="m-0 text-[13px] text-muted-foreground">
            {methods.email
              ? <Link to="/setup/email">Set up or recover your account</Link>
              : 'If you have no passkey, or have lost it, ask your administrator for a setup link.'}
          </p>
        </div>
      ) : null}

      {methods?.passkey && methods.password ? (
        <div className="flex items-center gap-3 text-xs text-muted-foreground">
          <span className="h-px flex-1 bg-border" />or use a password<span className="h-px flex-1 bg-border" />
        </div>
      ) : null}

      {methods?.password ? (
        <form className="flex flex-col gap-4" onSubmit={handleSubmit}>
          <div className="flex flex-col gap-1.5">
            <Label htmlFor="si-user">User name</Label>
            <Input autoComplete="username" id="si-user" name="username" onChange={(e) => setUsername(e.target.value)} required value={username} />
          </div>
          <div className="flex flex-col gap-1.5">
            <Label htmlFor="si-pass">Password</Label>
            <Input autoComplete="current-password" id="si-pass" name="password" onChange={(e) => setPassword(e.target.value)} required type="password" value={password} />
          </div>
          <Button className="h-10 text-sm" disabled={submitting !== null} type="submit" variant={methods.passkey ? 'outline' : 'default'}>
            {submitting === 'password' ? 'Signing in…' : 'Sign in'}
          </Button>
        </form>
      ) : null}

      {methods && !methods.passkey && !methods.password ? (
        <Notice kind="warning">No way of signing in is switched on. Tell your administrator.</Notice>
      ) : null}

      <span className="self-start rounded-full border border-dashed border-border-strong px-2.5 py-1 text-xs text-muted-foreground">
        Development sign-in
      </span>
    </SignInFrame>
  );
}
