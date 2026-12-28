import { apiRequest } from './client';
import type { GovernedOutcome } from '../types/api';
import type { PasskeyCreationOptions, PasskeyRequestOptions, PasskeyResponse } from '../utils/webauthn';

// The signed-in person's own passkeys (spec-patch-20). Each change carries a new Idempotency-Key,
// because a refusal is replayed for the key it was given. Each change also carries a confirmation, which
// shows that the person is really there: an answer from one of their passkeys, or their password.

export interface Passkey {
  passkey_id: number;
  name: string;
  created_at: string;
  last_used_at: string | null;
}

// How the person can confirm that it is them. passkey is null when they have none.
export interface ConfirmOptions {
  passkey: (PasskeyRequestOptions & { credential_ids: string[] }) | null;
  password: boolean;
}

export type Confirmation = PasskeyResponse | { password: string };

export const listPasskeys = () => apiRequest<{ passkeys: Passkey[] }>('/passkeys/');

export const newPasskeyChallenge = () =>
  apiRequest<PasskeyCreationOptions>('/passkeys/challenge/', { cache: 'no-store' });

export const newConfirmOptions = () =>
  apiRequest<ConfirmOptions>('/passkeys/confirm/', { cache: 'no-store' });

export function addPasskey(passkey: PasskeyResponse, name: string, confirmation: Confirmation) {
  return apiRequest<GovernedOutcome>('/passkeys/', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'Idempotency-Key': crypto.randomUUID() },
    body: JSON.stringify({ ...passkey, name, confirmation })
  });
}

export function removePasskey(passkeyId: number, confirmation: Confirmation) {
  return apiRequest<GovernedOutcome>(`/passkeys/${passkeyId}/remove/`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'Idempotency-Key': crypto.randomUUID() },
    body: JSON.stringify({ confirmation })
  });
}
