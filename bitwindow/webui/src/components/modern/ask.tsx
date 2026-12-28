'use client';

import { type ReactNode, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Panel } from '@/components/modern/page';
import { Button, FormError } from '@/components/modern/parts';

/** A panel that asks the user to confirm an action, then runs it. A throw shows its message above the button. */
export function ConfirmPanel({
  title,
  text,
  action,
  destructive = false,
  enabled = true,
  onConfirm,
  onClose,
  onDone,
  children,
}: {
  title: string;
  text?: string;
  action: string;
  destructive?: boolean;
  /** False dims the button. */
  enabled?: boolean;
  /** Runs the action. The panel closes after it. */
  onConfirm: () => Promise<void>;
  onClose: () => void;
  /** Runs after the action in place of onClose, such as to show the next step. */
  onDone?: () => void;
  /** Shows under the text. */
  children?: ReactNode;
}) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const confirm = async () => {
    setBusy(true);
    setError(null);
    try {
      await onConfirm();
    } catch (err) {
      setBusy(false);
      setError(errorText(err));
      return;
    }
    setBusy(false);
    (onDone ?? onClose)();
  };
  return (
    <Panel
      title={title}
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button
            label={action}
            destructive={destructive}
            loading={busy}
            onClick={enabled ? () => void confirm() : null}
          />
        </>
      }
    >
      {text && <p className="text-[16px] leading-[1.25] whitespace-pre-line">{text}</p>}
      {text && children && <div className="h-3" />}
      {children}
    </Panel>
  );
}
