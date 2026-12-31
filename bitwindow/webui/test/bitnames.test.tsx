import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { create, toBinary } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { createRouterTransport } from '@connectrpc/connect';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, beforeAll, describe, expect, it, vi } from 'vitest';
import { BitNamesPage, NicknameGuide } from '@/components/bitnames';
import { GettingStarted } from '@/components/getting-started';
import { HomePanelsProvider } from '@/components/home-panels';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BinaryStatusMsgSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { type TransactionEntry, TransactionEntrySchema, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { BitNameRegistrationState, BitNameSchema, type Paymail, PaymailSchema } from '@/gen/web/v1/bitnames_pb';
import { WalletSeedSchema } from '@/gen/web/v1/wallet_data_pb';
import type { Claim } from '@/lib/bitnames';
import { encodeEnvelope, messagePayload, paymentsPeer, signedText } from '@/lib/bitnames-chat';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import { formatDepositAddress } from '@/lib/sidechains';
import { bitnamesAddressText } from '@/lib/wallet/browser-bitnames';
import { toHex } from '@/lib/wallet/bytes';
import type { BitNamesWallet, SentMessage } from '@/lib/wallet/types';
import { bitnamesAddresses, bitnamesNameHash, bitnamesSignMessage, loadWalletCore } from '@/lib/wallet-core';
import type { DepositOutputs } from '@/lib/wallet-hooks';

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=bitnames'),
}));

const own = new Uint8Array(20).fill(1);
const other = new Uint8Array(20).fill(2);

const carol: Claim = {
  name: 'carol',
  keyIndex: 1,
  reservationTxid: 'cc'.repeat(32),
  registrationTxid: 'dd'.repeat(32),
  registrationTx: new Uint8Array([1]),
  feeSats: 1000n,
  reservedAt: 1_700_000_000,
};

const world = vi.hoisted(() => ({
  claims: [] as Claim[],
  names: [] as { nameHash: string; owner: string; confirmed: boolean }[],
  records: new Map<string, unknown>(),
  gates: new Map<string, Promise<void>>(),
  claim: vi.fn(),
  plain: new Map<string, string>(),
  paymail: [] as Paymail[],
  sent: [] as SentMessage[],
  confirmed: new Set<string>(),
  sendMessage: vi.fn(),
  update: vi.fn(),
  commitmentReads: [] as string[],
  balance: { confirmedSats: 5_000_000n, pendingSats: 0n, maturingSats: 0n },
  l1: [] as TransactionEntry[],
  deposits: null as DepositOutputs | null,
}));

function wallet(): BitNamesWallet {
  return {
    ownerHexes: () => new Set([toHex(own)]),
    balance: async () => world.balance,
    receiveAddress: vi.fn(),
    names: () => world.names,
    claims: () => world.claims,
    claim: world.claim,
    sendRegistration: vi.fn(async () => {}),
    release: vi.fn(),
    send: vi.fn(),
    update: world.update,
    withdraw: vi.fn(),
    decrypt: (_owner, memo) => world.plain.get(toHex(memo)),
    sendMessage: world.sendMessage,
    sentMessages: () => world.sent,
    confirmedTxids: async () => world.confirmed,
  };
}

const state = { status: 'open', wallet: { bitnames: wallet() } };

const session = {
  subscribe: () => () => {},
  snapshot: () => state,
  bitnames: {
    getBitName: async (req: { nameHash: Uint8Array }) => {
      await world.gates.get(toHex(req.nameHash));
      return {
      bitname: world.records.get(toHex(req.nameHash)),
      bitnamesTip: { height: 100 },
      l1Tip: { height: 1000 },
      };
    },
    getBitNameRegistrations: async (req: { reservationTxids: Uint8Array[] }) => ({
      registrations: req.reservationTxids.map((t) => ({ reservationTxid: t, state: BitNameRegistrationState.WAITING, reservationHeight: 99 })),
      bitnamesTip: { height: 100 },
      l1Tip: { height: 1000 },
    }),
    getBitNamesStats: async () => ({ pendingCount: 12, registered24hCount: 48 }),
    listBitNames: async () => ({ bitnames: [world.records.get(toHex(bitnamesNameHash('satoshi')))].filter(Boolean) }),
    listBitNamesPaymail: async () => ({ paymail: world.paymail, l1Tip: { height: 1000 } }),
    readBitNameCommitment: async (req: { address: string }) => {
      world.commitmentReads.push(req.address);
      return { commitment: new Uint8Array(32).fill(5), socketAddrV4: '203.0.113.7:6002', socketAddrV6: '' };
    },
    listBitNamesBlocks: async () => ({
      mempoolPendingCount: 3,
      mempoolFeeSats: 420n,
      blocks: [{ height: 5002, registeredCount: 4, feeSats: 1260n }],
    }),
  },
};

