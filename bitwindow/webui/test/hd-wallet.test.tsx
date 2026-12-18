import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { type QueryClient, useQueryClient } from '@tanstack/react-query';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { HdWalletPage } from '@/components/hd-wallet';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { type ExploreSeedRequest, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/hd-wallet',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  sessionStorage.clear();
  localStorage.clear();
});

const good = encodeWalletPassword('secret');
const walletWords = 'wallet words one two three four five six seven eight nine ten';
const pastedWords = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const seedHex = '5eb00bbddcf069084889a8ab9155568165f5c453ccb85e70811aaed6f6da5fc1';
const xprv = `tprv8ZgxMBicQKsPe5YMU9gHen4Ez3ApihUfykaqUorj9t6FDqy3nP6eoXiAo2ssvpAjoLroQxHMcMyx${'Q'.repeat(10)}`;
const wif = (i: number) => `cVPXTF2TnozE1PenpP3x9huctiATZmp27T9Ka1d2BETBx9${String(i).padStart(6, 'W')}`;

type Fake = {
  explores: (ExploreSeedRequest & { header: string | null })[];
  checks: (string | null)[];
  active: string;
  randomGate: Promise<void> | null;
};

function fakeDaemons({ refuseExplore = false } = {}) {
  const fake: Fake = { explores: [], checks: [], active: 'w1', randomGate: null };
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, encrypted: true }),
      listWallets: () => ({
        activeWalletId: fake.active,
        wallets: [
          { id: 'w1', name: 'Main' },
          { id: 'w2', name: 'Other' },
        ],
      }),
      checkWalletPassword: (_req, ctx) => {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        fake.checks.push(header);
        if (header !== good) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        return { correct: true };
      },
      generateMnemonic: async (_req, ctx) => {
        await fake.randomGate;
        if (ctx.requestHeader.get(walletPasswordHeader) !== good) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        return { mnemonic: pastedWords };
      },
      exploreSeed: (req, ctx) => {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        fake.explores.push({ ...req, header });
        if (refuseExplore || header !== good) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        const wallet = req.walletId !== '';
        const basePath = req.basePath || "m/84'/1'/0'/0";
        return {
          seedHex,
          xprv,
          xpub: 'tpubMASTER',
          bip47PaymentCode: 'PM8TJcode',
          basePath,
          mnemonic: wallet ? walletWords : '',
          watchDescriptor: "wpkh([73c5da0a/84h/1h/0h]tpubACCOUNT/<0;1>/*)#abcd",
          walletTracksKeys: wallet && req.count > 0,
          keys: Array.from({ length: req.count }, (_, n) => {
            const i = req.startIndex + n;
            return {
              path: `${basePath}/${i}`,
              address: `bcrt1q${String(i).padStart(4, '0')}${'x'.repeat(34)}`,
              publicKey: `02${String(i).padStart(4, '0')}${'p'.repeat(60)}`,
              wif: wif(i),
              used: i === 0,
              balanceSats: i === 0 ? 150_000n : 0n,
              useKnown: wallet,
            };
          }),
        };
      },
    });
    service(OrchestratorService, {
      getDatadirNetwork: () => ({ selectedId: 'regtest', selectedName: 'Regtest' }),
    });
  });
  return { transport, fake };
}

let client: QueryClient | null = null;

function CacheProbe() {
  client = useQueryClient();
  return null;
}

function Harness() {
  const [open, setOpen] = useState(true);
  return (
    <>
      <CacheProbe />
      <button type="button" onClick={() => setOpen(!open)}>
        Toggle page
      </button>
      {open && <HdWalletPage />}
    </>
  );
}

function renderPage(opts: { refuseExplore?: boolean } = {}) {
  const { transport, fake } = fakeDaemons(opts);
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <Harness />
    </RpcProvider>,
  );
  return fake;
}

async function enterPassword(password: string) {
  fireEvent.change(await screen.findByLabelText('Wallet password'), { target: { value: password } });
  fireEvent.click(screen.getByRole('button', { name: 'Continue' }));
}

async function openExplorer() {
  await enterPassword('secret');
  return screen.findByRole('table', { name: 'Derived Addresses' });
}

const mnemonicInput = () => screen.getByLabelText('Mnemonic Seed') as HTMLInputElement;
const pathInput = () => screen.getByLabelText('Derivation Path') as HTMLInputElement;

async function pick(item: string) {
  await waitFor(() => expect(client?.getQueryData(['wallets'])).toBeTruthy());
  fireEvent.click(screen.getByRole('button', { name: 'Mnemonic Seed menu' }));
  fireEvent.click(screen.getByRole('menuitem', { name: item }));
}

