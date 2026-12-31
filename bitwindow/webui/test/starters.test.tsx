import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { StartersPage } from '@/components/starters';
import { BinaryStatusMsgSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/sidechains',
  useSearchParams: () => new URLSearchParams('view=starters'),
}));

const mode = vi.hoisted(() => ({ public: false }));
vi.mock('@/lib/mode', async (original) => {
  const real = await original<typeof import('@/lib/mode')>();
  return {
    ...real,
    get publicMode() {
      return mode.public;
    },
  };
});

const copied: string[] = [];
vi.mock('@/components/ui', async (load) => ({
  ...(await load<typeof import('@/components/ui')>()),
  copyText: async (text: string) => {
    copied.push(text);
  },
}));

afterEach(() => {
  cleanup();
  mode.public = false;
});

const backupText =
  'Your keys are backed up and encrypted with your passkey. Back up your seed words to not lose your money if you lose your passkey.';

const binaries = [
  create(BinaryStatusMsgSchema, { name: 'bitcoind', displayName: 'Bitcoin Core', chainLayer: 1 }),
  create(BinaryStatusMsgSchema, { name: 'thunder', displayName: 'Thunder', chainLayer: 2, slot: 9 }),
  create(BinaryStatusMsgSchema, { name: 'bitnames', displayName: 'BitNames', chainLayer: 2, slot: 2 }),
];

function Seed({ children }: { children: ReactNode }) {
  const queryClient = useQueryClient();
  useState(() => queryClient.setQueryData(keys.binaries, binaries));
  return children;
}

function renderPage(failFirst: boolean) {
  let reads = 0;
  let fail = failFirst;
  const drivechaind = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    service(WalletManagerService, {
      listWallets: () => ({ activeWalletId: 'w1', wallets: [{ id: 'w1', name: 'Main', isStarter: true }] }),
      async *watchWalletData() {
        reads += 1;
        if (fail) {
          fail = false;
          throw new ConnectError('wallet is locked', Code.FailedPrecondition);
        }
        yield {
          wallets: [
            {
              id: 'w1',
              isStarter: true,
              masterMnemonic: 'master words',
              l1Mnemonic: 'l1 words',
              sidechains: [{ slot: 9, mnemonic: 'thunder words' }],
            },
          ],
        };
      },
    });
  });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={createRouterTransport(() => {})}>
      <Seed>
        <StartersPage />
      </Seed>
    </RpcProvider>,
  );
  return { reads: () => reads };
}

const flip = (panel: HTMLElement, name: string) =>
  fireEvent.click(within(within(panel).getByRole('switch', { name })).getByRole('button'));

const confirm = (panel: HTMLElement) => {
  flip(panel, 'I understand that anyone with this seed phrase can steal my funds');
  flip(panel, 'I have verified this is a secure, private environment');
};

describe('StartersPage', () => {
  it('says how the passkey backs up the keys, only in public mode', async () => {
    renderPage(false);
    expect(await screen.findByText('Wallet: Main')).toBeTruthy();
    expect(screen.queryByText(backupText)).toBeNull();
    cleanup();
    mode.public = true;
    renderPage(false);
    expect(await screen.findByText(backupText)).toBeTruthy();
  });

  it('lists the starters by layer with the wallet name', async () => {
    renderPage(false);
    expect(await screen.findByText('Wallet: Main')).toBeTruthy();
    expect(within(screen.getByRole('list', { name: 'Master' })).getByText('Master')).toBeTruthy();
    expect(within(screen.getByRole('list', { name: 'Layer 1' })).getByText('Bitcoin Core')).toBeTruthy();
    const l2 = within(screen.getByRole('list', { name: 'Layer 2' }));
    expect(l2.getByText('Thunder')).toBeTruthy();
    expect(l2.getByText('BitNames')).toBeTruthy();
  });

  it('shows the words only after both confirms, and hides them again', async () => {
    const { reads } = renderPage(true);
    fireEvent.click(await screen.findByRole('button', { name: /^Thunder/ }));
    const panel = screen.getByRole('region', { name: 'Reveal Thunder' });
    expect(within(panel).getByText('Anyone with this seed phrase can steal ALL your funds')).toBeTruthy();
    const reveal = within(panel).getByRole('button', { name: 'Reveal' }) as HTMLButtonElement;
    expect(reveal.disabled).toBe(true);
    confirm(panel);
    expect(reveal.disabled).toBe(false);

    fireEvent.click(reveal);
    expect(await within(panel).findByText('Wallet is locked')).toBeTruthy();
    expect(screen.queryByText('thunder words')).toBeNull();

    fireEvent.click(within(panel).getByRole('button', { name: 'Reveal' }));
    const shown = await screen.findByRole('region', { name: 'Thunder' });
    expect(within(shown).getByText('thunder words')).toBeTruthy();
    expect(reads()).toBe(2);

    fireEvent.click(within(shown).getByRole('button', { name: 'Hide' }));
    const again = screen.getByRole('region', { name: 'Reveal Thunder' });
    expect(within(again).getByRole('switch', { name: verifiedName }).getAttribute('aria-checked')).toBe('false');
  });

  it('marks a starter that does not exist once the wallet is read', async () => {
    renderPage(false);
    fireEvent.click(await screen.findByRole('button', { name: /^Master/ }));
    const panel = screen.getByRole('region', { name: 'Reveal Master' });
    confirm(panel);
    fireEvent.click(within(panel).getByRole('button', { name: 'Reveal' }));
    await screen.findByText('master words');
    const l2 = within(screen.getByRole('list', { name: 'Layer 2' }));
    await waitFor(() => expect(l2.getByText('No starter generated')).toBeTruthy());
  });

  it('drops the words when the panel closes and reads the wallet again at the next reveal', async () => {
    const { reads } = renderPage(false);
    fireEvent.click(await screen.findByRole('button', { name: /^Master/ }));
    confirm(screen.getByRole('region', { name: 'Reveal Master' }));
    fireEvent.click(within(screen.getByRole('region', { name: 'Reveal Master' })).getByRole('button', { name: 'Reveal' }));
    const shown = await screen.findByRole('region', { name: 'Master' });
    fireEvent.click(within(shown).getByRole('button', { name: 'Close' }));
    await waitFor(() => expect(screen.queryByText('master words')).toBeNull());

    fireEvent.click(screen.getByRole('button', { name: /^Master/ }));
    const again = screen.getByRole('region', { name: 'Reveal Master' });
    confirm(again);
    fireEvent.click(within(again).getByRole('button', { name: 'Reveal' }));
    expect(await screen.findByText('master words')).toBeTruthy();
    expect(reads()).toBe(2);
  });

  it('copies the words after both confirms', async () => {
    renderPage(false);
    fireEvent.click(await screen.findByRole('button', { name: /^Bitcoin Core/ }));
    const panel = screen.getByRole('region', { name: 'Reveal Bitcoin Core' });
    confirm(panel);
    fireEvent.click(within(panel).getByRole('button', { name: 'Copy' }));
    await waitFor(() => expect(copied).toEqual(['l1 words']));
    expect(await within(panel).findByRole('button', { name: 'Copied' })).toBeTruthy();
  });
});

const verifiedName = 'I have verified this is a secure, private environment';
