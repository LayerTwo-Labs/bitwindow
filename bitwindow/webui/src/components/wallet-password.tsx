import { useState } from 'react';
import { FieldLabel, TextInput } from '@/components/ui';

export const walletPasswordHeader = 'X-Wallet-Password';

/** Call options that send the wallet password with one call. */
export function withWalletPassword(password: string): { headers?: Record<string, string> } {
  return password ? { headers: { [walletPasswordHeader]: password } } : {};
}

/** A wallet password field. take() returns the call options for one call and clears the field. */
export function useWalletPassword(id: string) {
  const [password, setPassword] = useState('');
  return {
    field: (
      <div>
        <FieldLabel htmlFor={id}>Wallet password</FieldLabel>
        <TextInput id={id} type="password" autoComplete="off" value={password} onChange={(e) => setPassword(e.target.value)} />
      </div>
    ),
    take: () => {
      setPassword('');
      return withWalletPassword(password);
    },
  };
}