function bodyRows() {
  return within(screen.getByRole('table', { name: 'Derived Addresses' })).getAllByRole('row').slice(1);
}

describe('HD Wallet Explorer', () => {
  it('asks for the wallet password and refuses a wrong one', async () => {
    const fake = renderPage();
    await enterPassword('wrong');
    expect(await screen.findByText('wrong wallet password')).toBeTruthy();
    expect(screen.queryByRole('table')).toBeNull();
    await openExplorer();
    expect(fake.checks).toEqual([encodeWalletPassword('wrong'), good]);
    expect(pathInput().value).toBe("m/84'/1'/0'/0");
    expect(screen.getByText('Enter a mnemonic and derivation path to derive addresses')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Derive Addresses' })).toHaveProperty('disabled', true);
  });

  it('derives the wallet seed with its use and hides the secrets', async () => {
    const fake = renderPage();
    await openExplorer();
    await pick('Use Wallet');
    await waitFor(() => expect(mnemonicInput().value).toBe(walletWords));
    expect(mnemonicInput().type).toBe('password');
    expect(fake.explores[0]).toMatchObject({ walletId: 'w1', basePath: '', count: 0, mnemonic: '', header: good });

    fireEvent.click(screen.getByRole('button', { name: 'Derive Addresses' }));
    await waitFor(() => expect(bodyRows()).toHaveLength(20));
    expect(fake.explores[1]).toMatchObject({ walletId: 'w1', mnemonic: '', basePath: "m/84'/1'/0'/0", startIndex: 0, count: 20, header: good });
    expect(screen.getByText('20 address(es)')).toBeTruthy();
    const first = bodyRows()[0];
    expect(within(first).getByText("m/84'/1'/0'/0/0")).toBeTruthy();
    expect(within(first).getByText('bcrt1q0…xxxxxxx')).toBeTruthy();
    expect(within(first).getByText('Yes')).toBeTruthy();
    expect(within(first).getByText('0.0015,0000')).toBeTruthy();
    expect(screen.queryByRole('columnheader', { name: 'Private Key (WIF)' })).toBeNull();
    expect(screen.queryByText(seedHex)).toBeNull();
    expect(screen.queryByText(xprv)).toBeNull();
    expect(screen.getAllByText('••••••••••••••••••••••••••••••••')).toHaveLength(2);
    expect(screen.getByText('tpubMASTER')).toBeTruthy();
    expect(screen.getByText('PM8TJcode')).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Show' }));
    expect(screen.getByText(seedHex)).toBeTruthy();
    expect(mnemonicInput().type).toBe('text');
    fireEvent.click(screen.getByRole('button', { name: 'Show Private Keys' }));
    expect(screen.getByRole('columnheader', { name: 'Private Key (WIF)' })).toBeTruthy();
    expect(within(bodyRows()[3]).getByText(wif(3))).toBeTruthy();
  });

  it('derives a pasted mnemonic, pages, and drops keys when the path changes', async () => {
    const fake = renderPage();
    await openExplorer();
    fireEvent.change(mnemonicInput(), { target: { value: pastedWords } });
    fireEvent.change(pathInput(), { target: { value: "m/84'/1'/1'/0" } });
    fireEvent.click(screen.getByRole('button', { name: 'Derive Addresses' }));
    await waitFor(() => expect(bodyRows()).toHaveLength(20));
    expect(fake.explores[0]).toMatchObject({ mnemonic: pastedWords, walletId: '', basePath: "m/84'/1'/1'/0", startIndex: 0 });
    expect(screen.getByRole('columnheader', { name: 'Private Key (WIF)' })).toBeTruthy();
    expect(screen.queryByRole('columnheader', { name: 'Used' })).toBeNull();
    expect(within(bodyRows()[0]).getByText('••••••••••••')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Prev' })).toHaveProperty('disabled', true);

    fireEvent.click(screen.getByRole('button', { name: 'Next' }));
    await screen.findByText('Page 2');
    expect(fake.explores[1]).toMatchObject({ startIndex: 20, count: 20 });
    expect(within(bodyRows()[0]).getByText("m/84'/1'/1'/0/20")).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Prev' }));
    await screen.findByText('Page 1');

    fireEvent.change(pathInput(), { target: { value: "m/84'/1'/2'/0" } });
    expect(screen.getByText('0 address(es)')).toBeTruthy();
    expect(screen.queryByText(xprv)).toBeNull();
    expect(screen.queryByText('tpubMASTER')).toBeNull();
  });

  it('copies a key and the mnemonic', async () => {
    const copied: string[] = [];
    Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });
    Object.defineProperty(navigator, 'clipboard', {
      value: { writeText: async (text: string) => void copied.push(text) },
      configurable: true,
    });
    renderPage();
    await openExplorer();
    fireEvent.change(mnemonicInput(), { target: { value: pastedWords } });
    fireEvent.click(screen.getByRole('button', { name: 'Derive Addresses' }));
    await waitFor(() => expect(bodyRows()).toHaveLength(20));
    fireEvent.click(screen.getByRole('button', { name: 'Copy XPRIV' }));
    expect(await screen.findByText('XPRIV copied to clipboard')).toBeTruthy();
    await pick('Copy');
    expect(await screen.findByText('Mnemonic copied to clipboard')).toBeTruthy();
    fireEvent.click(within(bodyRows()[1]).getByRole('button', { name: 'Row menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Copy Address' }));
    expect(await screen.findByText('Address copied to clipboard')).toBeTruthy();
    expect(copied).toEqual([xprv, pastedWords, `bcrt1q0001${'x'.repeat(34)}`]);
  });

  it('fills a random mnemonic and clears it', async () => {
    renderPage();
    await openExplorer();
    await pick('Random');
    await waitFor(() => expect(mnemonicInput().value).toBe(pastedWords));
    await pick('Clear');
    expect(mnemonicInput().value).toBe('');
  });

  it('keeps inputs that change while a random mnemonic loads', async () => {
    const fake = renderPage();
    await openExplorer();
    let release = () => {};
    fake.randomGate = new Promise((r) => {
      release = r;
    });
    await pick('Random');
    fireEvent.change(pathInput(), { target: { value: "m/84'/1'/5'/0" } });
    fireEvent.change(mnemonicInput(), { target: { value: walletWords } });
    await act(async () => release());
    expect(mnemonicInput().value).toBe(walletWords);
    expect(pathInput().value).toBe("m/84'/1'/5'/0");
  });

  it('asks for the password again when the gate refuses a call', async () => {
    renderPage({ refuseExplore: true });
    await openExplorer();
    fireEvent.change(mnemonicInput(), { target: { value: pastedWords } });
    fireEvent.click(screen.getByRole('button', { name: 'Derive Addresses' }));
    expect(await screen.findByText('wrong wallet password')).toBeTruthy();
    expect(screen.queryByRole('table')).toBeNull();
    expect(screen.queryByDisplayValue(pastedWords)).toBeNull();
  });

  it('forgets the seed and the keys when the user leaves', async () => {
    renderPage();
    await openExplorer();
    fireEvent.change(mnemonicInput(), { target: { value: pastedWords } });
    fireEvent.click(screen.getByRole('button', { name: 'Derive Addresses' }));
    await waitFor(() => expect(bodyRows()).toHaveLength(20));
    fireEvent.click(screen.getByRole('button', { name: 'Show' }));
    expect(screen.getByText(seedHex)).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Toggle page' }));
    expect(screen.queryByText(seedHex)).toBeNull();
    const stored = [
      JSON.stringify({ ...sessionStorage }),
      JSON.stringify({ ...localStorage }),
      JSON.stringify(client?.getQueryCache().getAll().map((q) => q.state.data), (_k, v) => (typeof v === 'bigint' ? String(v) : v)),
      window.location.href,
    ].join('\n');
    for (const secret of ['abandon', seedHex, xprv, wif(0), 'secret', good]) {
      expect(stored).not.toContain(secret);
    }

    fireEvent.click(screen.getByRole('button', { name: 'Toggle page' }));
    expect(await screen.findByLabelText('Wallet password')).toBeTruthy();
    expect(screen.queryByRole('table')).toBeNull();
  });

  it('clears the wallet seed when the active wallet changes', async () => {
    const fake = renderPage();
    await openExplorer();
    await pick('Use Wallet');
    await waitFor(() => expect(mnemonicInput().value).toBe(walletWords));
    fireEvent.click(screen.getByRole('button', { name: 'Derive Addresses' }));
    await waitFor(() => expect(bodyRows()).toHaveLength(20));
    fake.active = 'w2';
    await act(() => client?.invalidateQueries({ queryKey: ['wallets'] }));
    await waitFor(() => expect(mnemonicInput().value).toBe(''));
    expect(screen.getByText('0 address(es)')).toBeTruthy();
  });
});
