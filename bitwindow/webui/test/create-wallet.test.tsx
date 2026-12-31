import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { CreateWalletPage } from '@/components/create-wallet';
import { ImportDescriptorStep } from '@/components/import-descriptor';
import { MnemonicKind, NodeMode, WalletManagerService, WalletState, WalletType } from '@/gen/walletmanager/v1/walletmanager_pb';
import { withChecksum } from '@/lib/descriptor';
import { RpcProvider } from '@/lib/rpc';
import { tpubA, tpubB, tpubC } from './descriptor-keys';

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace: vi.fn(), push }), usePathname: () => '/' }));

beforeEach(() => push.mockReset());
afterEach(cleanup);

const words = 'abandon ability able about above absent absorb abstract absurd abuse access accident';

type Call = { method: string; req: Record<string, unknown> };

function setup({ walletState = WalletState.UNLOCKED } = {}) {
  const calls: Call[] = [];
  const record = (method: string) => (req: object) => {
    calls.push({ method, req: { ...req } });
  };
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: walletState, encrypted: walletState !== WalletState.NO_WALLET }),
      getNodeMode: () => ({ mode: NodeMode.FULL }),
      listWallets: () => ({ wallets: [{ id: 'a', name: 'wallet1' }], activeWalletId: 'a' }),
      listDerivationPaths: (req) => ({
        options: [{ label: 'Standard', path: req.multisig ? "m/48'/1'/0'/2'" : "m/84'/1'/0'" }],
        defaultPath: req.multisig ? `m/48'/1'/${req.account}'/2'` : `m/84'/1'/${req.account}'`,
      }),
      validateDerivationPath: (req) => ({ normalized: req.path, scriptType: '' }),
      validateMnemonic: () => ({ kind: MnemonicKind.BIP39 }),
      deriveKeystore(req) {
        record('derive')(req);
        return { xpub: tpubC, fingerprint: 'cccccccc', originPath: req.derivationPath.slice(2) };
      },
      validateDescriptor(req) {
        record('validate')(req);
        return { multisig: false, scriptType: 'wpkh', m: 1, n: 1, keys: [{ xpub: tpubA }], descriptor: req.descriptor };
      },
      createWatchOnlyWallet(req) {
        record('watch')(req);
        return { walletId: 'w' };
      },
      createMultisigWallet(req) {
        record('multisig')(req);
        return { walletId: 'm', receiveDescriptor: 'wsh(receive)', changeDescriptor: 'wsh(change)', rescanFrom: 0n };
      },
    });
  });
  return { calls, transport };
}

const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

describe('ImportDescriptorStep', () => {
  it('stops a wrong checksum before any call', async () => {
    const { calls, transport } = setup();
    const onClose = vi.fn();
    render(
      <RpcProvider transport={transport}>
        <ImportDescriptorStep onClose={onClose} />
      </RpcProvider>,
    );
    fireEvent.change(screen.getByLabelText('Descriptor'), { target: { value: `wpkh(${tpubA}/0/*)#aaaaaaaa` } });
    await waitFor(() => expect((screen.getByRole('button', { name: 'Import' }) as HTMLButtonElement).disabled).toBe(false));
    press('Import');
    expect(screen.getByRole('alert').textContent).toMatch(/checksum is wrong/);
    expect(calls).toEqual([]);
    expect(onClose).not.toHaveBeenCalled();
  });

  it('validates and watches a descriptor', async () => {
    const { calls, transport } = setup();
    const onClose = vi.fn();
    render(
      <RpcProvider transport={transport}>
        <ImportDescriptorStep onClose={onClose} />
      </RpcProvider>,
    );
    const descriptor = withChecksum(`wpkh(${tpubA}/0/*)`);
    fireEvent.change(screen.getByLabelText('Descriptor'), { target: { value: descriptor } });
    await waitFor(() => expect((screen.getByRole('button', { name: 'Import' }) as HTMLButtonElement).disabled).toBe(false));
    press('Import');
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls.map((c) => c.method)).toEqual(['validate', 'watch']);
    expect(calls[1].req).toMatchObject({ name: 'wallet2', xpubOrDescriptor: descriptor });
  });
});

const pasteKey = (key: string) => {
  press('xPub / Watch-Only Paste an extended public key');
  fireEvent.change(screen.getByLabelText('Extended Public Key'), { target: { value: key } });
  press('Add');
};

