import { apiRequest } from './client';
import type { Rejection } from '../types/api';

// What a person and their agents did: one entry for each decision on a governed action, accepted or
// refused, newest first. The caller is the first actor, then every agent they own.

export interface Actor {
  principal_id: number;
  kind: 'you' | 'agent';
  name: string;
}

export interface ActivityEntry {
  decision_id: number;
  decided_at: string;
  actor: Actor;
  action_id: string;
  decision: 'accepted' | 'rejected';
  subject: { kind: 'todo' | 'agent' | 'api_key'; name: string | null };
  rejections: Pick<Rejection, 'rule_id' | 'message'>[];
}

export interface ActivityList {
  items: ActivityEntry[];
  hasMore: boolean;
  limit: number;
  next_before: number | null;
  actors: Actor[];
}

const PAGE_SIZE = 25;

// `principalId` is one actor, or null for everyone.
export function listActivity(principalId: number | null, before: number | null = null) {
  const p = new URLSearchParams({ limit: String(PAGE_SIZE) });
  if (principalId !== null) p.set('principal_id', String(principalId));
  if (before !== null) p.set('before', String(before));
  return apiRequest<ActivityList>(`/activity/?${p.toString()}`);
}