vi.mock('@/lib/rpc', async (original) => ({ ...(await original<typeof import('@/lib/rpc')>()), usePublicSession: () => session }));
vi.mock('@/components/sidechain-move', () => ({
  MovePanel: ({ slot }: { slot: number | null }) => <section aria-label="Peg">{`slot ${slot}`}</section>,
}));
vi.mock('@/lib/labels', () => ({ useTransactionNotes: () => ({ walletId: undefined }) }));
vi.mock('@/lib/wallet-hooks', async (original) => ({
  ...(await original<typeof import('@/lib/wallet-hooks')>()),
  useDepositOutputs: () => world.deposits,
}));
vi.mock('@/lib/phone', () => ({ usePhone: () => false }));
vi.mock('@/lib/core-network', () => ({ useExplorer: () => undefined }));
vi.mock('@/components/faucet', () => ({ useGetCoins: () => ({ shown: false, claiming: false, claim: vi.fn() }) }));

beforeAll(async () => {
  await loadWalletCore(await readFile(join(__dirname, '../src/gen/wallet-core/wallet_core_bg.wasm')));
});

afterEach(() => {
  cleanup();
  push.mockReset();
  world.claims = [];
  world.names = [];
  world.records.clear();
  world.gates.clear();
  world.claim.mockReset();
  world.plain.clear();
  world.paymail = [];
  world.sent = [];
  world.confirmed = new Set();
  world.sendMessage.mockReset();
  world.update.mockReset();
  world.commitmentReads = [];
  world.balance = { confirmedSats: 5_000_000n, pendingSats: 0n, maturingSats: 0n };
  world.l1 = [];
  world.deposits = null;
  window.localStorage.clear();
});

const node = createRouterTransport(({ service }) => {
  service(OrchestratorService, {
    getDatadirNetwork: () => ({ selectedId: 'regtest' }),
  });
  service(WalletManagerService, {
    listTransactions: () => ({ transactions: world.l1 }),
  });
  service(BitwindowdService, {
    listBlocks: () => ({
      recentBlocks: Array.from({ length: 30 }, (_, i) => ({ height: 1000 - i, blockTime: { seconds: BigInt(2_000_000 - i * 246) } })),
    }),
  });
});

function withQueries(children: ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  client.setQueryData(keys.binaries, [create(BinaryStatusMsgSchema, { name: 'bitnames', displayName: 'BitNames', slot: 2, connected: true })]);
  return (
    <RpcProvider transport={node} bitwindowdTransport={node}>
      <QueryClientProvider client={client}>{children}</QueryClientProvider>
    </RpcProvider>
  );
}

function bitname(name: string, owner: Uint8Array, paymailFeeSats?: bigint, encryptionXpubkey?: Uint8Array) {
  return create(BitNameSchema, {
    nameHash: bitnamesNameHash(name),
    plaintextName: name,
    owner,
    registeredHeight: 90,
    reservationL1Height: 500,
    data: { paymailFeeSats, encryptionXpubkey },
  });
}

