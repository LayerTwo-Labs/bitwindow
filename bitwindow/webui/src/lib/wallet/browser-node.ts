import { create, type DescMethod, type DescService, type MessageInitShape } from '@bufbuild/protobuf';
import { timestampNow } from '@bufbuild/protobuf/wkt';
import {
  Code,
  ConnectError,
  type ConnectRouter,
  createRouterTransport,
  type HandlerContext,
  type Interceptor,
  type ServiceImpl,
  type Transport,
} from '@connectrpc/connect';
import { BitcoinService } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { BitnamesService } from '@/gen/bitnames/v1/bitnames_pb';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { CoinShiftService } from '@/gen/coinshift/v1/coinshift_pb';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import {
  type BinaryStatusMsgSchema,
  BinaryType,
  type GetSyncStatusResponse,
  OrchestratorService,
} from '@/gen/orchestrator/v1/orchestrator_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { UtilsService } from '@/gen/utils/v1/utils_pb';
import { CoinSelectionStrategy, WalletService } from '@/gen/wallet/v1/wallet_pb';
import {
  CoinOrder,
  DecodedForm,
  MnemonicKind,
  NodeMode,
  type SendDeposit,
  type UnspentOutput,
  type UnspentOutputSchema,
  WalletManagerService,
  WalletState,
  WalletType,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { type UserDataItem, UserDataItemSchema } from '@/gen/web/v1/user_data_pb';
import { chainInMode, gatewayUrl, publicChains, type WebSidechain } from '@/lib/mode';
import { chainOfSlot, sideFeeSats } from '@/lib/sidechains';
import { forwardBalanceSats } from '@/lib/solana';
import { nodeSwaps } from '@/lib/wallet/browser-coinshift';
import { newsNode } from '@/lib/wallet/browser-news';
import { autoRevealKey, truthcoinNode } from '@/lib/wallet/browser-truthcoin';
import { calculateMerkleTree, convert } from '@/lib/wallet/browser-utils';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import { decodeRawTransaction, type OutputOwner } from '@/lib/wallet/decode';
import type { PublicSession } from '@/lib/wallet/public-session';
import type { BrowserWalletApi, ChainId, L1SendRequest, WalletUtxo } from '@/lib/wallet/types';
import { loadWalletCore, mnemonicFromEntropy, mnemonicValidate } from '@/lib/wallet-core';
import { importedSeed } from '@/lib/wallet-setup';

type Methods<S extends DescService> = Extract<keyof S['method'], string>;
type Impl<S extends DescService, M> = Pick<ServiceImpl<S>, M & keyof ServiceImpl<S>>;

function served<S extends DescService, const M extends readonly Methods<S>[]>(service: S, methods: M) {
  return { service, methods };
}

/** The node procedures that the browser wallet answers in public mode, by service. */
export const browserNodeMethods = {
  walletManager: served(WalletManagerService, [
    'getWalletStatus',
    'getNodeMode',
    'decodeTransaction',
    'listWallets',
    'watchWalletData',
    'getBalance',
    'watchBalance',
    'listTransactions',
    'listUnspent',
    'listReceiveAddresses',
    'listFrozenCoins',
    'getNewAddress',
    'estimateFee',
    'previewSend',
    'sendTransaction',
    'validateMnemonic',
    'previewWalletFromEntropy',
    'generateWallet',
    'createElectrumWallet',
    'switchWallet',
    'listSidechainDeposits',
    'getSidechainDepositTotals',
    'getFaucet',
    'claimFaucet',
    'getSolanaBalance',
  ]),
  orchestrator: served(OrchestratorService, [
    'getDatadirNetwork',
    'getSidechainBalance',
    'watchBinaries',
    'watchDownloadStatus',
    'getBallotAutoReveal',
    'setBallotAutoReveal',
  ]),
  thunder: served(ThunderService, ['getBalance', 'getNewAddress', 'transfer', 'withdraw', 'listWalletTransactions']),
  truthcoin: served(TruthcoinService, [
    'getBalance',
    'getNewAddress',
    'getWalletAddresses',
    'transfer',
    'withdraw',
    'marketBuyPreview',
    'marketSellPreview',
    'marketBuy',
    'marketSell',
    'marketAmplifyBeta',
    'getVoterAddress',
    'voterAddresses',
    'voteSubmit',
    'voteReveal',
    'transferVotecoin',
    'votecoinTransfer',
  ]),
  coinshift: served(CoinShiftService, [
    'getBalance',
    'getNewAddress',
    'withdraw',
    'getWalletAddresses',
    'listSwaps',
    'createSwap',
    'acceptSwap',
    'getSwapPaymentCommitment',
    'setSwapPayment',
    'claimSwap',
    'cancelSwap',
  ]),
  bitnames: served(BitnamesService, ['getBalance', 'getNewAddress', 'transfer', 'withdraw']),
  bitwindowd: served(BitwindowdService, [
    'listTransactionNotes',
    'setTransactionNote',
    'listAddressBook',
    'watchAddressBook',
    'createAddressBookEntry',
    'updateAddressBookEntry',
    'deleteAddressBookEntry',
  ]),
  wallet: served(WalletService, ['getUTXOMetadata', 'setUTXOMetadata', 'getCoinSelectionStrategy', 'setCoinSelectionStrategy']),
  utils: served(UtilsService, ['calculateMerkleTree', 'convert']),
  bitcoin: served(BitcoinService, ['estimateSmartFee']),
  misc: served(MiscService, ['broadcastNews', 'commentNews', 'reactNews', 'estimateNewsFee']),
} as const;

type Served = typeof browserNodeMethods;

/** The implementation of each served service. The compiler checks it against `browserNodeMethods`. */
export type BrowserNodeImpl = {
  [K in keyof Served]: Impl<Served[K]['service'], Served[K]['methods'][number]>;
};

/** `service/method` names of every served procedure. */
export const browserNodeProcedures: ReadonlySet<string> = new Set(
  Object.values(browserNodeMethods).flatMap(({ service, methods }) => {
    const byName: Record<string, DescMethod> = service.method;
    return (methods as readonly string[]).map((m) => `${service.typeName}/${byName[m].name}`);
  }),
);

const satsPerCoin = 100_000_000;

function unsupported(what: string): never {
  throw new ConnectError(`the browser wallet does not support ${what}`, Code.Unimplemented);
}

function notActive(walletId: string, active: string): void {
  if (walletId !== '' && walletId !== active) {
    throw new ConnectError('the browser wallet reads only the open wallet', Code.FailedPrecondition);
  }
}

function confirmations(height: number | undefined, tip: number): number {
  return height === undefined || tip < height ? 0 : tip - height + 1;
}

function unspentOutput(u: WalletUtxo, tip: number, walletId: string): MessageInitShape<typeof UnspentOutputSchema> {
  return {
    txid: u.txid,
    vout: u.vout,
    address: u.address,
    amount: Number(u.valueSats) / satsPerCoin,
    amountSats: u.valueSats,
    confirmations: confirmations(u.blockHeight, tip),
    spendable: true,
    solvable: true,
    safe: u.blockHeight !== undefined || u.change,
    walletId,
    isChange: u.change,
  };
}

/** The recipients, fee rate and coins of a PreviewSend or SendTransaction request. */
function sendRequest(req: {
  destinations: { [address: string]: bigint };
  feeRateSatPerVbyte: number;
  subtractFeeFromAmount: boolean;
  subtractFeeFromAddress: string;
  requiredInputs: UnspentOutput[];
  opReturnHex: string;
  fixedFeeSats: bigint;
  deposits: SendDeposit[];
}): L1SendRequest {
  if (req.fixedFeeSats > 0n) {
    unsupported('a fixed fee');
  }
  const recipients = Object.entries(req.destinations).map(([address, valueSats]) => ({ address, valueSats }));
  if (recipients.length === 0 && req.deposits.length === 0) {
    throw new ConnectError('the send has no recipient', Code.InvalidArgument);
  }
  if (req.deposits.length > 1) {
    throw new ConnectError('a transaction can hold one sidechain deposit', Code.InvalidArgument);
  }
  if (!(req.feeRateSatPerVbyte > 0)) {
    throw new ConnectError('the send has no fee rate', Code.InvalidArgument);
  }
  let feeFrom: string | undefined;
  if (req.subtractFeeFromAddress !== '') {
    feeFrom = req.subtractFeeFromAddress;
  } else if (req.subtractFeeFromAmount) {
    if (recipients.length !== 1) {
      unsupported('a fee taken from the amounts of more than one recipient');
    }
    feeFrom = recipients[0].address;
  }
  return {
    recipients,
    feeRateSatVb: req.feeRateSatPerVbyte,
    inputs: req.requiredInputs.map((i) => ({ txid: i.txid, vout: i.vout })),
    feeFrom,
    opReturn: req.opReturnHex === '' ? undefined : fromHex(req.opReturnHex),
    deposits: req.deposits.map((d) => ({ slot: d.slot, destination: d.destination, amountSats: d.amountSats })),
  };
}

const coinOrders: Record<CoinOrder, L1SendRequest['order']> = {
  [CoinOrder.UNSPECIFIED]: undefined,
  [CoinOrder.BRANCH_AND_BOUND]: undefined,
  [CoinOrder.LARGEST_FIRST]: 'largest',
  [CoinOrder.SMALLEST_FIRST]: 'smallest',
  [CoinOrder.RANDOM]: 'random',
};

const entropyBytes = (words: number) => (words === 24 ? 32 : 16);

/** The entropy of a seed preview: the hex of the right length as is, any other text through SHA-256. */
async function previewEntropy(sourceText: string, words: number): Promise<Uint8Array> {
  const size = entropyBytes(words);
  if (sourceText === '') {
    return crypto.getRandomValues(new Uint8Array(size));
  }
  if (/^[0-9a-f]+$/i.test(sourceText) && sourceText.length === size * 2) {
    return Uint8Array.from(sourceText.match(/../g) ?? [], (h) => Number.parseInt(h, 16));
  }
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(sourceText)));
  return digest.slice(0, size);
}

