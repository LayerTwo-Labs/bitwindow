import { createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { MnemonicKind, NodeMode, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { WalletBackupPage } from '@/components/wallet-backup';
import { walletPasswordHeader } from '@/components/wallet-password';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('next/navigation', () => ({ useRouter: () => ({ replace: vi.fn(), push }), usePathname: () => '/' }));

const osHex = 'ab'.repeat(16);
const words = 'abandon ability able about above absent absorb abstract absurd abuse access accident'.split(' ');
const electrum = 'zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo';

beforeEach(() => push.mockReset());
afterEach(cleanup);

type Created = { method: string; name: string; mnemonic: string; passphrase: string; header: string | null };

function setup({ mode = NodeMode.FULL, encrypted = false } = {}) {
  const previews: { sourceText: string; wordCount: number }[] = [];
  const created: Created[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      previewWalletFromEntropy(req) {
        previews.push({ sourceText: req.sourceText, wordCount: req.wordCount });
        if (req.sourceText === '') {
          return { entropyHex: osHex, mnemonic: words.join(' ') };
        }
        const shift = req.sourceText.length - osHex.length;
        return { mnemonic: [...words.slice(shift % 12), ...words.slice(0, shift % 12)].join(' ') };
      },
      validateMnemonic: (req) => ({ kind: req.mnemonic === electrum ? MnemonicKind.ELECTRUM : MnemonicKind.BIP39 }),
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, encrypted }),
      getNodeMode: () => ({ mode }),
      listWallets: () => ({ wallets: [{ id: 'a', name: 'wallet1' }], activeWalletId: 'a' }),
      generateWallet(req, ctx) {
        created.push({ method: 'core', name: req.name, mnemonic: req.customMnemonic, passphrase: req.passphrase, header: ctx.requestHeader.get(walletPasswordHeader) });
        return { walletId: 'b' };
      },
      createElectrumWallet(req, ctx) {
        created.push({ method: 'electrum', name: req.name, mnemonic: req.customMnemonic, passphrase: req.passphrase, header: ctx.requestHeader.get(walletPasswordHeader) });
        return { walletId: 'b' };
      },
    });
  });
  return { previews, created, transport };
}

const shownWords = () => screen.queryAllByTestId('mnemonic-word').map((w) => w.textContent);
const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

describe('WalletBackupPage generate', () => {
  it('shows the OS words, asks for them back, and creates the wallet', async () => {
    const { created, transport } = setup({ encrypted: true });
    render(
      <RpcProvider transport={transport}>
        <WalletBackupPage mode="generate" />
      </RpcProvider>,
    );
    await waitFor(() => expect(shownWords()).toEqual(words));
    expect(screen.getByText('Add mouse entropy')).toBeTruthy();
    expect(screen.getByText('Valid checksum')).toBeTruthy();
    expect(screen.getByText('32 characters')).toBeTruthy();

    press('Continue');
    expect(screen.getByText('Re-enter your words')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Skip and create wallet' })).toBeTruthy();
    const reversed = [...words].reverse().join(' ');
    fireEvent.change(screen.getByLabelText('Word 1'), { target: { value: reversed } });
    expect(screen.getByText('Word 1 does not match your backup')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Create Wallet' }) as HTMLButtonElement).disabled).toBe(true);

    fireEvent.change(screen.getByLabelText('Word 1'), { target: { value: words.join(' ') } });
    expect(screen.getByText('12 of 12 entered')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'pass' } });
    press('Create Wallet');
    await waitFor(() => expect(push).toHaveBeenCalledWith('/'));
    expect(created).toEqual([{ method: 'core', name: 'wallet2', mnemonic: words.join(' '), passphrase: '', header: btoa('pass') }]);
  });

  it('mixes the keys the pointer types into the entropy', async () => {
    const { previews, transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <WalletBackupPage mode="generate" />
      </RpcProvider>,
    );
    await waitFor(() => expect(shownWords()).toEqual(words));
    const pad = screen.getByTestId('mouse-entropy-pad');
    const key = pad.firstElementChild as HTMLElement;
    document.elementFromPoint = () => key;
    act(() => {
      fireEvent.pointerMove(pad, { clientX: 1, clientY: 1 });
      fireEvent.pointerLeave(pad);
    });
    expect(screen.getByText('1 sample')).toBeTruthy();
    await waitFor(() => expect(previews.at(-1)?.sourceText).toBe(osHex + key.dataset.entropyKey));
    await waitFor(() => expect(shownWords()[0]).toBe(words[1]));
  });

  it('asks before it creates a wallet with no word typed back', async () => {
    const { created, transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <WalletBackupPage mode="generate" />
      </RpcProvider>,
    );
    await waitFor(() => expect(shownWords()).toEqual(words));
    press('Continue');
    press('Skip and create wallet');
    const dialog = screen.getByRole('dialog', { name: 'Create wallet without a backup?' });
    expect(dialog.textContent).toContain('If you lose the 12 words, you lose the coins in this wallet.');
    press('Re-enter words');
    expect(created).toEqual([]);
    press('Skip and create wallet');
    press('Create without backup');
    await waitFor(() => expect(created).toHaveLength(1));
    expect(screen.queryByLabelText('Wallet password')).toBeNull();
  });
});

describe('WalletBackupPage import', () => {
  it('checks the phrase and puts a light node wallet in Electrum with the passphrase', async () => {
    const { created, transport } = setup({ mode: NodeMode.LIGHT });
    render(
      <RpcProvider transport={transport}>
        <WalletBackupPage mode="import" />
      </RpcProvider>,
    );
    expect(screen.getByText('Enter your seed phrase')).toBeTruthy();
    expect(screen.getByText('0 of 12 words entered')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Word 3'), { target: { value: electrum } });
    expect(
      await screen.findByText('These words are an Electrum seed, not a BIP39 phrase — restore them in Electrum'),
    ).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Word 3'), { target: { value: words.join(' ') } });
    expect(await screen.findByText('Valid checksum')).toBeTruthy();

    press('Add passphrase');
    press('Yes, add one');
    fireEvent.change(screen.getByLabelText('Passphrase'), { target: { value: 'extra' } });
    press('Create Wallet');
    await waitFor(() => expect(push).toHaveBeenCalledWith('/'));
    expect(created).toEqual([{ method: 'electrum', name: 'wallet2', mnemonic: words.join(' '), passphrase: 'extra', header: null }]);
  });

  it('refuses a paste that does not fit', () => {
    const { transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <WalletBackupPage mode="import" />
      </RpcProvider>,
    );
    fireEvent.change(screen.getByLabelText('Word 11'), { target: { value: 'a b c' } });
    expect(screen.getByText('You pasted 3 words. A seed phrase has 12, 15, 18, 21 or 24 words.')).toBeTruthy();
  });
});