describe('BitNames Home', () => {
  it('shows the balance and pegs from the Hero', async () => {
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: false }} />));
    expect(await screen.findByText('0.0500,0000 ECX')).toBeTruthy();
    for (const label of ['Send', 'Receive', 'Get nickname', 'Messaging']) {
      expect(screen.getAllByText(label).length).toBeGreaterThan(0);
    }
    fireEvent.click(screen.getByText('Peg'));
    expect((await screen.findByRole('region', { name: 'Peg' })).textContent).toBe('slot 2');
  });

  it('shows your nicknames, the explorer tiles and all BitNames', async () => {
    world.claims = [carol];
    const alice = toHex(bitnamesNameHash('alice'));
    world.names = [{ nameHash: alice, owner: toHex(own), confirmed: true }];
    world.records.set(alice, bitname('alice', own, 1000n));
    world.records.set(toHex(bitnamesNameHash('satoshi')), bitname('satoshi', other));
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: false }} />));
    expect(await screen.findByText('carol')).toBeTruthy();
    expect(screen.getByText('Confirming')).toBeTruthy();
    expect(screen.getByText('1/2')).toBeTruthy();
    expect(screen.getByText('1 000 sats')).toBeTruthy();
    expect(screen.getByText('postage')).toBeTruthy();
    expect(await screen.findByText('12')).toBeTruthy();
    expect(screen.getByText('registered in last 24H')).toBeTruthy();
    expect(screen.getByText('All BitNames')).toBeTruthy();

    fireEvent.click(screen.getByText('carol'));
    expect(await screen.findByText('Registering carol')).toBeTruthy();
    expect(screen.getByText('2 000 sats')).toBeTruthy();
    fireEvent.click(screen.getByText('Why is this taking time?'));
    expect(await screen.findByText(/oldest claim wins/)).toBeTruthy();
  });

  it('finds a free name and claims it with a postage of 1 000 sats', async () => {
    world.claim.mockResolvedValue(carol);
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: true }} />));
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'dave' } });
    expect(await screen.findByText('dave is available')).toBeTruthy();
    fireEvent.click(screen.getByText('Get nickname', { selector: 'button' }));
    await waitFor(() => expect(world.claim).toHaveBeenCalledWith('dave', 1000n, 1000n));
  });

  async function openPostage() {
    world.claim.mockResolvedValue(carol);
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: true }} />));
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'dave' } });
    expect(await screen.findByText('dave is available')).toBeTruthy();
    expect(screen.getByText('Postage fee')).toBeTruthy();
    expect(screen.getByText('1 000 sats')).toBeTruthy();
    fireEvent.click(screen.getByText('Postage fee'));
    expect(await screen.findByText('Postage is the amount other people must pay you for sending you a message.')).toBeTruthy();
    expect((screen.getByLabelText('Postage in sats') as HTMLInputElement).value).toBe('1000');
    expect(screen.queryByLabelText('Close')).toBeNull();
  }

  const done = () => screen.getByText('Done', { selector: 'button' }) as HTMLButtonElement;

  it('claims with the postage the user sets in the Postage fee step', async () => {
    await openPostage();
    fireEvent.change(screen.getByLabelText('Postage in sats'), { target: { value: '2 500' } });
    fireEvent.click(done());
    expect(await screen.findByText('2 500 sats')).toBeTruthy();
    fireEvent.click(screen.getByText('Get nickname', { selector: 'button' }));
    await waitFor(() => expect(world.claim).toHaveBeenCalledWith('dave', 1000n, 2500n));
  });

  it('claims with no postage when the user empties the field', async () => {
    await openPostage();
    fireEvent.change(screen.getByLabelText('Postage in sats'), { target: { value: '' } });
    fireEvent.click(done());
    expect(await screen.findByText('dave is available')).toBeTruthy();
    expect(screen.queryByText('1 000 sats')).toBeNull();
    fireEvent.click(screen.getByText('Get nickname', { selector: 'button' }));
    await waitFor(() => expect(world.claim).toHaveBeenCalledWith('dave', 1000n, undefined));
  });

  it('disables Done for a postage that is not a number', async () => {
    await openPostage();
    fireEvent.change(screen.getByLabelText('Postage in sats'), { target: { value: '12a' } });
    expect(done().disabled).toBe(true);
    fireEvent.change(screen.getByLabelText('Postage in sats'), { target: { value: '12' } });
    expect(done().disabled).toBe(false);
  });

  it('shows a free name with a green check', async () => {
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: true }} />));
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'dave' } });
    const title = await screen.findByText('dave is available');
    expect(title.parentElement?.previousElementSibling?.className).toContain('bg-positive');
  });

  it('keeps the last result while the next name loads, and a tap then claims nothing', async () => {
    let open: () => void = () => {};
    world.gates.set(
      toHex(bitnamesNameHash('davey')),
      new Promise<void>((resolve) => {
        open = resolve;
      }),
    );
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: true }} />));
    const field = screen.getByLabelText('Name');
    fireEvent.change(field, { target: { value: 'dave' } });
    expect(await screen.findByText('dave is available')).toBeTruthy();
    fireEvent.change(field, { target: { value: 'davey' } });
    await new Promise((r) => setTimeout(r, 400));
    expect(screen.getByText('dave is available')).toBeTruthy();
    fireEvent.click(screen.getByText('Get nickname', { selector: 'button' }));
    expect(world.claim).not.toHaveBeenCalled();
    open();
    expect(await screen.findByText('davey is available')).toBeTruthy();
    expect(screen.queryByText('dave is available')).toBeNull();
  });

  it('clears the result when the field is empty', async () => {
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: true }} />));
    const field = screen.getByLabelText('Name');
    fireEvent.change(field, { target: { value: 'dave' } });
    expect(await screen.findByText('dave is available')).toBeTruthy();
    fireEvent.change(field, { target: { value: '' } });
    expect(screen.queryByText('dave is available')).toBeNull();
    expect(screen.queryByText('Get nickname', { selector: 'button' })).toBeNull();
  });

  it('asks for a peg when the BitNames wallet cannot pay the claim', async () => {
    world.balance = { confirmedSats: 1_999n, pendingSats: 0n, maturingSats: 0n };
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: true }} />));
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'dave' } });
    expect(await screen.findByText('dave is available')).toBeTruthy();
    expect(await screen.findByText('BitNames wallet is empty')).toBeTruthy();
    expect(screen.getByText('A nickname costs 2 000 sats. Peg ECX from eCash to BitNames first.')).toBeTruthy();
    expect(screen.queryByText('Get nickname', { selector: 'button' })).toBeNull();
    fireEvent.click(screen.getByText('Peg ECX', { selector: 'button' }));
    expect((await screen.findByRole('region', { name: 'Peg' })).textContent).toBe('slot 2');
    expect(world.claim).not.toHaveBeenCalled();
  });

  it('waits for a peg in the L1 mempool to an own BitNames address', async () => {
    world.balance = { confirmedSats: 0n, pendingSats: 0n, maturingSats: 0n };
    world.l1 = [
      create(TransactionEntrySchema, {
        txid: 'p'.repeat(64),
        category: 'send',
        amountSats: -1_000_000n,
        confirmations: 0,
        sidechainDeposit: { slot: 2, destination: formatDepositAddress(bitnamesAddressText(own), 2) },
      }),
    ];
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: true }} />));
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'dave' } });
    expect(await screen.findByText('Waiting for your peg')).toBeTruthy();
    expect(screen.queryByText('BitNames wallet is empty')).toBeNull();
  });

  it('waits for a maturing peg with a dim Get nickname', async () => {
    world.balance = { confirmedSats: 0n, pendingSats: 0n, maturingSats: 1_000_000n };
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: true }} />));
    expect(await screen.findByText('0.0100,0000 ECX maturing')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'dave' } });
    expect(await screen.findByText('Waiting for your peg')).toBeTruthy();
    expect(screen.getByText('Your ECX is ready to spend after 50 eCash blocks.')).toBeTruthy();
    expect(screen.queryByText('BitNames wallet is empty')).toBeNull();
    const button = screen.getByText('Get nickname', { selector: 'button' }) as HTMLButtonElement;
    expect(button.disabled).toBe(true);
    fireEvent.click(button);
    expect(world.claim).not.toHaveBeenCalled();
  });

  it('shows a maturing deposit in a card in place of the maturing line, and opens its receipt', async () => {
    world.balance = { confirmedSats: 0n, pendingSats: 0n, maturingSats: 100_000_000n };
    world.deposits = { outputs: [{ txid: 'ab'.repeat(32), valueSats: 100_000_000n, spendableL1Height: 1046 }], l1Tip: 1000 };
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: false }} />));
    expect(await screen.findByText('Deposit maturing')).toBeTruthy();
    expect(await screen.findByText('1.0000,0000 ECX ready in 46 blocks (about 3 h)')).toBeTruthy();
    expect(screen.queryByText(/ECX maturing$/)).toBeNull();
    fireEvent.click(screen.getByText('Deposit maturing'));
    const history = await screen.findByRole('list', { name: 'History' });
    expect(history.textContent).toContain('Maturing46 blocks left');
  });

  it('shows a card for each maturing deposit, the first to mature first, and no maturing line', async () => {
    world.balance = { confirmedSats: 0n, pendingSats: 0n, maturingSats: 300_000_000n };
    world.deposits = {
      outputs: [
        { txid: 'ab'.repeat(32), valueSats: 100_000_000n, spendableL1Height: 1049 },
        { txid: 'cd'.repeat(32), valueSats: 200_000_000n, spendableL1Height: 1001 },
      ],
      l1Tip: 1000,
    };
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: false }} />));
    expect(await screen.findAllByText('Deposit maturing')).toHaveLength(2);
    await waitFor(() => expect(screen.getAllByText(/ready in/)[0].textContent).toContain('about 4 min'));
    const lines = screen.getAllByText(/ready in/).map((e) => e.textContent);
    expect(lines).toEqual(['2.0000,0000 ECX ready in 1 block (about 4 min)', '1.0000,0000 ECX ready in 49 blocks (about 3 h)']);
    expect(screen.queryByText(/ECX maturing$/)).toBeNull();
  });

  it('keeps the maturing line with no maturing deposit output', async () => {
    world.balance = { confirmedSats: 0n, pendingSats: 0n, maturingSats: 100_000_000n };
    world.deposits = { outputs: [{ txid: 'ab'.repeat(32), valueSats: 100_000_000n, spendableL1Height: 990 }], l1Tip: 1000 };
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: false }} />));
    expect(await screen.findByText('1.0000,0000 ECX maturing')).toBeTruthy();
    expect(screen.queryByText('Deposit maturing')).toBeNull();
  });

  it('shows a taken name with its postage', async () => {
    world.records.set(toHex(bitnamesNameHash('satoshi')), bitname('satoshi', other, 500n));
    render(withQueries(<BitNamesPage view={{ kind: 'home', find: true }} />));
    fireEvent.change(screen.getByLabelText('Name'), { target: { value: 'satoshi' } });
    expect(await screen.findByText('satoshi is taken')).toBeTruthy();
    expect(screen.getByText('500 sats')).toBeTruthy();
    fireEvent.click(screen.getByText('Send message'));
    expect(push).toHaveBeenCalledWith('/chain?name=bitnames&tab=messages&peer=satoshi');
  });

  it('lists the blocks', async () => {
    render(withQueries(<BitNamesPage view={{ kind: 'blocks' }} />));
    expect(await screen.findByText('3 pending BitNames')).toBeTruthy();
    expect(screen.getByText('5 002')).toBeTruthy();
    expect(screen.getByText('1 260 sats')).toBeTruthy();
  });
});