type BinaryStatus = MessageInitShape<typeof BinaryStatusMsgSchema>;

/**
 * The server node daemons as binaries: Core, the enforcer and the sidechains of public mode. `reads` holds the error of
 * a read of each sidechain, '' when it answers, since drivechaind does not run the server sidechains.
 */
export function serverBinaries(
  sync: GetSyncStatusResponse,
  titles: ReadonlyMap<number, string>,
  reads: ReadonlyMap<string, string>,
  chains: ReadonlySet<WebSidechain> = publicChains,
): BinaryStatus[] {
  const daemon = (name: string, error: string | undefined): BinaryStatus => ({
    name,
    chainLayer: 1,
    running: true,
    connected: error === '',
    connectionError: error ?? 'no sync status',
  });
  const out = [daemon('bitcoind', sync.mainchain?.error), daemon('enforcer', sync.enforcer?.error)];
  for (const [slot, title] of titles) {
    const name = chainOfSlot(slot);
    if (!chainInMode(name, 'public', chains)) {
      continue;
    }
    const error = reads.get(name) ?? 'no sync status';
    out.push({
      name,
      displayName: title,
      chainLayer: 2,
      slot,
      running: true,
      downloaded: true,
      connected: error === '',
      connectionError: error,
    });
  }
  return out;
}

