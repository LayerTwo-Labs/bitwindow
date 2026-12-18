import { useState } from 'react';
import { Button, Card, FieldLabel, InlineError, TextInput } from '@/components/ui';

export const walletPasswordHeader = 'X-Wallet-Password';

/** Base64 of the UTF-8 bytes, so any password fits in a header. */
export function encodeWalletPassword(password: string): string {
  return btoa(Array.from(new TextEncoder().encode(password), (b) => String.fromCharCode(b)).join(''));
}

/** Call options that send the wallet password with one call. */
export function withWalletPassword(password: string): { headers?: Record<string, string> } {
  return password ? { headers: { [walletPasswordHeader]: encodeWalletPassword(password) } } : {};
}

/** A controlled wallet password field. */
export function WalletPasswordField({
  id,
  value,
  onChange,
  autoFocus,
  readOnly,
}: {
  id: string;
  value: string;
  onChange: (value: string) => void;
  autoFocus?: boolean;
  readOnly?: boolean;
}) {
  return (
    <div>
      <FieldLabel htmlFor={id}>Wallet password</FieldLabel>
      <TextInput
        id={id}
        type="password"
        autoComplete="off"
        autoFocus={autoFocus}
        readOnly={readOnly}
        value={value}
        onChange={(e) => onChange(e.target.value)}
      />
    </div>
  );
}

/** A wallet password field. take() returns the call options for one call and clears the field. */
export function useWalletPassword(id: string, autoFocus = false) {
  const [password, setPassword] = useState('');
  return {
    field: <WalletPasswordField id={id} value={password} onChange={setPassword} autoFocus={autoFocus} />,
    take: () => {
      setPassword('');
      return withWalletPassword(password);
    },
  };
}

/** A card that asks for the wallet password before a page shows its secrets. */
export function PasswordStep({
  title,
  id,
  error,
  onOpen,
}: {
  title: string;
  id: string;
  error: string | null;
  onOpen: (password: string) => Promise<void>;
}) {
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  return (
    <Card className="flex flex-col gap-3 p-4 sm:w-[340px]">
      <h2 className="text-[16px] font-semibold">{title}</h2>
      <form
        className="flex flex-col gap-3"
        onSubmit={(e) => {
          e.preventDefault();
          setBusy(true);
          void onOpen(password).finally(() => {
            setPassword('');
            setBusy(false);
          });
        }}
      >
        <WalletPasswordField id={id} value={password} onChange={setPassword} autoFocus readOnly={busy} />
        <InlineError>{error}</InlineError>
        <Button type="submit" busy={busy} disabled={password === ''}>
          Continue
        </Button>
      </form>
    </Card>
  );
}
