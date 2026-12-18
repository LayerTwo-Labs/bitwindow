import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { MnemonicKind, NodeMode, WalletManagerService, WalletState, WalletType } from '@/gen/walletmanager/v1/walletmanager_pb';
import { CreateWalletPage } from '@/components/create-wallet';
import { ImportDescriptorDialog } from '@/components/import-descriptor-dialog';
import { walletPasswordHeader } from '@/components/wallet-password';
import { withChecksum } from '@/lib/descriptor';
import { RpcProvider } from '@/lib/rpc';
import { tpubA, tpubB, tpubC } from './descriptor-keys';

const push = vi.fn();
vi.mock('next/navigation', () => ({ useRouter: () => ({ replace: vi.fn(), push }), usePathname: () => '/' }));

beforeEach(() => push.mockReset());
afterEach(cleanup);

const words = 'abandon ability able about above absent absorb abstract absurd abuse access accident';

type Call = { method: string; req: Record<string, unknown>; header: string | null };

function setup({ walletState = WalletState.UNLOCKED } = {}) {
  const calls: Call[] = [];
  const record = (method: string) => (req: object, ctx: { requestHeader: Headers }) => {
    calls.push({ method, req: { ...req }, header: ctx.requestHeader.get(walletPasswordHeader) });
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
      deriveKeystore(req, ctx) {
        record('derive')(req, ctx);
        return { xpub: tpubC, fingerprint: 'cccccccc', originPath: req.derivationPath.slice(2) };
      },
      validateDescriptor(req, ctx) {
        record('validate')(req, ctx);
        return { multisig: false, scriptType: 'wpkh', m: 1, n: 1, keys: [{ xpub: tpubA }], descriptor: req.descriptor };
      },
      createWatchOnlyWallet(req, ctx) {
        record('watch')(req, ctx);
        return { walletId: 'w' };
      },
      createMultisigWallet(req, ctx) {
        record('multisig')(req, ctx);
        return { walletId: 'm', receiveDescriptor: 'wsh(receive)', changeDescriptor: 'wsh(change)', rescanFrom: 0n };
      },
    });
  });
  return { calls, transport };
}

const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

describe('ImportDescriptorDialog', () => {
  it('stops a wrong checksum before any call', () => {
    const { calls, transport } = setup();
    const onClose = vi.fn();
    render(
      <RpcProvider transport={transport}>
        <ImportDescriptorDialog onClose={onClose} />
      </RpcProvider>,
    );
    fireEvent.change(screen.getByLabelText('Descriptor'), { target: { value: `wpkh(${tpubA}/0/*)#aaaaaaaa` } });
    press('Import');
    expect(screen.getByRole('alert').textContent).toMatch(/checksum is wrong/);
    expect(calls).toEqual([]);
    expect(onClose).not.toHaveBeenCalled();
  });

  it('watches a descriptor and sends the wallet password with each call', async () => {
    const { calls, transport } = setup();
    const onClose = vi.fn();
    render(
      <RpcProvider transport={transport}>
        <ImportDescriptorDialog onClose={onClose} />
      </RpcProvider>,
    );
    const descriptor = withChecksum(`wpkh(${tpubA}/0/*)`);
    fireEvent.change(screen.getByLabelText('Descriptor'), { target: { value: descriptor } });
    await waitFor(() => expect(screen.getByLabelText('Wallet password')).toBeTruthy());
    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'pass' } });
    press('Import');
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls.map((c) => [c.method, c.header])).toEqual([
      ['validate', btoa('pass')],
      ['watch', btoa('pass')],
    ]);
    expect(calls[1].req).toMatchObject({ name: 'wallet2', xpubOrDescriptor: descriptor });
  });

  it('asks no password while there is no wallet', async () => {
    const { transport } = setup({ walletState: WalletState.NO_WALLET });
    render(
      <RpcProvider transport={transport}>
        <ImportDescriptorDialog onClose={vi.fn()} />
      </RpcProvider>,
    );
    await screen.findByLabelText('Descriptor');
    await new Promise((r) => setTimeout(r, 20));
    expect(screen.queryByLabelText('Wallet password')).toBeNull();
  });
});