/** The error of a server read, or '' when it answers. */
async function readError(read: () => Promise<unknown>): Promise<string> {
  try {
    await read();
    return '';
  } catch (err) {
    return ConnectError.from(err).rawMessage;
  }
}

const strategyKey = 'coin_selection_strategy';

type ItemCase = NonNullable<UserDataItem['item']['case']>;
type ItemOf<C extends ItemCase> = Extract<UserDataItem['item'], { case: C }>['value'];

/** The user data rows of the open wallet that hold items of one kind. */
function rowsOf<C extends ItemCase>(session: PublicSession, kind: C): { id: string; value: ItemOf<C> }[] {
  const { vault, walletId } = session.open();
  return vault
    .userData(walletId)
    .filter((d) => d.item.item.case === kind)
    .map((d) => ({ id: d.id, value: d.item.item.value as ItemOf<C> }));
}

type ItemInit = NonNullable<MessageInitShape<typeof UserDataItemSchema>['item']>;

function balanceSats(wallet: BrowserWalletApi, chain: ChainId) {
  return wallet.balance(chain);
}

/** The node services that the browser wallet of `session` answers. */
export function browserNode(session: PublicSession): BrowserNodeImpl {
  const open = () => session.open();
  const wallet = () => open().wallet;
  const put = (init: ItemInit, id?: string) =>
    open().vault.putUserData(create(UserDataItemSchema, { item: init }), { id, walletId: open().walletId });
  const addSeedWallet = async (
    req: { name: string; customMnemonic: string; passphrase: string; gradientJson?: string },
    ctx: HandlerContext,
  ) => {
    if (req.customMnemonic === '') {
      unsupported('a wallet with no seed phrase');
    }
    await session.addWallet({
      name: req.name,
      mnemonic: req.customMnemonic,
      passphrase: req.passphrase,
      imported: ctx.requestHeader.has(importedSeedHeader),
      gradientJson: req.gradientJson,
    });
    return { walletId: open().walletId };
  };

  const bookIds = new Map<string, bigint>();
  const bookChanged = new Set<() => void>();
  const bookId = (rowId: string) => {
    let id = bookIds.get(rowId);
    if (id === undefined) {
      id = BigInt(bookIds.size + 1);
      bookIds.set(rowId, id);
    }
    return id;
  };
  const bookRow = (id: bigint) => {
    const row = rowsOf(session, 'addressBookEntry').find((r) => bookId(r.id) === id);
    if (row === undefined) {
      throw new ConnectError('no address book entry with this id', Code.NotFound);
    }
    return row;
  };
  const bookEntries = () =>
    rowsOf(session, 'addressBookEntry').map((r) => ({
      id: bookId(r.id),
      label: r.value.label,
      address: r.value.address,
      direction: r.value.direction,
      createTime: r.value.createdAt,
      walletId: open().walletId,
    }));
  const bookWrote = () => {
    for (const listener of bookChanged) {
      listener();
    }
  };
  return {
    walletManager: {
      getNodeMode: () => ({ mode: NodeMode.LIGHT, lightModeAvailable: true, remoteEnforcerAvailable: true }),
      decodeTransaction: async (req) => {
        const input = req.input.trim();
        const owner = async (): Promise<OutputOwner> => {
          await loadWalletCore();
          const state = session.snapshot();
          const own = state.status === 'open' ? state.wallet.l1Addresses().map((a) => [a.address, a.change] as const) : [];
          return { network: await session.walletNetwork(), own: new Map(own) };
        };
        if (/^[0-9a-fA-F]{64}$/.test(input)) {
          return decodeRawTransaction(await session.rawTransaction(input), DecodedForm.TXID, await owner());
        }
        if (/^([0-9a-fA-F]{2})+$/.test(input)) {
          return decodeRawTransaction(input, DecodedForm.RAW_TX, await owner());
        }
        return unsupported('a PSBT');
      },
      getWalletStatus: () => {
        const state = session.snapshot();
        if (state.status !== 'open') {
          return { state: WalletState.NO_WALLET };
        }
        return {
          state: WalletState.UNLOCKED,
          activeWalletId: state.walletId,
          activeWalletName: state.vault.wallet(state.walletId).view.name,
        };
      },
      listWallets: () => {
        const state = session.snapshot();
        if (state.status !== 'open') {
          return {};
        }
        return {
          activeWalletId: state.walletId,
          wallets: state.vault.wallets().map((w) => ({
            id: w.id,
            name: w.view.name,
            gradientJson: w.view.gradientJson,
            walletType: WalletType.ELECTRUM,
            createdAt: w.view.createdAt ? new Date(Number(w.view.createdAt.seconds) * 1000).toISOString() : '',
            watchOnly: w.watchOnly,
            isStarter: w.id === state.walletId,
            scriptType: 'native-segwit',
          })),
        };
      },
      watchWalletData: async function* () {
        const { vault, walletId } = open();
        const seed = await vault.revealSeed(walletId);
        yield {
          activeWalletId: walletId,
          wallets: [
            {
              id: walletId,
              name: vault.wallet(walletId).view.name,
              gradientJson: vault.wallet(walletId).view.gradientJson,
              walletType: WalletType.ELECTRUM,
              masterMnemonic: seed.mnemonic,
              seedHasPassphrase: seed.passphrase !== '',
              isStarter: true,
            },
          ],
        };
      },
      getBalance: async (req) => {
        notActive(req.walletId, open().walletId);
        const b = await balanceSats(wallet(), 'l1');
        return { confirmedSats: Number(b.confirmedSats), unconfirmedSats: Number(b.pendingSats) };
      },
      watchBalance: async function* (_req, ctx) {
        let changed: (() => void) | undefined;
        let failed: Error | undefined;
        const stop = session.subscribeWallet((err) => {
          failed = err;
          changed?.();
        });
        const unsubscribe = session.subscribe(() => changed?.());
        ctx.signal.addEventListener('abort', () => changed?.());
        let changes = 0;
        try {
          while (!ctx.signal.aborted) {
            if (failed) {
              yield { error: failed.message };
              failed = undefined;
            } else {
              const state = session.snapshot();
              if (state.status === 'open') {
                const b = await state.wallet.balance('l1');
                yield {
                  walletId: state.walletId,
                  balance: { confirmedSats: Number(b.confirmedSats), unconfirmedSats: Number(b.pendingSats) },
                  newestTxid: String(changes++),
                };
              }
            }
            await new Promise<void>((resolve) => {
              changed = resolve;
            });
          }
        } finally {
          stop();
          unsubscribe();
        }
      },
      listTransactions: async (req) => {
        notActive(req.walletId, open().walletId);
        const w = wallet();
        const tip = w.tipHeight('l1');
        const txs = await w.transactions('l1');
        const deposits = new Map((await w.deposits(txs)).map((d) => [d.txid, d]));
        return {
          transactions: txs.map((tx) => {
            const amountSats = tx.amountSats < 0n ? tx.amountSats + (tx.feeSats ?? 0n) : tx.amountSats;
            const deposit = deposits.get(tx.txid);
            return {
              sidechainDeposit: deposit && {
                txid: tx.txid,
                walletId: open().walletId,
                slot: deposit.slot,
                destination: deposit.destination,
                amountSats: deposit.amountSats,
                feeSats: deposit.feeSats,
              },
              txid: tx.txid,
              category: tx.amountSats < 0n ? 'send' : 'receive',
              amount: Number(amountSats) / satsPerCoin,
              amountSats,
              fee: tx.feeSats === undefined ? 0 : -Number(tx.feeSats) / satsPerCoin,
              confirmations: confirmations(tx.blockHeight, tip),
              blockHeight: tx.blockHeight ?? 0,
              time: BigInt(tx.time ?? Math.floor(Date.now() / 1000)),
              blockTime: BigInt(tx.time ?? 0),
              walletId: open().walletId,
            };
          }),
        };
      },
      listUnspent: (req) => {
        const { walletId } = open();
        notActive(req.walletId, walletId);
        const w = wallet();
        const tip = w.tipHeight('l1');
        return {
          utxos: w
            .utxos('l1')
            .filter((u) => !u.spent)
            .map((u) => unspentOutput(u, tip, walletId)),
        };
      },
      listReceiveAddresses: (req) => {
        notActive(req.walletId, open().walletId);
        const w = wallet();
        const coin = w.network === 'ecash' ? 0 : 1;
        return {
          addresses: w.l1Addresses().filter((a) => a.site === undefined).map((a) => ({
            address: a.address,
            isChange: a.change,
            derivationPath: `m/84'/${coin}'/0'/${a.change ? 1 : 0}/${a.index}`,
          })),
        };
      },
      listFrozenCoins: () => ({}),
      getNewAddress: async (req) => {
        notActive(req.walletId, open().walletId);
        return { address: await wallet().receiveAddress('l1') };
      },
      estimateFee: async (req) => ({ satPerVbyte: await wallet().feeRate(req.confTarget || undefined) }),
      previewSend: async (req) => {
        notActive(req.walletId, open().walletId);
        if (req.notificationOnly) {
          unsupported('BIP47 notifications');
        }
        const w = wallet();
        const tip = w.tipHeight('l1');
        const p = await w.previewL1({ ...sendRequest(req), order: coinOrders[req.coinOrder] });
        const coins = new Map(w.utxos('l1').map((u) => [`${u.txid}:${u.vout}`, u]));
        return {
          feeSats: p.feeSats,
          vsizeVbytes: p.vsize,
          inputs: p.inputs.map((i) => {
            const u = coins.get(`${i.txid}:${i.vout}`);
            if (u === undefined) {
              throw new Error('the preview spends a coin the wallet does not hold');
            }
            return unspentOutput(u, tip, open().walletId);
          }),
          outputs: p.outputs.map((o) => ({ address: o.address ?? '', amountSats: o.valueSats, isChange: o.change })),
        };
      },
      sendTransaction: async (req) => {
        notActive(req.walletId, open().walletId);
        if (req.notificationInput || req.rawOutputs.length > 0 || req.externalInputs.length > 0) {
          unsupported('BIP47 notifications, raw outputs and external inputs');
        }
        return { txid: await wallet().sendL1(sendRequest(req)) };
      },
      validateMnemonic: async (req) => {
        await loadWalletCore();
        try {
          mnemonicValidate(req.mnemonic);
          return { kind: MnemonicKind.BIP39 };
        } catch {
          return { kind: MnemonicKind.INVALID };
        }
      },
      previewWalletFromEntropy: async (req) => {
        if (req.entropy.length > 0 || req.extraEntropy.length > 0 || req.passphrase !== '') {
          unsupported('this seed preview');
        }
        await loadWalletCore();
        const entropy = await previewEntropy(req.sourceText, req.wordCount);
        return { entropyHex: toHex(entropy), mnemonic: mnemonicFromEntropy(entropy) };
      },
      generateWallet: addSeedWallet,
      createElectrumWallet: addSeedWallet,
      getFaucet: async () => {
        const { available, amountBtc } = await session.faucet.getFaucet({});
        return { available, amountBtc };
      },
      claimFaucet: async (req) => {
        const address = req.destination || (await wallet().receiveAddress('l1'));
        return { txid: (await session.faucet.claimCoins({ address })).txid };
      },
      getSolanaBalance: async (req, ctx) => {
        notActive(req.walletId, open().walletId);
        const address = wallet().solanaAddress();
        if (address === undefined) {
          throw new ConnectError('the wallet has no Solana address yet', Code.FailedPrecondition);
        }
        return { balanceSats: await forwardBalanceSats(gatewayUrl, address, ctx.signal) };
      },
      switchWallet: async (req) => {
        await session.switchWallet(req.walletId);
        return {};
      },
      listSidechainDeposits: async (req) => {
        const { walletId } = open();
        notActive(req.walletId, walletId);
        const w = wallet();
        const tip = w.tipHeight('l1');
        return {
          deposits: (await w.deposits())
            .filter((d) => d.slot === req.slot)
            .map((d) => ({
              txid: d.txid,
              walletId,
              slot: d.slot,
              destination: d.destination,
              amountSats: d.amountSats,
              feeSats: d.feeSats,
              confirmations: confirmations(d.blockHeight, tip),
              createdAt: new Date((d.time ?? Math.floor(Date.now() / 1000)) * 1000).toISOString(),
            })),
        };
      },
      getSidechainDepositTotals: async (req) => {
        notActive(req.walletId, open().walletId);
        const deposits = await wallet().deposits();
        const sum = (list: typeof deposits) => list.reduce((total, d) => total + d.amountSats, 0n);
        return {
          totalSats: sum(deposits),
          recentSats: sum(deposits.filter((d) => d.time === undefined || BigInt(d.time) >= req.sinceUnix)),
        };
      },
    },
    orchestrator: {
      getDatadirNetwork: async () => {
        const id = await session.walletNetwork();
        return { selectedId: id, detectedId: id };
      },
      watchDownloadStatus: async function* (_req, ctx) {
        await new Promise((done) => ctx.signal.addEventListener('abort', done, { once: true }));
        yield* [];
      },
      watchBinaries: async function* (_req, ctx) {
        const titles = new Map(
          (await session.read.drivechain.listSidechains({}, { signal: ctx.signal })).sidechains.map((s) => [s.slot, s.title]),
        );
        for await (const frame of session.read.orchestrator.watchSyncStatus({}, { signal: ctx.signal })) {
          if (frame.heartbeat || !frame.status) {
            yield { heartbeat: true };
            continue;
          }
          const reads = new Map(
            await Promise.all(
              [...publicChains].map(
                async (chain) => [chain, await readError(() => session.read[chain].getBlockCount({}, { signal: ctx.signal }))] as const,
              ),
            ),
          );
          yield { binaries: serverBinaries(frame.status, titles, reads) };
        }
      },
      getSidechainBalance: async (req) => {
        const b =
          req.sidechain === BinaryType.TRUTHCOIN
            ? await wallet().truthcoinBalance()
            : req.sidechain === BinaryType.COINSHIFT
              ? await wallet().coinshift.balance()
              : req.sidechain === BinaryType.BITNAMES
                ? await wallet().bitnames.balance()
                : await balanceSats(wallet(), 'thunder');
        return { confirmedSats: b.confirmedSats, pendingSats: b.pendingSats > 0n ? b.pendingSats : 0n };
      },
      getBallotAutoReveal: () => {
        const value = rowsOf(session, 'preference').find((r) => r.value.key === autoRevealKey)?.value.value;
        return { enabled: value !== 'false' };
      },
      setBallotAutoReveal: async (req) => {
        const row = rowsOf(session, 'preference').find((r) => r.value.key === autoRevealKey);
        await put({ case: 'preference', value: { key: autoRevealKey, value: String(req.enabled), updatedAt: timestampNow() } }, row?.id);
        return {};
      },
    },
    thunder: {
      getBalance: async () => {
        const b = await balanceSats(wallet(), 'thunder');
        return { availableSats: b.confirmedSats, totalSats: b.confirmedSats + b.pendingSats };
      },
      getNewAddress: async () => ({ address: await wallet().receiveAddress('thunder') }),
      transfer: async (req) => {
        if (req.feeSats !== 0n && req.feeSats !== sideFeeSats) {
          unsupported('a Thunder fee other than the fixed sidechain fee');
        }
        return { txid: await wallet().send('thunder', req.address, req.amountSats) };
      },
      withdraw: async (req) => ({
        txid: await wallet().withdrawFromSidechain('thunder', req.address, req.amountSats, req.sideFeeSats, req.mainFeeSats),
      }),
      listWalletTransactions: async () => {
        const w = wallet();
        return {
          tipHeight: w.tipHeight('thunder'),
          transactions: (await w.transactions('thunder')).map((tx) => ({
            txid: tx.txid,
            valueSats: tx.amountSats,
            feeSats: tx.feeSats ?? 0n,
            blockHeight: tx.blockHeight ?? 0,
            blockTime: BigInt(tx.time ?? 0),
            confirmed: tx.blockHeight !== undefined,
          })),
        };
      },
    },
    truthcoin: truthcoinNode(session),
    coinshift: {
      getBalance: async () => {
        const b = await wallet().coinshift.balance();
        return { availableSats: b.confirmedSats, totalSats: b.confirmedSats + b.pendingSats };
      },
      getNewAddress: async () => ({ address: await wallet().coinshift.receiveAddress() }),
      withdraw: async (req) => ({
        txid: await wallet().coinshift.withdraw(req.address, req.amountSats, req.sideFeeSats, req.mainFeeSats),
      }),
      getWalletAddresses: () => ({ addresses: wallet().coinshift.addresses() }),
      listSwaps: async () => nodeSwaps(await session.swaps.listSwaps({})),
      createSwap: (req) => wallet().coinshift.createSwap(req),
      acceptSwap: (req) => wallet().coinshift.acceptSwap(req.swapId, req.feeSats),
      getSwapPaymentCommitment: (req) => ({
        opReturnHex: wallet().coinshift.paymentCommitment(req.swapId, req.claimerAddress),
      }),
      setSwapPayment: () => ({}),
      claimSwap: async (req) => ({ txid: await wallet().coinshift.claimSwap(req.swapId, req.l1Txid, req.claimerAddress) }),
      cancelSwap: async (req) => ({ txid: await wallet().coinshift.cancelSwap(req.swapId, sideFeeSats) }),
    },
    bitnames: {
      getBalance: async () => {
        const b = await wallet().bitnames.balance();
        return { availableSats: b.confirmedSats, totalSats: b.confirmedSats + b.pendingSats };
      },
      getNewAddress: async () => ({ address: await wallet().bitnames.receiveAddress() }),
      transfer: async (req) => ({
        txid: await wallet().bitnames.send(req.address, req.amountSats, req.feeSats === 0n ? sideFeeSats : req.feeSats),
      }),
      withdraw: async (req) => ({
        txid: await wallet().bitnames.withdraw(req.address, req.amountSats, req.sideFeeSats, req.mainFeeSats),
      }),
    },
    bitwindowd: {
      listTransactionNotes: (req) => {
        notActive(req.walletId, open().walletId);
        return { notes: rowsOf(session, 'transactionNote').map((r) => ({ txid: r.value.txid, note: r.value.note })) };
      },
      setTransactionNote: async (req) => {
        notActive(req.walletId, open().walletId);
        const row = rowsOf(session, 'transactionNote').find((r) => r.value.txid === req.txid);
        if (req.note === '') {
          if (row) {
            await open().vault.deleteUserData(row.id);
          }
          return {};
        }
        await put({ case: 'transactionNote', value: { txid: req.txid, note: req.note, setAt: timestampNow() } }, row?.id);
        return {};
      },
      listAddressBook: () => ({ entries: bookEntries() }),
      watchAddressBook: async function* (_req, ctx) {
        let changed: (() => void) | undefined;
        const wake = () => changed?.();
        bookChanged.add(wake);
        const unsubscribe = session.subscribe(wake);
        ctx.signal.addEventListener('abort', wake);
        try {
          while (!ctx.signal.aborted) {
            if (session.snapshot().status === 'open') {
              yield { entries: bookEntries(), walletId: open().walletId };
            }
            await new Promise<void>((resolve) => {
              changed = resolve;
            });
          }
        } finally {
          bookChanged.delete(wake);
          unsubscribe();
        }
      },
      createAddressBookEntry: async (req) => {
        const value = { label: req.label, address: req.address, direction: req.direction, createdAt: timestampNow() };
        const id = await put({ case: 'addressBookEntry', value });
        bookWrote();
        return { entry: { ...value, id: bookId(id), createTime: value.createdAt, walletId: open().walletId } };
      },
      updateAddressBookEntry: async (req) => {
        const row = bookRow(req.id);
        await put({ case: 'addressBookEntry', value: { ...row.value, label: req.label, address: req.address } }, row.id);
        bookWrote();
        return {};
      },
      deleteAddressBookEntry: async (req) => {
        await open().vault.deleteUserData(bookRow(req.id).id);
        bookWrote();
        return {};
      },
    },
    wallet: {
      getUTXOMetadata: (req) => {
        const wanted = new Set(req.outpoints.map((o) => o.toLowerCase()));
        const metadata: Record<string, { outpoint: string; isFrozen: boolean; label: string }> = {};
        for (const { value } of rowsOf(session, 'utxoMetadata')) {
          if (wanted.size === 0 || wanted.has(value.outpoint.toLowerCase())) {
            metadata[value.outpoint] = { outpoint: value.outpoint, isFrozen: value.isFrozen, label: value.label };
          }
        }
        return { metadata };
      },
      setUTXOMetadata: async (req) => {
        if (req.isFrozen) {
          unsupported('frozen coins');
        }
        const row = rowsOf(session, 'utxoMetadata').find((r) => r.value.outpoint.toLowerCase() === req.outpoint.toLowerCase());
        const label = req.label ?? row?.value.label ?? '';
        if (label === '') {
          if (row) {
            await open().vault.deleteUserData(row.id);
          }
          return {};
        }
        const now = timestampNow();
        const value = { outpoint: req.outpoint, isFrozen: false, label, createdAt: row?.value.createdAt ?? now, updatedAt: now };
        await put({ case: 'utxoMetadata', value }, row?.id);
        return {};
      },
      getCoinSelectionStrategy: () => {
        const value = rowsOf(session, 'preference').find((r) => r.value.key === strategyKey)?.value.value;
        const strategy = value === undefined ? CoinSelectionStrategy.UNSPECIFIED : Number(value);
        return { strategy: strategy in CoinSelectionStrategy ? strategy : CoinSelectionStrategy.UNSPECIFIED };
      },
      setCoinSelectionStrategy: async (req) => {
        const row = rowsOf(session, 'preference').find((r) => r.value.key === strategyKey);
        await put({ case: 'preference', value: { key: strategyKey, value: String(req.strategy), updatedAt: timestampNow() } }, row?.id);
        return {};
      },
    },
    utils: {
      calculateMerkleTree: (req) => calculateMerkleTree(req.txids, req.showRcb),
      convert: async (req) => convert(req.input, req.format, await session.walletNetwork()),
    },
    bitcoin: {
      estimateSmartFee: async (req) => {
        const estimates = await session.feeEstimates();
        const estimate = estimates.find((e) => BigInt(e.targetBlocks) >= req.confTarget) ?? estimates.at(-1);
        return estimate
          ? { feeRate: (estimate.satPerVbyte * 1000) / satsPerCoin, blocks: BigInt(estimate.targetBlocks) }
          : { errors: ['the server has no fee estimates'] };
      },
    },
    misc: newsNode(wallet, () => session.read.misc),
  };
}

