import { FormEvent, useEffect, useState } from 'react';
import { KeyRound } from 'lucide-react';

import type { Passkey } from '../api/passkeys';
import { ConfirmDialog } from '../components/road/ConfirmDialog';
import type { ConfirmRequest } from '../components/road/ConfirmDialog';
import { DataList, DataRow } from '../components/road/DataList';
import { EmptyState } from '../components/road/EmptyState';
import { Notice } from '../components/road/Notice';
import { PageColumn } from '../components/road/PageColumn';
import { PageHeader } from '../components/road/PageHeader';
import { control, panel } from '../components/road/styles';
import { Button } from '../components/ui/button';
import { Input } from '../components/ui/input';
import { Skeleton } from '../components/ui/skeleton';
import { pageTitle } from '../config/app';
import { usePasskeys } from '../hooks/usePasskeys';
import { useSignInMethods } from '../hooks/useSignInMethods';
import { showDateTime, showShortDate } from '../utils/dates';
import { deviceName, passkeysSupported } from '../utils/webauthn';

// My passkeys (spec-patch-20 section 2): the signed-in person's own passkeys, to add and remove.

export function PasskeysPage() {
  const { passkeys, message, busy, add, remove } = usePasskeys();
  const methods = useSignInMethods();
  const [name, setName] = useState(deviceName);
  const [confirming, setConfirming] = useState<ConfirmRequest | null>(null);

  useEffect(() => { document.title = pageTitle('My passkeys'); }, []);

  function handleAdd(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    void add(name);
  }

  function handleRemove(p: Passkey) {
    const link = methods?.email ? 'a new setup link' : 'a new setup link from your administrator';
    const wayBack = methods?.password === false
      ? `To sign in again, you will need ${link}.`
      : `To sign in again, you will need your password, or ${link}.`;
    const last = passkeys?.length === 1 ? ` It is your only passkey. ${wayBack}` : '';
    setConfirming({
      title: `Remove "${p.name}"?`,
      text: `You will not be able to sign in with it.${last}`,
      confirmLabel: 'Remove',
      onConfirm: () => void remove(p)
    });
  }

  return (
    <PageColumn>
      <PageHeader
        description="A passkey signs you in with your face, your fingerprint or your device's PIN. If you lose a device, remove its passkey here."
        title="My passkeys"
      />

      {message ? <Notice kind={message.kind}>{message.text}</Notice> : null}

      {passkeysSupported() ? (
        <form className={`flex flex-wrap items-end gap-3 p-4 sm:p-5 ${panel}`} onSubmit={handleAdd}>
          <label className="flex min-w-56 flex-1 flex-col gap-1.5 text-sm font-medium">
            Name for a new passkey
            <Input className={control} maxLength={80} onChange={(e) => setName(e.target.value)} placeholder={deviceName()} value={name} />
          </label>
          <Button className={`${control} px-4`} disabled={busy} type="submit">Add a passkey</Button>
        </form>
      ) : <Notice>This browser does not support passkeys. To add one, use another browser.</Notice>}

      {passkeys === null && !message ? <Skeleton className="h-32 w-full rounded-xl" /> : null}
      {passkeys?.length === 0 ? (
        <div className={panel}><EmptyState icon={<KeyRound className="size-5" />}>You have no passkeys.</EmptyState></div>
      ) : null}
      {passkeys && passkeys.length > 0 ? (
        <DataList
          groups={[{
            rows: passkeys.map((p) => (
              <DataRow
                actions={<Button aria-label={`Remove ${p.name}`} disabled={busy} onClick={() => handleRemove(p)} size="sm" variant="outline">Remove</Button>}
                key={p.passkey_id}
                secondary={`Added ${showShortDate(p.created_at)}. ${p.last_used_at ? `Last used ${showDateTime(p.last_used_at)}.` : 'Not used to sign in yet.'}`}
                testId={`passkey-${p.passkey_id}`}
                title={p.name}
              />
            ))
          }]}
          label="My passkeys"
        />
      ) : null}
      <ConfirmDialog onClose={() => setConfirming(null)} request={confirming} />
    </PageColumn>
  );
}
