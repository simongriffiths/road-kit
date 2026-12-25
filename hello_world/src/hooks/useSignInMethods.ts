import { useEffect, useState } from 'react';

import { getSignInMethods } from '../api/auth';
import type { SignInMethods } from '../api/auth';

// Which ways of signing in are on (spec-patch-20). Null until the answer comes. If there is none,
// only the password is offered, as it was before passkeys.
export function useSignInMethods(): SignInMethods | null {
  const [methods, setMethods] = useState<SignInMethods | null>(null);

  useEffect(() => {
    getSignInMethods().then(setMethods).catch(() => setMethods({ password: true, passkey: false, email: false }));
  }, []);

  return methods;
}
