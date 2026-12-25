import { apiRequest } from './client';
import type { GovernedOutcome } from '../types/api';
import type { PasskeyCreationOptions, PasskeyResponse } from '../utils/webauthn';

// The signed-in person's own passkeys (spec-patch-20). Each change carries a new Idempotency-Key,
// because a refusal is replayed for the key it was given.

export interface Passkey {
  passkey_id: number;
  name: string;
  created_at: string;
  last_used_at: string | null;
}

export const listPasskeys = () => apiRequest<{ passkeys: Passkey[] }>('/passkeys/');

export const newPasskeyChallenge = () =>
  apiRequest<PasskeyCreationOptions>('/passkeys/challenge/', { cache: 'no-store' });

export function addPasskey(passkey: PasskeyResponse, name: string) {
  return apiRequest<GovernedOutcome>('/passkeys/', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'Idempotency-Key': crypto.randomUUID() },
    body: JSON.stringify({ ...passkey, name })
  });
}

export function removePasskey(passkeyId: number) {
  return apiRequest<GovernedOutcome>(`/passkeys/${passkeyId}/`, {
    method: 'DELETE',
    headers: { 'Idempotency-Key': crypto.randomUUID() }
  });
}
