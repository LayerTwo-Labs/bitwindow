import { createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { WalletBackupPage } from '@/components/wallet-backup';
import { MnemonicKind, NodeMode, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace: vi.fn(), push }), usePathname: () => '/' }));

const osHex = 'ab'.repeat(16);
const words = 'abandon ability able about above absent absorb abstract absurd abuse access accident'.split(' ');
const electrum = 'zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo';

beforeEach(() => {
  push.mockReset();
  window.history.replaceState(null, '', '/wallet/generate');
});
afterEach(cleanup);

type Created = { method: string; name: string; mnemonic: string; passphrase: string };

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
      generateWallet(req) {
        created.push({ method: 'core', name: req.name, mnemonic: req.customMnemonic, passphrase: req.passphrase });
        return { walletId: 'b' };
      },
      createElectrumWallet(req) {
        created.push({ method: 'electrum', name: req.name, mnemonic: req.customMnemonic, passphrase: req.passphrase });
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
    expect(screen.getByRole('heading', { name: 'Write Down Your Seed Phrase' })).toBeTruthy();
    press('Your Entropy A sentence, dice rolls or hex');
    expect(screen.getByText('Valid checksum')).toBeTruthy();
    expect(screen.getByText('32 characters')).toBeTruthy();
    press('Use These Words');

    press('Re-enter Words');
    expect(screen.getByRole('heading', { name: 'Re-enter Your Words' })).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Create Wallet' }) as HTMLButtonElement).disabled).toBe(true);
    const reversed = [...words].reverse().join(' ');
    fireEvent.change(screen.getByLabelText('Word 1'), { target: { value: reversed } });
    expect(screen.getByText('Word 1 does not match your backup')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Create Wallet' }) as HTMLButtonElement).disabled).toBe(true);

    fireEvent.change(screen.getByLabelText('Word 1'), { target: { value: words.join(' ') } });
    expect(screen.getByText('12 of 12 entered')).toBeTruthy();
    press('Create Wallet');
    await waitFor(() => expect(push).toHaveBeenCalledWith('/'));
    expect(created).toEqual([{ method: 'core', name: 'wallet2', mnemonic: words.join(' '), passphrase: '' }]);
  });

  it('mixes the keys the pointer types into the entropy', async () => {
    const { previews, transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <WalletBackupPage mode="generate" />
      </RpcProvider>,
    );
    await waitFor(() => expect(shownWords()).toEqual(words));
    press('Your Entropy A sentence, dice rolls or hex');
    const pad = screen.getByTestId('mouse-entropy-pad');
    const key = pad.firstElementChild as HTMLElement;
    document.elementFromPoint = () => key;
    act(() => {
      fireEvent.pointerMove(pad, { clientX: 1, clientY: 1 });
      fireEvent.pointerLeave(pad);
    });
    expect(screen.getByText('1 sample')).toBeTruthy();
    await waitFor(() => expect(previews.at(-1)?.sourceText).toBe(osHex + key.dataset.entropyKey));
    press('Use These Words');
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
    press('Create Without Backup');
    let panel = screen.getByRole('region', { name: 'Create Wallet Without a Backup?' });
    expect(panel.textContent).toContain('If you lose the 12 words, you lose the coins in this wallet.');
    expect(screen.queryByRole('heading', { name: 'Write Down Your Seed Phrase' })).toBeNull();
    press('Back');
    expect(shownWords()).toEqual(words);
    press('Create Without Backup');
    panel = screen.getByRole('region', { name: 'Create Wallet Without a Backup?' });
    fireEvent.click(within(panel).getByRole('button', { name: 'Re-enter Words' }));
    expect(screen.getByRole('heading', { name: 'Re-enter Your Words' })).toBeTruthy();
    expect(created).toEqual([]);
    press('Back');
    press('Create Without Backup');
    panel = screen.getByRole('region', { name: 'Create Wallet Without a Backup?' });
    fireEvent.click(within(panel).getByRole('button', { name: 'Create Without Backup' }));
    await waitFor(() => expect(created).toHaveLength(1));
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
    expect(screen.getByRole('heading', { name: 'Enter Your Seed Phrase' })).toBeTruthy();
    expect(screen.getByText('0 of 12 words entered')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Word 3'), { target: { value: electrum } });
    expect(
      await screen.findByText('These words are an Electrum seed, not a BIP39 phrase — restore them in Electrum'),
    ).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Word 3'), { target: { value: words.join(' ') } });
    expect(await screen.findByText('Valid checksum')).toBeTruthy();

    press('Add Passphrase Optional added security');
    expect(screen.getByRole('button', { name: 'No Passphrase' })).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Passphrase'), { target: { value: 'extra' } });
    press('Yes, Add One');
    press('Add Passphrase extra');
    press('Back');
    press('Create Wallet');
    await waitFor(() => expect(push).toHaveBeenCalledWith('/'));
    expect(created).toEqual([{ method: 'electrum', name: 'wallet2', mnemonic: words.join(' '), passphrase: 'extra' }]);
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