describe('Getting started', () => {
  const panels = { show: vi.fn(), manageTopics: vi.fn() };
  const home = () =>
    render(
      withQueries(
        <HomePanelsProvider value={panels}>
          <GettingStarted />
        </HomePanelsProvider>,
      ),
    );

  it('shows three cards, and hides each one that the user closes', async () => {
    panels.show.mockReset();
    home();
    expect(await screen.findByText('Claim your nickname')).toBeTruthy();
    expect(screen.queryByText('Get test coins')).toBeNull();
    fireEvent.click(screen.getByText('Claim your nickname'));
    expect(panels.show).toHaveBeenCalledTimes(1);
    const closes = screen.getAllByLabelText('Close');
    expect(closes).toHaveLength(3);
    fireEvent.click(closes[0]);
    expect(panels.show).toHaveBeenCalledTimes(1);
    expect(screen.queryByText('Claim your nickname')).toBeNull();
    expect(screen.getByText('Getting started')).toBeTruthy();
    cleanup();
    home();
    expect(await screen.findByText('Save recovery words')).toBeTruthy();
    expect(screen.queryByText('Claim your nickname')).toBeNull();
    for (const close of screen.getAllByLabelText('Close')) {
      fireEvent.click(close);
    }
    expect(panels.show).toHaveBeenCalledTimes(1);
    expect(screen.queryByText('Getting started')).toBeNull();
    cleanup();
    home();
    await new Promise((r) => setTimeout(r, 50));
    expect(screen.queryByText('Getting started')).toBeNull();
  });

  it('shows the deposit step of the nickname card by the BitNames coins', async () => {
    world.balance = { confirmedSats: 0n, pendingSats: 0n, maturingSats: 0n };
    home();
    expect(await screen.findByText('Deposit to BitNames first')).toBeTruthy();
    cleanup();
    world.balance = { confirmedSats: 0n, pendingSats: 0n, maturingSats: 100_000_000n };
    world.deposits = { outputs: [{ txid: 'ab'.repeat(32), valueSats: 100_000_000n, spendableL1Height: 1046 }], l1Tip: 1000 };
    home();
    expect(await screen.findByText('Coins ready in 46 blocks')).toBeTruthy();
    cleanup();
    world.balance = { confirmedSats: 5_000_000n, pendingSats: 0n, maturingSats: 0n };
    world.deposits = null;
    home();
    expect(await screen.findByText('Your name on BitNames')).toBeTruthy();
  });

  it('hides while the wallet has a nickname', async () => {
    const alice = toHex(bitnamesNameHash('alice'));
    world.names = [{ nameHash: alice, owner: toHex(own), confirmed: true }];
    world.records.set(alice, bitname('alice', own));
    home();
    await new Promise((r) => setTimeout(r, 50));
    expect(screen.queryByText('Getting started')).toBeNull();
  });
});

