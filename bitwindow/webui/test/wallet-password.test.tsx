import { Code, ConnectError, createClient, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  encodeWalletPassword,
  useWalletPassword,
  walletPasswordHeader,
  withWalletPassword,
} from '@/components/wallet-password';

afterEach(() => {
  cleanup();
  sessionStorage.clear();
  localStorage.clear();
});

describe('useWalletPassword', () => {
  function Panel({ onCall }: { onCall: (options: { headers?: Record<string, string> }) => void }) {
    const walletPassword = useWalletPassword('pw');
    return (
      <>
        {walletPassword.field}
        <button type="button" onClick={() => onCall(walletPassword.take())}>
          Send
        </button>
      </>
    );
  }

  it('sends the password with one call, then clears the field', () => {
    const onCall = vi.fn();
    render(<Panel onCall={onCall} />);
    const input = screen.getByLabelText('Wallet password') as HTMLInputElement;
    expect(input.type).toBe('password');
    fireEvent.change(input, { target: { value: 'hunter2' } });
    fireEvent.click(screen.getByRole('button', { name: 'Send' }));
    expect(onCall).toHaveBeenLastCalledWith({ headers: { [walletPasswordHeader]: 'aHVudGVyMg==' } });
    expect(input.value).toBe('');
    fireEvent.click(screen.getByRole('button', { name: 'Send' }));
    expect(onCall).toHaveBeenLastCalledWith({});
    expect(sessionStorage.length).toBe(0);
    expect(localStorage.length).toBe(0);
  });
});

describe('withWalletPassword', () => {
  it('puts the password in the header of one call only', async () => {
    const seen: (string | null)[] = [];
    const transport = createRouterTransport(({ service }) => {
      service(WalletManagerService, {
        sendTransaction(_req, ctx) {
          seen.push(ctx.requestHeader.get(walletPasswordHeader));
          if (!ctx.requestHeader.get(walletPasswordHeader)) {
            throw new ConnectError('enter the wallet password', Code.PermissionDenied);
          }
          return { txid: 'tx' };
        },
      });
    });
    const client = createClient(WalletManagerService, transport);
    expect((await client.sendTransaction({}, withWalletPassword('pw'))).txid).toBe('tx');
    await expect(client.sendTransaction({}, withWalletPassword(''))).rejects.toThrow('enter the wallet password');
    expect(seen).toEqual(['cHc=', null]);
  });
});

describe('encodeWalletPassword', () => {
  it('sends any password as base64 of its UTF-8 bytes', async () => {
    const encoded = encodeWalletPassword('密碼123🔑');
    expect(encoded).toBe(Buffer.from('密碼123🔑', 'utf8').toString('base64'));
    expect(() => new Headers({ [walletPasswordHeader]: encoded })).not.toThrow();
  });
});
