'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useId, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { Button, FieldLabel, InlineError, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { labelKeys } from '@/lib/labels';
import { useBitwindowdClient } from '@/lib/rpc';

/** Asks for the note of a transaction and the wallet password, then saves the note. */
export function TransactionNoteDialog({
  txid,
  note,
  walletId,
  onClose,
}: {
  txid: string;
  note: string;
  walletId: string;
  onClose: () => void;
}) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const fieldId = useId();
  const walletPassword = useWalletPassword(useId());
  const [value, setValue] = useState(note);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async () => {
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      await bitwindowd.setTransactionNote({ txid, note: value, walletId }, options);
      await queryClient.invalidateQueries({ queryKey: labelKeys.notes(walletId) });
      onClose();
    } catch (err) {
      setError(`Failed to save the note: ${errorText(err)}`);
      setBusy(false);
    }
  };

  return (
    <Dialog
      title={note ? 'Edit Note' : 'Add Note'}
      subtitle={`${note ? 'Update the' : 'Set a'} note and click Save when you're done`}
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[400px]"
    >
      <div>
        <FieldLabel htmlFor={fieldId}>Note</FieldLabel>
        <TextInput id={fieldId} autoFocus value={value} onChange={(e) => setValue(e.target.value)} />
      </div>
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} className="w-full">
        Save
      </Button>
    </Dialog>
  );
}
