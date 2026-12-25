import { FormEvent, useEffect, useRef, useState } from 'react';
import { Link } from 'react-router-dom';

import { Notice } from '../components/road/Notice';
import { SignInFrame } from '../components/road/SignInFrame';
import { Button } from '../components/ui/button';
import { Input } from '../components/ui/input';
import { Label } from '../components/ui/label';
import { Skeleton } from '../components/ui/skeleton';
import { pageTitle } from '../config/app';
import { useSetupEmail } from '../hooks/useSetupEmail';
import { useSignInMethods } from '../hooks/useSignInMethods';

// Where a person asks for a setup link by email (spec-patch-20 section 2). Setting up and recovering
// an account are the same steps. It must never say or hint whether an account has the address.
export function SetupEmailPage() {
  const methods = useSignInMethods();
  const { busy, sentTo, refused, error, send, again } = useSetupEmail();
  const [email, setEmail] = useState('');
  const sentHeading = useRef<HTMLHeadingElement>(null);
  const asked = useRef(false);
  const title = sentTo === null ? 'Set up or recover your account' : 'Check your email';

  useEffect(() => { document.title = pageTitle(title); }, [title]);

  // The answer replaces the form, so focus moves to it and a screen reader reads it.
  useEffect(() => { if (sentTo !== null) sentHeading.current?.focus(); }, [sentTo]);

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    asked.current = true;
    void send(email.trim());
  }

  const available = Boolean(methods?.email && methods.passkey) && !refused;

  return (
    <SignInFrame>
      {sentTo !== null ? (
        <>
          <h2 className="m-0 text-2xl font-semibold tracking-tight outline-none" ref={sentHeading} tabIndex={-1}>{title}</h2>
          <p className="m-0 text-sm [overflow-wrap:anywhere]">If an account has the address <strong>{sentTo}</strong>, a link is on its way to it.</p>
          <p className="m-0 text-sm">The link lasts 1 hour and works once. Open it on the device you want to sign in with.</p>
          <p className="m-0 text-sm">If no email comes in a few minutes, check your spam folder, and check that the address above is right.</p>
          <Button className="h-10 text-sm" onClick={again} variant="outline">Try again</Button>
        </>
      ) : (
        <>
          <div>
            <h2 className="m-0 text-2xl font-semibold tracking-tight">{title}</h2>
            {available ? (
              <p className="mt-1.5 text-sm text-muted-foreground">
                Get a link by email, and use it to create a passkey. Do this for a new account, or if you have lost your passkey.
              </p>
            ) : null}
          </div>
          {methods === null ? <Skeleton className="h-24 w-full" /> : null}
          {methods !== null && !available ? (
            <Notice>This app cannot email you a link at the moment. Ask your administrator for a setup link.</Notice>
          ) : null}
          {available ? (
            <form className="flex flex-col gap-4" onSubmit={handleSubmit}>
              <div className="flex flex-col gap-1.5">
                <Label htmlFor="se-email">Email address</Label>
                <Input
                  autoComplete="email"
                  autoFocus={asked.current}
                  id="se-email"
                  name="email"
                  onChange={(e) => setEmail(e.target.value)}
                  required
                  type="email"
                  value={email}
                />
              </div>
              {error ? <Notice kind="error">{error}</Notice> : null}
              <Button className="h-10 text-sm" disabled={busy} type="submit">{busy ? 'Sending…' : 'Email me a link'}</Button>
            </form>
          ) : null}
        </>
      )}
      <p className="m-0 text-[13px] text-muted-foreground"><Link to="/login">Back to sign in</Link></p>
    </SignInFrame>
  );
}