describe('CreateWalletPage', () => {
  it('makes a 2-of-3 multisig from a seed and two watched keys, then shows the export', async () => {
    window.history.replaceState(null, '', '/wallet/create');
    const { calls, transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <CreateWalletPage />
      </RpcProvider>,
    );
    expect(await screen.findByRole('heading', { name: 'Add a Wallet' })).toBeTruthy();

    press('Multisig Several keys control the coins');
    press('Add a Key');
    expect(screen.getByRole('button', { name: 'Signatures to Move Funds' }).textContent).toBe('2 of 3');

    press('Key 1 No key yet');
    await waitFor(() => expect((screen.getByLabelText('Derivation Path') as HTMLInputElement).value).toBe("m/48'/1'/0'/2'"));
    press('Paste Seed Phrase');
    fireEvent.change(screen.getByLabelText('Word 1'), { target: { value: words } });
    await screen.findByText('Valid checksum');
    press('Continue');
    expect(await screen.findByRole('button', { name: 'Key 1 On disk (can sign)' })).toBeTruthy();
    expect(calls.find((c) => c.method === 'derive')).toMatchObject({
      req: { mnemonic: words, scriptType: 'wsh', multisig: true, account: 0, derivationPath: "m/48'/1'/0'/2'" },
    });

    for (const [name, key] of [
      ['Key 2 No key yet', tpubA],
      ['Key 3 No key yet', tpubB],
    ]) {
      press(name);
      pasteKey(key);
    }
    expect(screen.getAllByText('Watch-only')).toHaveLength(2);

    press('Create Wallet');
    await screen.findByRole('heading', { name: 'Multisig Wallet Created' });
    const create = calls.find((c) => c.method === 'multisig');
    expect(create?.req).toMatchObject({ name: 'wallet2', m: 2, n: 3, scriptType: 'wsh', walletType: WalletType.BITCOIN_CORE });
    expect((create?.req.cosigners as { xpub: string; mnemonic: string }[]).map((c) => [c.xpub, c.mnemonic])).toEqual([
      [tpubC, words],
      [tpubA, ''],
      [tpubB, ''],
    ]);
    expect(screen.getByText('wsh(receive)')).toBeTruthy();
    press('Done');
    expect(push).toHaveBeenCalledWith('/');
  });

  it('drops a wrong descriptor when the settings close', async () => {
    const { transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <CreateWalletPage />
      </RpcProvider>,
    );
    press('Watch-Only An xpub or a descriptor');
    pasteKey(tpubA);
    expect(screen.getByRole('heading', { name: 'Check Your Wallet' })).toBeTruthy();
    const create = () => (screen.getByRole('button', { name: 'Create Wallet' }) as HTMLButtonElement).disabled;
    expect(create()).toBe(false);
    press('Wallet Settings Descriptor, address type and provider');
    fireEvent.change(screen.getByLabelText('Descriptor'), { target: { value: `wpkh(${tpubB}/0/*)#aaaaaaaa` } });
    expect(screen.getByRole('alert').textContent).toMatch(/checksum/);
    press('Back');
    expect(create()).toBe(false);
    expect(screen.queryByRole('alert')).toBeNull();
  });

  it('refuses the same key twice and a bad pasted key', async () => {
    const { calls, transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <CreateWalletPage />
      </RpcProvider>,
    );
    press('Multisig Several keys control the coins');
    for (const name of ['Key 1 No key yet', 'Key 2 No key yet']) {
      press(name);
      press('xPub / Watch-Only Paste an extended public key');
      fireEvent.change(screen.getByLabelText('Extended Public Key'), { target: { value: 'nope' } });
      press('Add');
      expect(screen.getByText('That is not a valid extended public key')).toBeTruthy();
      fireEvent.change(screen.getByLabelText('Extended Public Key'), { target: { value: tpubA } });
      press('Add');
    }
    press('Create Wallet');
    expect(screen.getByText('Each cosigner must use a different key')).toBeTruthy();
    expect(calls.filter((c) => c.method === 'multisig')).toEqual([]);
  });

  it('asks before a new single wallet drops a seed on disk', async () => {
    const { transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <CreateWalletPage />
      </RpcProvider>,
    );
    press('Paste a Seed Phrase 12 or 24 words');
    fireEvent.change(screen.getByLabelText('Word 1'), { target: { value: words } });
    await screen.findByText('Valid checksum');
    press('Continue');
    expect(await screen.findByRole('heading', { name: 'Check Your Wallet' })).toBeTruthy();
    press('Back');
    press('Watch-Only An xpub or a descriptor');
    const panel = screen.getByRole('region', { name: 'Replace Keys?' });
    expect(panel.textContent).toContain('discards 1 software key whose seed is held on disk');
    fireEvent.click(within(panel).getByRole('button', { name: 'Close' }));
    expect(screen.getByRole('heading', { name: 'Check Your Wallet' })).toBeTruthy();
    press('Back');
    press('Watch-Only An xpub or a descriptor');
    fireEvent.click(within(screen.getByRole('region', { name: 'Replace Keys?' })).getByRole('button', { name: 'Replace' }));
    expect(screen.getByRole('heading', { name: 'Watch-Only' })).toBeTruthy();
  });
});