const seed = () =>
  toBinary(
    WalletSeedSchema,
    create(WalletSeedSchema, { mnemonic: 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about' }),
  );

/** Alice is a nickname of the wallet with 500 sats postage. Bob signs with key 0 of the test seed. */
function chatWorld() {
  const alice = toHex(bitnamesNameHash('alice'));
  world.names = [{ nameHash: alice, owner: toHex(own), confirmed: true }];
  world.records.set(alice, bitname('alice', own, 500n, new Uint8Array(64).fill(7)));
  const bobOwner = bitnamesAddresses(seed(), 0, 1)[0];
  world.records.set(toHex(bitnamesNameHash('bob')), bitname('bob', bobOwner, 500n, new Uint8Array(64).fill(8)));
  world.records.set(toHex(bitnamesNameHash('carl')), bitname('carl', other, undefined, new Uint8Array(64).fill(9)));
}

function receive(text: string, sats: bigint) {
  const p = messagePayload(toHex(bitnamesNameHash('bob')), toHex(bitnamesNameHash('alice')), text);
  const auth = bitnamesSignMessage(seed(), 0, signedText(p));
  const memo = new Uint8Array([world.paymail.length + 1]);
  world.plain.set(toHex(memo), encodeEnvelope({ ...p, key: auth.verifying_key, signature: auth.signature }));
  world.paymail.push({
    txid: new Uint8Array(32).fill(world.paymail.length + 1),
    vout: 0,
    address: own,
    valueSats: sats,
    memo,
    time: timestampFromDate(new Date()),
  } as Paymail);
}

describe('BitNames messages', () => {
  it('asks for a nickname first', async () => {
    render(withQueries(<BitNamesPage view={{ kind: 'messages', peer: null }} />));
    expect(await screen.findByText('No nickname yet')).toBeTruthy();
    fireEvent.click(screen.getByText('Claim your nickname'));
    expect(push).toHaveBeenCalledWith('/chain?name=bitnames&find=1');
  });

  it('shows the empty inbox', async () => {
    chatWorld();
    render(withQueries(<BitNamesPage view={{ kind: 'messages', peer: null }} />));
    expect(await screen.findByText('No messages yet')).toBeTruthy();
    expect(screen.getByText('Private messages sent to your nickname appear here.')).toBeTruthy();
  });

  it('lists a chat with its unread count, then opens it', async () => {
    chatWorld();
    receive('Here is my share, thanks for covering.', 15_000n);
    world.sent = [{ txid: 'ee'.repeat(32), recipient: 'bob', text: 'Got it, thanks.', amountSats: 500n, sentAt: Math.floor(Date.now() / 1000) - 60 }];
    render(withQueries(<BitNamesPage view={{ kind: 'messages', peer: null }} />));
    expect(await screen.findByText('Here is my share, thanks for covering.')).toBeTruthy();
    expect(screen.getByText('1')).toBeTruthy();
    cleanup();

    render(withQueries(<BitNamesPage view={{ kind: 'messages', peer: 'bob' }} />));
    expect(await screen.findByLabelText('Message')).toBeTruthy();
    expect(await screen.findByText('15 000 sats')).toBeTruthy();
    expect(screen.getByText('Today')).toBeTruthy();
    expect(screen.getAllByText('Got it, thanks.').length).toBeGreaterThan(0);
    expect(screen.queryByText('500 sats')).toBeNull();
  });

  it('sends with the postage, and offers Try again after a failure', async () => {
    chatWorld();
    world.sendMessage.mockRejectedValue(new Error('broadcast failed'));
    render(withQueries(<BitNamesPage view={{ kind: 'messages', peer: 'bob' }} />));
    expect(await screen.findByText(/Postage 500 sats, network fee/)).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Message'), { target: { value: 'Let me know what time.' } });
    fireEvent.click(screen.getByLabelText('Send'));
    await waitFor(() => expect(world.sendMessage).toHaveBeenCalled());
    expect(world.sendMessage.mock.calls[0][0]).toMatchObject({
      from: { name: 'alice' },
      to: { name: 'bob' },
      text: 'Let me know what time.',
      amountSats: 500n,
    });
    expect(await screen.findByText('Failed to send')).toBeTruthy();
    world.sendMessage.mockResolvedValue({});
    fireEvent.click(screen.getByText('Try again'));
    await waitFor(() => expect(world.sendMessage).toHaveBeenCalledTimes(2));
  });

  it('adds sats only at or above the postage', async () => {
    chatWorld();
    render(withQueries(<BitNamesPage view={{ kind: 'messages', peer: 'bob' }} />));
    await screen.findByText(/Postage 500 sats/);
    fireEvent.click(screen.getByLabelText('Amount'));
    fireEvent.change(screen.getByLabelText('Message'), { target: { value: 'hi' } });
    fireEvent.change(screen.getByRole('textbox', { name: 'Amount' }), { target: { value: '100' } });
    expect((await screen.findByRole('alert')).textContent).toBe('Must be at least 500 sats to cover postage.');
    fireEvent.click(screen.getByLabelText('Send'));
    expect(world.sendMessage).not.toHaveBeenCalled();
    fireEvent.change(screen.getByRole('textbox', { name: 'Amount' }), { target: { value: '15 000' } });
    fireEvent.click(screen.getByLabelText('Send'));
    await waitFor(() => expect(world.sendMessage.mock.calls[0]?.[0]).toMatchObject({ amountSats: 15_000n }));
  });

  it('checks the To name of a new message', async () => {
    chatWorld();
    render(withQueries(<BitNamesPage view={{ kind: 'messages', peer: null }} />));
    fireEvent.click(await screen.findByText('New message'));
    const to = await screen.findByLabelText('To');
    fireEvent.change(to, { target: { value: 'bobb' } });
    expect(await screen.findByText('Nickname bobb not found.')).toBeTruthy();
    fireEvent.change(to, { target: { value: 'carl' } });
    expect(await screen.findByText('No postage set, so carl cannot receive messages.')).toBeTruthy();
    fireEvent.change(to, { target: { value: 'bob' } });
    expect(await screen.findByText('Nickname found, 500 sats postage.')).toBeTruthy();
  });

  it('offers Send message on the page of another nickname', async () => {
    chatWorld();
    render(withQueries(<BitNamesPage view={{ kind: 'name', nameHash: toHex(bitnamesNameHash('bob')) }} />));
    fireEvent.click(await screen.findByText('Send message'));
    expect(push).toHaveBeenCalledWith('/chain?name=bitnames&tab=messages&peer=bob');
    expect(await screen.findByRole('button', { name: 'Pay with eCash' })).toBeTruthy();
  });

  it('offers no L1 pay on the page of a nickname of the wallet', async () => {
    chatWorld();
    render(withQueries(<BitNamesPage view={{ kind: 'name', nameHash: toHex(bitnamesNameHash('alice')) }} />));
    expect(await screen.findByText('Owner')).toBeTruthy();
    expect(screen.queryByRole('button', { name: /^Pay with/ })).toBeNull();
  });

  it('shows an L1 payment in its own chat with no text, waiting until 50 L1 blocks', async () => {
    chatWorld();
    const now = timestampFromDate(new Date());
    world.paymail = [
      create(PaymailSchema, { txid: new Uint8Array(32).fill(4), address: own, valueSats: 15_000n, time: now, deposit: true, depositL1Height: 988 }),
    ];
    render(withQueries(<BitNamesPage view={{ kind: 'messages', peer: null }} />));
    expect(await screen.findByText('eCash payments')).toBeTruthy();
    expect(screen.getByText('Payment received')).toBeTruthy();
    cleanup();

    render(withQueries(<BitNamesPage view={{ kind: 'messages', peer: paymentsPeer }} />));
    expect(await screen.findByText('15 000 sats')).toBeTruthy();
    expect(screen.getByText('Waiting (12 of 50 blocks)')).toBeTruthy();
    expect(screen.getByText('You cannot reply because the payer is unknown.')).toBeTruthy();
    expect(screen.queryByLabelText('Message')).toBeNull();
  });
});

describe('BitNames Advanced', () => {
  it('offers no Advanced before the name is final, because the node refuses to spend it', async () => {
    chatWorld();
    const alice = toHex(bitnamesNameHash('alice'));
    world.records.set(alice, { ...bitname('alice', own, 500n, new Uint8Array(64).fill(7)), reservationL1Height: 900 });
    render(withQueries(<BitNamesPage view={{ kind: 'name', nameHash: alice }} />));
    expect(await screen.findByText('Final in ~3 days')).toBeTruthy();
    expect(screen.queryByText('Advanced')).toBeNull();
  });

  it('commits to the record the domain serves', async () => {
    chatWorld();
    world.update.mockResolvedValue('ff'.repeat(32));
    render(withQueries(<BitNamesPage view={{ kind: 'name', nameHash: toHex(bitnamesNameHash('alice')) }} />));
    fireEvent.click(await screen.findByText('Advanced'));
    fireEvent.change(await screen.findByLabelText('Domain'), { target: { value: 'example.com' } });
    fireEvent.click(screen.getByText('Save changes'));
    await waitFor(() => expect(world.update).toHaveBeenCalled());
    expect(world.commitmentReads).toEqual(['example.com:6002']);
    expect(world.update.mock.calls[0][1]).toMatchObject({
      commitment: { set: new Uint8Array(32).fill(5) },
      socketAddrV4: { set: '203.0.113.7:6002' },
      socketAddrV6: 'retain',
    });
  });
});

describe('NicknameGuide', () => {
  const guide = () => {
    const actions = { onClose: vi.fn(), onFind: vi.fn(), onDeposit: vi.fn() };
    render(withQueries(<NicknameGuide {...actions} />));
    return actions;
  };

  it('asks for a deposit while BitNames has no coins and no deposit waits', async () => {
    world.balance = { confirmedSats: 0n, pendingSats: 0n, maturingSats: 0n };
    const actions = guide();
    expect(await screen.findByText('A small amount from L1 covers the fee')).toBeTruthy();
    expect(screen.getByText('How it works')).toBeTruthy();
    expect(screen.getByText('Search available names and pick yours').closest('.opacity-50')).toBeTruthy();
    fireEvent.click(screen.getByText('Deposit to BitNames', { selector: 'button' }));
    expect(actions.onDeposit).toHaveBeenCalled();
    expect(screen.queryByText('Find a nickname')).toBeNull();
  });

  it('shows the blocks until a maturing deposit is ready', async () => {
    world.balance = { confirmedSats: 0n, pendingSats: 0n, maturingSats: 100_000_000n };
    world.deposits = { outputs: [{ txid: 'ab'.repeat(32), valueSats: 100_000_000n, spendableL1Height: 1001 }], l1Tip: 1000 };
    const actions = guide();
    expect(await screen.findByText(/^1\.0000,0000 ECX ready in 1 block \(about \d+ min\)$/)).toBeTruthy();
    expect(screen.getByText('Search available names and pick yours').closest('.opacity-50')).toBeTruthy();
    fireEvent.click(screen.getByText('Find a nickname', { selector: 'button' }));
    expect(actions.onFind).toHaveBeenCalled();
  });

  it('shows the coins on BitNames with a check, and a step 2 at full opacity', async () => {
    const actions = guide();
    expect(await screen.findByText('0.0500,0000 ECX ready on BitNames')).toBeTruthy();
    expect(screen.queryByText('1')).toBeNull();
    expect(screen.getByText('Search available names and pick yours').closest('.opacity-50')).toBeNull();
    fireEvent.click(screen.getByText('Find a nickname', { selector: 'button' }));
    expect(actions.onFind).toHaveBeenCalled();
  });
});