describe('CreateWalletPage', () => {
  it('makes a 2-of-3 multisig from a seed and two watched keys, then shows the export', async () => {
    const { calls, transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <CreateWalletPage />
      </RpcProvider>,
    );
    expect(screen.getByText('Set up your wallet')).toBeTruthy();
    await waitFor(() => expect((screen.getByLabelText('Derivation Path') as HTMLInputElement).value).toBe("m/84'/1'/0'"));

    press('Add a key');
    press('Add a key');
    expect(screen.getByText('Require 2 signatures to move funds, out of 3 keys total')).toBeTruthy();
    await waitFor(() => expect((screen.getByLabelText('Derivation Path') as HTMLInputElement).value).toBe("m/48'/1'/2'/2'"));

    fireEvent.click(screen.getByRole('tab', { name: 'Key 1' }));
    press('Paste seed phrase');
    fireEvent.change(screen.getByLabelText('Word 1'), { target: { value: words } });
    await screen.findByText('Valid checksum');
    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'pass' } });
    press('Create Wallet');
    await screen.findByText('Key 1 Details');
    expect(screen.getByText('On disk (can sign)')).toBeTruthy();
    expect(calls.find((c) => c.method === 'derive')).toMatchObject({
      header: btoa('pass'),
      req: { mnemonic: words, scriptType: 'wsh', multisig: true, account: 0, derivationPath: "m/48'/1'/0'/2'" },
    });

    for (const [tab, key] of [
      ['Key 2', tpubA],
      ['Key 3', tpubB],
    ]) {
      fireEvent.click(screen.getByRole('tab', { name: tab }));
      press('xPub/ Watch Only');
      const dialog = screen.getByRole('dialog', { name: 'Paste extended public key' });
      fireEvent.change(within(dialog).getByLabelText('Extended public key'), { target: { value: key } });
      fireEvent.click(within(dialog).getByRole('button', { name: 'Add' }));
    }
    expect(screen.getByText('Watch-only')).toBeTruthy();

    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'pass' } });
    press('Next');
    await screen.findByRole('dialog', { name: 'Multisig wallet created' });
    const create = calls.find((c) => c.method === 'multisig');
    expect(create?.header).toBe(btoa('pass'));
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

  it('blocks Next while the descriptor field holds an error', async () => {
    const { transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <CreateWalletPage />
      </RpcProvider>,
    );
    press('xPub/ Watch Only');
    const dialog = screen.getByRole('dialog', { name: 'Paste extended public key' });
    fireEvent.change(within(dialog).getByLabelText('Extended public key'), { target: { value: tpubA } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Add' }));
    press('View Descriptor / Open Wallet Settings');
    const next = () => (screen.getByRole('button', { name: 'Next' }) as HTMLButtonElement).disabled;
    expect(next()).toBe(false);
    fireEvent.change(screen.getByLabelText('Descriptor'), { target: { value: `wpkh(${tpubB}/0/*)#aaaaaaaa` } });
    expect(next()).toBe(true);
    press('Close Settings');
    expect(next()).toBe(false);
  });

  it('refuses the same key twice and a bad pasted key', async () => {
    const { calls, transport } = setup();
    render(
      <RpcProvider transport={transport}>
        <CreateWalletPage />
      </RpcProvider>,
    );
    press('Add a key');
    for (const tab of ['Key 1', 'Key 2']) {
      fireEvent.click(screen.getByRole('tab', { name: tab }));
      press('xPub/ Watch Only');
      const dialog = screen.getByRole('dialog', { name: 'Paste extended public key' });
      fireEvent.change(within(dialog).getByLabelText('Extended public key'), { target: { value: 'nope' } });
      fireEvent.click(within(dialog).getByRole('button', { name: 'Add' }));
      expect(within(dialog).getByText('That is not a valid extended public key')).toBeTruthy();
      fireEvent.change(within(dialog).getByLabelText('Extended public key'), { target: { value: tpubA } });
      fireEvent.click(within(dialog).getByRole('button', { name: 'Add' }));
    }
    press('Next');
    expect(screen.getByText('Each cosigner must use a different key')).toBeTruthy();
    expect(calls.filter((c) => c.method === 'multisig')).toEqual([]);
  });
});
