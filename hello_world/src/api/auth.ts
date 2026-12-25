import type { ApiError, LoginResponse } from '../types/api';
import type { PasskeyCreationOptions, PasskeyRequestOptions, PasskeyResponse } from '../utils/webauthn';
import { getAuthBaseUrl } from '../config/runtime';

// The public sign-in routes, /jwt-auth/. They do not go through apiRequest: a 401 here means that the
// sign-in was refused, and no token is sent even if this browser holds one.

export interface SignInMethods {
  password: boolean;
  passkey: boolean;
  email: boolean;
}

function buildError(status: number, error: string, message: string): ApiError {
  return { status, error, message };
}

async function authRequest<T>(path: string, options: RequestInit): Promise<T> {
  const response = await fetch(`${getAuthBaseUrl()}/jwt-auth/${path}`, { cache: 'no-store', ...options });

  const payload = await response.json().catch(() => null);

  if (!response.ok) {
    throw buildError(
      response.status,
      typeof payload?.error === 'string' ? payload.error : 'HTTP_ERROR',
      typeof payload?.error_description === 'string'
        ? payload.error_description
        : `Request failed with status ${response.status}`
    );
  }

  return payload as T;
}

const post = <T>(path: string, body: unknown) =>
  authRequest<T>(path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  });

export function loginRequest(username: string, password: string) {
  return post<LoginResponse>('login', { username, password });
}

// Which ways of signing in are on (spec-patch-20). Gives up after 5 seconds.
export function getSignInMethods() {
  return authRequest<SignInMethods>('methods', { signal: AbortSignal.timeout(5000) });
}

export const passkeyChallenge = () => post<PasskeyRequestOptions>('passkey/challenge', {});

export const passkeyLogin = (passkey: PasskeyResponse) => post<LoginResponse>('passkey/login', passkey);

// Asking for the challenge does not use up the link. Adding the passkey does.
export const setupChallenge = (link: string) => post<PasskeyCreationOptions>('setup/challenge', { link });

export const setupPasskey = (link: string, passkey: PasskeyResponse, name: string) =>
  post<LoginResponse>('setup/passkey', { ...passkey, link, name });

// The answer is the same whether or not an account has the address.
export const requestSetupEmail = (email: string) => post<{ message: string }>('setup/email', { email });
