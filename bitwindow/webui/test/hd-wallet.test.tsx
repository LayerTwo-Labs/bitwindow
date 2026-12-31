import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { type QueryClient, useQueryClient } from '@tanstack/react-query';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { HdWalletPage } from '@/components/hd-wallet';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { type ExploreSeedRequest, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/hd-wallet',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  sessionStorage.clear();
  localStorage.clear();
});

const walletWords = 'wallet words one two three four five six seven eight nine ten';
const pastedWords = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const seedHex = '5eb00bbddcf069084889a8ab9155568165f5c453ccb85e70811aaed6f6da5fc1';
const xprv = `tprv8ZgxMBicQKsPe5YMU9gHen4Ez3ApihUfykaqUorj9t6FDqy3nP6eoXiAo2ssvpAjoLroQxHMcMyx${'Q'.repeat(10)}`;
const wif = (i: number) => `cVPXTF2TnozE1PenpP3x9huctiATZmp27T9Ka1d2BETBx9${String(i).padStart(6, 'W')}`;

type Fake = {
  explores: ExploreSeedRequest[];
  active: string;
  randomGate: Promise<void> | null;
};

function fakeDaemons({ refuseExplore = false } = {}) {
  const fake: Fake = { explores: [], active: 'w1', randomGate: null };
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
      generateMnemonic: async () => {
        await fake.randomGate;
        return { mnemonic: pastedWords };
      },
      exploreSeed: (req) => {
        fake.explores.push(req);
        if (refuseExplore) {
          throw new ConnectError('wallet is locked', Code.FailedPrecondition);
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

function openExplorer() {
  return screen.findByRole('region', { name: 'Seed' });
}

const mnemonicInput = () => screen.getByLabelText<HTMLInputElement>('Mnemonic Seed');
const pathInput = () => screen.getByLabelText<HTMLInputElement>('Derivation Path');
const seedPanel = () => screen.getByRole('region', { name: 'Seed' });

async function pick(item: 'Use Wallet' | 'Random') {
  await waitFor(() => expect(client?.getQueryData(['wallets'])).toBeTruthy());
  fireEvent.click(within(seedPanel()).getByRole('button', { name: item }));
}

function menu(item: string) {
  fireEvent.click(within(seedPanel()).getByRole('button', { name: 'More actions' }));
  fireEvent.click(screen.getByRole('menuitem', { name: item }));
}

function bodyRows() {
  return within(screen.getByRole('list', { name: 'Derived Addresses' })).getAllByRole('listitem');
}

const pageText = (page: number, count: number) => `Page ${page} · ${count} address${count === 1 ? '' : 'es'}`;

describe('HD Wallet Explorer', () => {
  it('opens with the default path and no keys', async () => {
    renderPage();
    await openExplorer();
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
    expect(fake.explores[0]).toMatchObject({ walletId: 'w1', basePath: '', count: 0, mnemonic: '' });

    fireEvent.click(screen.getByRole('button', { name: 'Derive Addresses' }));
    await waitFor(() => expect(bodyRows()).toHaveLength(20));
    expect(fake.explores[1]).toMatchObject({ walletId: 'w1', mnemonic: '', basePath: "m/84'/1'/0'/0", startIndex: 0, count: 20 });
    expect(screen.getByText(pageText(1, 20))).toBeTruthy();
    const first = bodyRows()[0];
    expect(within(first).getByText("m/84'/1'/0'/0/0")).toBeTruthy();
    expect(within(first).getByText('bcrt1q…xxxxxx')).toBeTruthy();
    expect(within(first).getByText('Used')).toBeTruthy();
    expect(within(first).getByText(/0\.0015,0000/)).toBeTruthy();
    expect(within(bodyRows()[1]).getByText('Not used')).toBeTruthy();
    expect(screen.queryByText(wif(0), { exact: false })).toBeNull();
    expect(screen.queryByText(seedHex)).toBeNull();
    expect(screen.queryByText(xprv)).toBeNull();
    expect(within(seedPanel()).getAllByText('••••••')).toHaveLength(2);
    expect(screen.getByText('tpubMASTER')).toBeTruthy();
    expect(screen.getByText('PM8TJcode')).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Show' }));
    expect(screen.getByText(seedHex)).toBeTruthy();
    expect(mnemonicInput().type).toBe('text');
    fireEvent.click(screen.getByRole('button', { name: 'Show Private Keys' }));
    expect(within(bodyRows()[3]).getByText(new RegExp(wif(3)))).toBeTruthy();

    fireEvent.click(within(bodyRows()[3]).getByRole('button'));
    const panel = screen.getByRole('region', { name: "m/84'/1'/0'/0/3" });
    expect(within(panel).getByText(`bcrt1q0003${'x'.repeat(34)}`)).toBeTruthy();
    expect(within(panel).getByText(wif(3))).toBeTruthy();
    fireEvent.click(within(panel).getByRole('button', { name: 'Hide Private Keys' }));
    expect(within(panel).getByText('••••••')).toBeTruthy();
  });

  it('derives a pasted mnemonic, pages, and drops keys when the path changes', async () => {
    const fake = renderPage();
    await openExplorer();
    fireEvent.change(mnemonicInput(), { target: { value: pastedWords } });
    fireEvent.change(pathInput(), { target: { value: "m/84'/1'/1'/0" } });
    fireEvent.click(screen.getByRole('button', { name: 'Derive Addresses' }));
    await waitFor(() => expect(bodyRows()).toHaveLength(20));
    expect(fake.explores[0]).toMatchObject({ mnemonic: pastedWords, walletId: '', basePath: "m/84'/1'/1'/0", startIndex: 0 });
    expect(screen.queryByText('Used')).toBeNull();
    expect(screen.queryByText('Not used')).toBeNull();
    expect(screen.getByRole('button', { name: 'Prev' })).toHaveProperty('disabled', true);

    fireEvent.click(screen.getByRole('button', { name: 'Next' }));
    await screen.findByText(pageText(2, 20));
    expect(fake.explores[1]).toMatchObject({ startIndex: 20, count: 20 });
    expect(within(bodyRows()[0]).getByText("m/84'/1'/1'/0/20")).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Prev' }));
    await screen.findByText(pageText(1, 20));

    fireEvent.change(pathInput(), { target: { value: "m/84'/1'/2'/0" } });
    expect(screen.getByText(pageText(1, 0))).toBeTruthy();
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
    fireEvent.click(within(seedPanel()).getByRole('button', { name: /^XPRIV/ }));
    await waitFor(() => expect(copied).toEqual([xprv]));
    menu('Copy');
    await waitFor(() => expect(copied).toEqual([xprv, pastedWords]));
    fireEvent.click(within(bodyRows()[1]).getByRole('button'));
    const panel = screen.getByRole('region', { name: "m/84'/1'/0'/0/1" });
    fireEvent.click(within(panel).getByRole('button', { name: /^Address/ }));
    await waitFor(() => expect(copied).toEqual([xprv, pastedWords, `bcrt1q0001${'x'.repeat(34)}`]));
  });

  it('fills a random mnemonic and clears it', async () => {
    renderPage();
    await openExplorer();
    await pick('Random');
    await waitFor(() => expect(mnemonicInput().value).toBe(pastedWords));
    menu('Clear');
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

  it('shows the error of a failed derive', async () => {
    renderPage({ refuseExplore: true });
    await openExplorer();
    fireEvent.change(mnemonicInput(), { target: { value: pastedWords } });
    fireEvent.click(screen.getByRole('button', { name: 'Derive Addresses' }));
    expect(await screen.findByText(/^Error deriving keys: wallet is locked$/i)).toBeTruthy();
    expect(screen.queryByRole('list', { name: 'Derived Addresses' })).toBeNull();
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
    for (const secret of ['abandon', seedHex, xprv, wif(0)]) {
      expect(stored).not.toContain(secret);
    }

    fireEvent.click(screen.getByRole('button', { name: 'Toggle page' }));
    await openExplorer();
    expect(mnemonicInput().value).toBe('');
    expect(screen.queryByText(seedHex)).toBeNull();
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
    expect(screen.getByText(pageText(1, 0))).toBeTruthy();
  });
});