function browserNodeRoutes(session: PublicSession): (router: ConnectRouter) => void {
  const impl = browserNode(session);
  return (router) => {
    router.service(WalletManagerService, impl.walletManager);
    router.service(OrchestratorService, impl.orchestrator);
    router.service(ThunderService, impl.thunder);
    router.service(TruthcoinService, impl.truthcoin);
    router.service(CoinShiftService, impl.coinshift);
    router.service(BitnamesService, impl.bitnames);
    router.service(BitwindowdService, impl.bitwindowd);
    router.service(WalletService, impl.wallet);
    router.service(UtilsService, impl.utils);
    router.service(BitcoinService, impl.bitcoin);
    router.service(MiscService, impl.misc);
  };
}

async function* connectErrors<T>(messages: AsyncIterable<T>): AsyncIterable<T> {
  try {
    yield* messages;
  } catch (err) {
    throw ConnectError.from(err);
  }
}

// The router sends a plain error as "internal error"; the pages show its message.
const keepMessage: Interceptor = (next) => async (req) => {
  try {
    const res = await next(req);
    return res.stream ? { ...res, message: connectErrors(res.message) } : res;
  } catch (err) {
    throw ConnectError.from(err);
  }
};

const importedSeedHeader = 'Bw-Imported-Seed';

// A handler in this process gets the headers of a call, but not its context values.
const markImportedSeed: Interceptor = (next) => (req) => {
  if (req.contextValues.get(importedSeed)) {
    req.header.set(importedSeedHeader, '1');
  }
  return next(req);
};

/** The node services that the browser wallet of `session` answers, as a transport. Calls wait for the session start. */
export function browserNodeTransport(session: PublicSession): Transport {
  const afterStart: Interceptor = (next) => async (req) => {
    await session.settled();
    return next(req);
  };
  return createRouterTransport(browserNodeRoutes(session), {
    router: { interceptors: [keepMessage, afterStart] },
    transport: { interceptors: [markImportedSeed] },
  });
}
