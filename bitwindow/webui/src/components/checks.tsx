'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { DataTable, type Column } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import { CopyIcon, TrashIcon, WarningCircleIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { QrCode } from '@/components/receive';
import { SendReceiveTabs } from '@/components/send';
import {
  AmountBlock,
  Button,
  Card,
  DetailGroup,
  DetailLine,
  DotsMenu,
  FieldLabel,
  IconButton,
  InlineError,
  SidePanel,
  StatusChip,
  StatusDot,
  TextInput,
  copyText,
  cx,
} from '@/components/ui';
import { PasswordStep, useWalletPassword, withWalletPassword } from '@/components/wallet-password';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { type Cheque, type PreviewSweepResponse, WalletService } from '@/gen/wallet/v1/wallet_pb';
import { type PreviewSendResponse, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  awaitsFunding,
  checkAmount,
  checkFundFeeTarget,
  checkMissingSats,
  checkStatusLabel,
  checkStatusTone,
  checkTableStatus,
  explorerAddressUrl,
  formatCheckDate,
  fundProblem,
  holdsCoins,
  isPartlyFunded,
  isSwept,
  serialQueue,
  shortCashedTxid,
  shortSweepTxid,
  shownKey,
  sweepProblem,
  sweptOutsideTxid,
} from '@/lib/checks';
import { formatCoin, shortAddress, shortId } from '@/lib/format';
import { usePhone } from '@/lib/phone';
import { useNetwork, useSync, useWalletStatus, useWallets } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';

const pollMs = 5000;
const cashDebounceMs = 400;

type CallOptions = { headers?: Record<string, string> };
type Run = <T>(task: () => Promise<T>) => Promise<T>;

function isRefusal(err: unknown): boolean {
  return ConnectError.from(err).code === Code.PermissionDenied;
}

function coinName(ticker: Ticker): string {
  return ticker.symbol === 'BTC' ? 'Bitcoin' : 'eCash';
}

/** The Checks tab. It asks for the wallet password first, and forgets every check key when it closes. */
export function ChecksPage() {
  const status = useWalletStatus();
  const wallets = useWallets();
  const [password, setPassword] = useState<string | null>(null);
  const [refused, setRefused] = useState<string | null>(null);
  const encrypted = status.data?.encrypted;
  const walletId = wallets.data?.activeWalletId;

  if (status.error || wallets.error) {
    return (
      <>
        <SendReceiveTabs />
        <InlineError>{errorText(status.error ?? wallets.error)}</InlineError>
      </>
    );
  }
  if (encrypted === undefined || walletId === undefined) {
    return <SendReceiveTabs />;
  }
  const key = encrypted ? password : '';
  if (key === null) {
    return (
      <>
        <SendReceiveTabs />
        <PasswordStep
          title="Checks"
          id="checks-password"
          error={refused}
          onOpen={async (p) => {
            setRefused(null);
            setPassword(p);
          }}
        />
      </>
    );
  }
  return (
    <ChecksView
      key={walletId}
      walletId={walletId}
      password={key}
      onRefused={(message) => {
        setPassword(null);
        setRefused(message);
      }}
    />
  );
}

type DialogState =
  | { kind: 'create' }
  | { kind: 'cash' }
  | { kind: 'cashed'; txid: string; sats: bigint }
  | { kind: 'delete'; check: Cheque };

function ChecksView({
  walletId,
  password,
  onRefused,
}: {
  walletId: string;
  password: string;
  onRefused: (message: string) => void;
}) {
  const wallet = useBitwindowdClient(WalletService);
  const conf = useClient(BitcoinConfService);
  const router = useRouter();
  const path = usePathname();
  const params = useSearchParams();
  const network = useNetwork();
  const sync = useSync();
  const phone = usePhone();
  const ticker = network.ticker;
  const run = useMemo<Run>(() => serialQueue(), []);
  const options = useMemo(() => withWalletPassword(password), [password]);
  const [loaded, setLoaded] = useState<Cheque[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<ReactNode>(null);
  const [selectedId, setSelectedId] = useState<bigint | null>(null);
  const [dialog, setDialog] = useState<DialogState | null>(null);
  const [explorer, setExplorer] = useState<{ network: string; host: string } | null>(null);
  const checks = loaded ?? [];
  const live = useRef({ checks, error, onRefused });
  live.current = { checks, error, onRefused };

  const fail = useCallback((err: unknown) => {
    if (isRefusal(err)) {
      live.current.onRefused(errorText(err));
      return;
    }
    setError(errorText(err));
  }, []);

  const readFunding = useCallback(
    async (list: Cheque[]) => {
      const read = new Map<bigint, Cheque>();
      for (const check of list) {
        const res = await run(() => wallet.checkChequeFunding({ walletId, id: check.id }, options));
        if (res.cheque) {
          read.set(res.cheque.id, res.cheque);
        }
      }
      setLoaded((shown) => shown?.map((c) => read.get(c.id) ?? c) ?? null);
    },
    [run, wallet, walletId, options],
  );

  const fetchChecks = useCallback(async () => {
    try {
      const list = await run(() => wallet.listCheques({ walletId }, options));
      setLoaded(list.cheques);
      await readFunding(list.cheques);
      setError(list.scanError || null);
    } catch (err) {
      fail(err);
    }
  }, [run, wallet, walletId, options, readFunding, fail]);

  useEffect(() => {
    void fetchChecks();
  }, [fetchChecks]);

  const listed = loaded !== null;
  useEffect(() => {
    if (!listed) {
      return;
    }
    run(() => conf.getBitcoinConfig({}, options))
      .then((c) => setExplorer({ network: c.network, host: c.ecashExplorerHost }))
      .catch(fail);
  }, [listed, run, conf, options, fail]);

  const blocks = sync.data?.mainchain?.blocks;
  const seenBlocks = useRef(blocks);
  useEffect(() => {
    if (blocks === undefined || blocks === seenBlocks.current) {
      return;
    }
    const first = seenBlocks.current === undefined;
    seenBlocks.current = blocks;
    if (!first) {
      void fetchChecks();
    }
  }, [blocks, fetchChecks]);

  useEffect(() => {
    let busy = false;
    const timer = setInterval(() => {
      if (busy) {
        return;
      }
      busy = true;
      const open = live.current.checks.filter((c) => !c.sweepConfirmed);
      const read = live.current.error !== null ? fetchChecks() : open.length > 0 ? readFunding(open).catch(fail) : null;
      void Promise.resolve(read).finally(() => {
        busy = false;
      });
    }, pollMs);
    return () => clearInterval(timer);
  }, [fetchChecks, readFunding, fail]);

  const createAsked = params.get('create') === '1';
  const leaveCreate = useRef(() => router.replace(path));
  leaveCreate.current = () => router.replace(path);
  useEffect(() => {
    if (createAsked && listed) {
      setDialog({ kind: 'create' });
      leaveCreate.current();
    }
  }, [createAsked, listed]);

  const selected = selectedId === null ? null : (checks.find((c) => c.id === selectedId) ?? null);

  const openExplorer = (check: Cheque) => {
    if (explorer) {
      window.open(explorerAddressUrl(check.address, explorer.network, explorer.host), '_blank', 'noopener,noreferrer');
    }
  };
  const askDelete = (check: Cheque) => {
    if (check.onCheckSats > 0n && !isSwept(check)) {
      setNotice('Cannot delete funded check. Sweep the funds first.');
      return;
    }
    setNotice(null);
    setDialog({ kind: 'delete', check });
  };
  const rowMenu = (check: Cheque) => [
    { label: check.fundedTxids.length === 0 ? 'Fund Check' : 'View Details', onSelect: () => setSelectedId(check.id) },
    ...(explorer ? [{ label: 'View on mempool.space', onSelect: () => openExplorer(check) }] : []),
    { label: 'Delete', onSelect: () => askDelete(check) },
  ];
  const done = (message: ReactNode) => {
    setSelectedId(null);
    setNotice(message);
  };

  const actions = (
    <div className="flex flex-wrap gap-2">
      <Button variant="secondary" className="h-8 px-3" onClick={() => setDialog({ kind: 'cash' })}>
        Cash Check
      </Button>
      <Button className="h-8 px-3" onClick={() => setDialog({ kind: 'create' })}>
        Create New Check
      </Button>
    </div>
  );
  const empty = loaded !== null && loaded.length === 0;

  return (
    <>
      <SendReceiveTabs />
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        {!(phone && selected) && (
          <Card className="flex min-h-0 min-w-0 flex-1 flex-col">
            <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
              <div className="flex min-w-0 flex-1 flex-col gap-0.5">
                <h2 className="text-[16px] font-semibold">{empty ? 'Send coins without Internet' : 'Your Checks'}</h2>
                {empty && (
                  <p className="text-[13px] text-ink-2">
                    Checks let you transfer {coinName(ticker)} to anyone. Create a check with a specific amount, and the
                    recipient can cash it later when they&apos;re ready to claim the {coinName(ticker)}.
                  </p>
                )}
              </div>
              {!empty && !phone && actions}
            </div>
            {(notice || error) && (
              <div className="flex flex-col gap-1 px-4 pb-2">
                {notice && (
                  <div role="status" className="text-[13px] break-words text-ink-2">
                    {notice}
                  </div>
                )}
                <InlineError>{error}</InlineError>
              </div>
            )}
            {loaded === null ? (
              error === null && <div className="px-4 pt-2 pb-4 text-[13px] text-ink-2">Loading checks</div>
            ) : empty ? (
              <EmptyState
                ticker={ticker}
                onCash={() => setDialog({ kind: 'cash' })}
                onCreate={() => setDialog({ kind: 'create' })}
              />
            ) : phone ? (
              <>
                <div className="px-4 pb-2">{actions}</div>
                <PhoneList checks={checks} ticker={ticker} onView={(c) => setSelectedId(c.id)} onDelete={askDelete} />
              </>
            ) : (
              <ChecksTable
                checks={checks}
                ticker={ticker}
                selected={selected?.id ?? null}
                onSelect={(c) => setSelectedId(c.id === selectedId ? null : c.id)}
                menu={rowMenu}
              />
            )}
          </Card>
        )}
        {selected && (
          <CheckPanel
            key={`${selected.id}`}
            check={selected}
            walletId={walletId}
            ticker={ticker}
            run={run}
            readOptions={options}
            onRefused={onRefused}
            menu={[
              ...(explorer ? [{ label: 'View on mempool.space', onSelect: () => openExplorer(selected) }] : []),
              { label: 'Delete', onSelect: () => askDelete(selected) },
            ]}
            onDone={done}
            onRefresh={fetchChecks}
            onClose={() => setSelectedId(null)}
          />
        )}
      </div>
      {dialog?.kind === 'create' && (
        <CreateCheckDialog
          walletId={walletId}
          ticker={ticker}
          onCreated={(check) => {
            setLoaded((shown) => [check, ...(shown ?? []).filter((c) => c.id !== check.id)]);
            setSelectedId(check.id);
            setDialog(null);
          }}
          onClose={() => setDialog(null)}
        />
      )}
      {dialog?.kind === 'cash' && (
        <CashCheckDialog
          walletId={walletId}
          ticker={ticker}
          run={run}
          readOptions={options}
          onCashed={(txid, sats) => {
            setDialog({ kind: 'cashed', txid, sats });
            void fetchChecks();
          }}
          onFailed={() => void fetchChecks()}
          onClose={() => setDialog(null)}
        />
      )}
      {dialog?.kind === 'cashed' && (
        <CashedDialog txid={dialog.txid} sats={dialog.sats} ticker={ticker} onClose={() => setDialog(null)} />
      )}
      {dialog?.kind === 'delete' && (
        <DeleteCheckDialog
          check={dialog.check}
          walletId={walletId}
          onDeleted={() => {
            const id = dialog.check.id;
            setLoaded((shown) => shown?.filter((c) => c.id !== id) ?? null);
            if (selectedId === id) {
              setSelectedId(null);
            }
            setDialog(null);
            setNotice('Check deleted successfully');
          }}
          onFailed={() => void fetchChecks()}
          onClose={() => setDialog(null)}
        />
      )}
    </>
  );
}

function EmptyState({ ticker, onCash, onCreate }: { ticker: Ticker; onCash: () => void; onCreate: () => void }) {
  return (
    <div className="flex flex-col gap-5 overflow-y-auto px-4 pt-2 pb-5">
      <div className="flex flex-col gap-2">
        <h3 className="text-[15px] font-semibold">How It Works</h3>
        <p className="text-[13px] whitespace-pre-line text-ink-2">
          {
            '1. Create a paper wallet (ie "check").\n2. Fund it with coins.\n3. Give to recipient.\n\nThey redeem the check at this screen, and funds are transferred to their personal wallet.'
          }
        </p>
      </div>
      <div className="flex flex-col gap-2">
        <h3 className="text-[15px] font-semibold">Benefits</h3>
        <p className="text-[13px] whitespace-pre-line text-ink-2">
          {`1. Onboard new users!\n2. Recipient does not need an ${ticker.symbol} wallet.\n3. Tried-and-true gift card model.`}
        </p>
      </div>
      <div className="flex flex-wrap gap-2">
        <Button variant="secondary" onClick={onCash}>
          Cash a Check
        </Button>
        <Button onClick={onCreate}>Create Your First Check</Button>
      </div>
    </div>
  );
}

function fundedAmount(check: Cheque, ticker: Ticker): string {
  return check.fundedTxids.length > 0 && check.actualAmountSats !== undefined
    ? formatCoin(check.actualAmountSats, ticker.symbol)
    : '-';
}

function ChecksTable({
  checks,
  ticker,
  selected,
  onSelect,
  menu,
}: {
  checks: Cheque[];
  ticker: Ticker;
  selected: bigint | null;
  onSelect: (check: Cheque) => void;
  menu: (check: Cheque) => { label: string; onSelect: () => void }[];
}) {
  const columns: Column<Cheque>[] = [
    { key: 'created', label: 'Created', width: '110px', cell: (c) => formatCheckDate(c.createdAt) },
    {
      key: 'address',
      label: 'Address',
      width: 'minmax(0,1fr)',
      cell: (c) => <span title={c.address}>{shortId(c.address, 8)}</span>,
    },
    {
      key: 'expected',
      label: 'Expected Amount',
      width: '160px',
      right: true,
      cell: (c) => formatCoin(c.expectedAmountSats, ticker.symbol),
    },
    {
      key: 'status',
      label: 'Status',
      width: '140px',
      cell: (c) => (
        <span className="flex items-center gap-1.5">
          <StatusDot tone={checkStatusTone(c)} />
          <span className={cx('truncate', isSwept(c) && 'text-ink-2')}>{checkTableStatus(c)}</span>
        </span>
      ),
    },
    { key: 'funded', label: 'Funded Amount', width: '160px', right: true, cell: (c) => fundedAmount(c, ticker) },
  ];
  return (
    <DataTable
      label="Your Checks"
      columns={columns}
      rows={checks}
      rowId={(c) => `${c.id}`}
      empty="No checks"
      selected={selected === null ? null : `${selected}`}
      onSelect={onSelect}
      menu={menu}
      fit
      className="mx-2 pb-2"
    />
  );
}

function PhoneList({
  checks,
  ticker,
  onView,
  onDelete,
}: {
  checks: Cheque[];
  ticker: Ticker;
  onView: (check: Cheque) => void;
  onDelete: (check: Cheque) => void;
}) {
  return (
    <ul aria-label="Your Checks" className="flex min-h-0 flex-1 flex-col overflow-auto px-4 pb-2">
      {checks.map((check) => {
        const funded = check.fundedTxids.length > 0;
        return (
          <li key={`${check.id}`} className="flex shrink-0 items-center gap-2 border-b border-sunken py-[10px]">
            <div className="flex min-w-0 flex-1 flex-col gap-0.5">
              <span className="truncate text-[13px] font-semibold">{formatCheckDate(check.createdAt)}</span>
              <span className="truncate text-[12px] text-ink-2">
                {funded
                  ? formatCoin(check.actualAmountSats ?? check.expectedAmountSats, ticker.symbol)
                  : 'Awaiting funding'}
              </span>
            </div>
            {isSwept(check) ? (
              <Button variant="secondary" className="h-8 px-3" disabled>
                Swept
              </Button>
            ) : (
              <Button variant={funded ? 'secondary' : 'primary'} className="h-8 px-3" onClick={() => onView(check)}>
                {funded ? 'View Details' : 'Fund Check'}
              </Button>
            )}
            <button
              type="button"
              aria-label="Delete check"
              className="inline-flex h-8 w-8 shrink-0 items-center justify-center rounded-control bg-negative text-surface hover:bg-negative/90"
              onClick={() => onDelete(check)}
            >
              <TrashIcon size={14} />
            </button>
          </li>
        );
      })}
    </ul>
  );
}

function CopyValue({ label, text }: { label: string; text: string }) {
  return (
    <IconButton label={label} className="shrink-0" onClick={() => void copyText(text)}>
      <CopyIcon size={12} />
    </IconButton>
  );
}

type FundQuote = { amountSats: bigint; rate: number; preview: PreviewSendResponse };
type SweepQuote = { wif: string; destination: string; preview: PreviewSweepResponse };

function CheckPanel({
  check,
  walletId,
  ticker,
  run,
  readOptions,
  onRefused,
  menu,
  onDone,
  onRefresh,
  onClose,
}: {
  check: Cheque;
  walletId: string;
  ticker: Ticker;
  run: Run;
  readOptions: CallOptions;
  onRefused: (message: string) => void;
  menu: { label: string; onSelect: () => void }[];
  onDone: (message: ReactNode) => void;
  onRefresh: () => Promise<void>;
  onClose: () => void;
}) {
  const wallet = useBitwindowdClient(WalletService);
  const manager = useClient(WalletManagerService);
  const walletPassword = useWalletPassword('check-action-password');
  const swept = isSwept(check);
  const awaiting = awaitsFunding(check);
  const partly = isPartlyFunded(check);
  const holding = holdsCoins(check);
  const missing = checkMissingSats(check);
  const key = shownKey(check);
  const coin = (sats: bigint) => formatCoin(sats, ticker.symbol);

  const [fundQuote, setFundQuote] = useState<FundQuote | null>(null);
  const [fundQuoting, setFundQuoting] = useState(false);
  const [fundFailure, setFundFailure] = useState<{ data: string | null; text: string } | null>(null);
  const [fundReadError, setFundReadError] = useState<string | null>(null);
  const [funding, setFunding] = useState(false);
  const [fundRound, setFundRound] = useState(0);
  const [sweepQuote, setSweepQuote] = useState<SweepQuote | null>(null);
  const [sweepQuoting, setSweepQuoting] = useState(false);
  const [sweepFailure, setSweepFailure] = useState<{ data: string | null; text: string } | null>(null);
  const [sweepReadError, setSweepReadError] = useState<string | null>(null);
  const [sweeping, setSweeping] = useState(false);
  const [sweepRound, setSweepRound] = useState(0);

  const fundData = !swept && missing > 0n ? `${check.address}:${missing}:${check.fundedTxids.join(',')}` : null;
  const fundKey = fundData === null ? null : `${fundData}:${fundRound}`;
  const fundError = fundFailure?.data === fundData ? fundFailure.text : null;
  useEffect(() => {
    setFundQuote(null);
    setFundReadError(null);
    setFundQuoting(fundKey !== null);
    if (fundKey === null) {
      return;
    }
    let current = true;
    (async () => {
      const problem = fundProblem(missing);
      if (problem) {
        throw new Error(problem);
      }
      const fee = await manager.estimateFee({ confTarget: checkFundFeeTarget, walletId });
      const rate = fee.satPerVbyte > 0 ? fee.satPerVbyte : 1;
      const preview = await manager.previewSend({
        walletId,
        destinations: { [check.address]: missing },
        feeRateSatPerVbyte: rate,
      });
      if (current) {
        setFundQuote({ amountSats: missing, rate, preview });
      }
    })()
      .catch((err) => {
        if (current) {
          setFundReadError(
            `Failed to read the payment: ${err instanceof ConnectError || !(err instanceof Error) ? errorText(err) : err.message}`,
          );
        }
      })
      .finally(() => {
        if (current) {
          setFundQuoting(false);
        }
      });
    return () => {
      current = false;
    };
  }, [fundKey, manager, walletId, check.address, missing]);

  const sweepData = key !== '' ? `${key}:${check.onCheckSats}:${check.fundedTxids.join(',')}` : null;
  const sweepKey = sweepData === null ? null : `${sweepData}:${sweepRound}`;
  const sweepError = sweepFailure?.data === sweepData ? sweepFailure.text : null;
  useEffect(() => {
    setSweepQuote(null);
    setSweepReadError(null);
    setSweepQuoting(sweepKey !== null);
    if (sweepKey === null) {
      return;
    }
    let current = true;
    (async () => {
      const destination = (await manager.getNewAddress({ walletId })).address;
      const preview = await run(() =>
        wallet.previewSweep({ privateKeyWif: key, destinationAddress: destination }, readOptions),
      );
      if (current) {
        setSweepQuote({ wif: key, destination, preview });
      }
    })()
      .catch((err) => {
        if (!current) {
          return;
        }
        if (isRefusal(err)) {
          onRefused(errorText(err));
          return;
        }
        setSweepReadError(`Failed to read the sweep: ${errorText(err)}`);
      })
      .finally(() => {
        if (current) {
          setSweepQuoting(false);
        }
      });
    return () => {
      current = false;
    };
  }, [sweepKey, manager, wallet, walletId, key, run, readOptions, onRefused]);

  const canFund = !funding && !fundQuoting;
  const canSweep = !sweeping && !sweepQuoting;

  const fund = async () => {
    if (!canFund) {
      return;
    }
    if (!fundQuote) {
      setFundRound((r) => r + 1);
      return;
    }
    const passwordOptions = walletPassword.take();
    setFunding(true);
    setFundFailure(null);
    try {
      const res = await manager.sendTransaction(
        {
          walletId,
          destinations: { [check.address]: fundQuote.amountSats },
          feeRateSatPerVbyte: fundQuote.rate,
          requiredInputs: fundQuote.preview.inputs,
        },
        passwordOptions,
      );
      onDone(
        <>
          Transaction sent. TXID <span className="font-semibold text-ink">{shortId(res.txid, 8)}</span>
        </>,
      );
    } catch (err) {
      setFundFailure({ data: fundData, text: `Failed to fund check: ${errorText(err)}` });
      setFundRound((r) => r + 1);
    } finally {
      setFunding(false);
      await onRefresh();
    }
  };

  const sweep = async () => {
    if (!canSweep) {
      return;
    }
    if (!sweepQuote || sweepProblem(sweepQuote.preview) !== null) {
      setSweepRound((r) => r + 1);
      return;
    }
    const passwordOptions = walletPassword.take();
    setSweeping(true);
    setSweepFailure(null);
    try {
      const res = await wallet.sweepCheque(
        {
          walletId,
          privateKeyWif: sweepQuote.wif,
          destinationAddress: sweepQuote.destination,
          feeSatPerVbyte: sweepQuote.preview.feeSatPerVbyte,
        },
        passwordOptions,
      );
      onDone(`Check swept! TXID: ${res.txid.slice(0, 10)}...`);
    } catch (err) {
      setSweepFailure({ data: sweepData, text: `Failed to sweep check: ${errorText(err)}` });
      setSweepRound((r) => r + 1);
    } finally {
      setSweeping(false);
      await onRefresh();
    }
  };

  const panelMenu = [...(partly ? [{ label: 'Fund the Rest with Wallet', onSelect: () => void fund() }] : []), ...menu];
  const fundable = awaiting || partly;

  return (
    <SidePanel
      title={`Check for ${coin(check.expectedAmountSats)}`}
      onClose={onClose}
      actions={<DotsMenu label="Check menu" items={panelMenu} />}
    >
      <div className="flex flex-col gap-4">
        <div className="flex flex-col gap-3">
          <AmountBlock amount={coin(check.expectedAmountSats)} />
          <StatusChip tone={checkStatusTone(check)} label={checkStatusLabel(check)} />
        </div>
        {fundable && fundQuote && (
          <DetailGroup>
            <DetailLine label="To the check" value={coin(fundQuote.amountSats)} />
            <DetailLine label="Network fee" value={coin(fundQuote.preview.feeSats)} />
            <DetailLine label="From your wallet" value={coin(fundQuote.amountSats + fundQuote.preview.feeSats)} />
          </DetailGroup>
        )}
        {fundable && walletPassword.field}
        {fundable && (
          <Button
            variant={partly ? 'secondary' : 'primary'}
            className="w-full"
            busy={fundQuoting || funding}
            disabled={!canFund}
            onClick={fund}
          >
            {partly ? 'Fund the Rest with Wallet' : 'Fund with Wallet'}
          </Button>
        )}
        {fundable && <InlineError>{fundError ?? fundReadError}</InlineError>}
        {holding && sweepQuote && sweepQuote.preview.amountSats > 0n && (
          <DetailGroup>
            <DetailLine label="On the check" value={coin(sweepQuote.preview.amountSats)} />
            <DetailLine label="Network fee" value={coin(sweepQuote.preview.feeSats)} />
            <DetailLine label="You receive" value={coin(sweepQuote.preview.receiveSats)} />
          </DetailGroup>
        )}
        {holding && !fundable && walletPassword.field}
        {holding && (
          <Button className="w-full" busy={sweepQuoting || sweeping} disabled={!canSweep} onClick={sweep}>
            Sweep Check to Wallet
          </Button>
        )}
        <InlineError>{sweepError ?? sweepReadError ?? (sweepQuote && sweepProblem(sweepQuote.preview))}</InlineError>
        {awaiting && (
          <DetailGroup title="Address">
            <div className="flex justify-center py-1 text-ink">
              <QrCode text={check.address} size={200} />
            </div>
            <div className="flex items-start gap-2 text-[13px]">
              <span className="min-w-0 flex-1 font-semibold break-all">{check.address}</span>
              <CopyValue label="Copy address" text={check.address} />
            </div>
          </DetailGroup>
        )}
        {key !== '' && (
          <div className="flex flex-col gap-2">
            <div className="flex items-center gap-2 text-[13px] font-semibold">
              <WarningCircleIcon size={14} className="text-accent" />
              Private Key (WIF)
            </div>
            <div className="flex flex-col gap-[13px] rounded-control bg-chip px-3 py-[13px]">
              <p className="text-[12px] text-ink-2">
                Share this private key with the recipient. They can import it into most Bitcoin wallets to access the
                funds.
              </p>
              <div className="flex items-start gap-2">
                <span className="min-w-0 flex-1 font-mono text-[12px] break-all select-text">{key}</span>
                <CopyValue label="Copy private key" text={key} />
              </div>
            </div>
          </div>
        )}
        <DetailGroup title="Details">
          <DetailLine label="Created" value={formatCheckDate(check.createdAt)} />
          <DetailLine label="Address" value={shortAddress(check.address, 10, 10)} title={check.address} />
          <DetailLine label="Expected Amount" value={coin(check.expectedAmountSats)} />
          <DetailLine label="Funded Amount" value={fundedAmount(check, ticker)} />
          {!swept && check.cashedSats > 0n && (
            <>
              <DetailLine label="Cashed" value={coin(check.cashedSats)} />
              <DetailLine label="On the check" value={coin(check.onCheckSats)} />
            </>
          )}
          {!swept && check.fundedTxids.length > 0 && missing > 0n && (
            <DetailLine label="Still to fund" value={coin(missing)} />
          )}
          {swept && check.sweptTxid === sweptOutsideTxid && (
            <DetailLine label="Sweep transaction" value="Cashed outside this wallet" />
          )}
          {swept && check.sweptTxid !== sweptOutsideTxid && (
            <DetailLine
              label="Sweep transaction"
              value={
                <span className="inline-flex items-center gap-2">
                  {shortSweepTxid(check.sweptTxid ?? '')}
                  <CopyValue label="Copy sweep transaction" text={check.sweptTxid ?? ''} />
                </span>
              }
              title={check.sweptTxid}
            />
          )}
        </DetailGroup>
      </div>
    </SidePanel>
  );
}

function CreateCheckDialog({
  walletId,
  ticker,
  onCreated,
  onClose,
}: {
  walletId: string;
  ticker: Ticker;
  onCreated: (check: Cheque) => void;
  onClose: () => void;
}) {
  const wallet = useBitwindowdClient(WalletService);
  const walletPassword = useWalletPassword('create-check-password');
  const [amount, setAmount] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async () => {
    if (busy) {
      return;
    }
    const parsed = checkAmount(amount);
    if ('error' in parsed) {
      setError(parsed.error);
      return;
    }
    const passwordOptions = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      const created = await wallet.createCheque({ walletId, expectedAmountSats: parsed.sats }, passwordOptions);
      const read = await wallet.getCheque({ walletId, id: created.id }, passwordOptions);
      if (!read.cheque) {
        throw new Error('the backend returned no check');
      }
      onCreated(read.cheque);
    } catch (err) {
      setError(err instanceof ConnectError || !(err instanceof Error) ? errorText(err) : err.message);
      setBusy(false);
    }
  };

  return (
    <Dialog
      title="Create Check"
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[480px]"
    >
      <div>
        <FieldLabel htmlFor="check-amount">How much should the check be for?</FieldLabel>
        <TextInput
          id="check-amount"
          inputMode="decimal"
          autoFocus
          placeholder="0.00000000"
          value={amount}
          readOnly={busy}
          onChange={(e) => {
            setAmount(e.target.value);
            setError(null);
          }}
          trailing={<span className="text-[13px] text-ink-2">{ticker.symbol}</span>}
        />
      </div>
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} className="w-full">
        Create
      </Button>
    </Dialog>
  );
}

function CashCheckDialog({
  walletId,
  ticker,
  run,
  readOptions,
  onCashed,
  onFailed,
  onClose,
}: {
  walletId: string;
  ticker: Ticker;
  run: Run;
  readOptions: CallOptions;
  onCashed: (txid: string, sats: bigint) => void;
  onFailed: () => void;
  onClose: () => void;
}) {
  const wallet = useBitwindowdClient(WalletService);
  const manager = useClient(WalletManagerService);
  const walletPassword = useWalletPassword('cash-check-password');
  const [text, setText] = useState('');
  const [quote, setQuote] = useState<SweepQuote | null>(null);
  const [checking, setChecking] = useState(false);
  const [cashing, setCashing] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const wif = text.trim();
  const coin = (sats: bigint) => formatCoin(sats, ticker.symbol);

  useEffect(() => {
    setQuote(null);
    setError(null);
    setChecking(wif !== '');
    if (wif === '') {
      return;
    }
    let current = true;
    const timer = setTimeout(() => {
      (async () => {
        const destination = (await manager.getNewAddress({ walletId })).address;
        const preview = await run(() =>
          wallet.previewSweep({ privateKeyWif: wif, destinationAddress: destination }, readOptions),
        );
        if (current) {
          setQuote({ wif, destination, preview });
          setError(sweepProblem(preview));
        }
      })()
        .catch((err) => {
          if (current) {
            setError(`Failed to cash check: ${errorText(err)}`);
          }
        })
        .finally(() => {
          if (current) {
            setChecking(false);
          }
        });
    }, cashDebounceMs);
    return () => {
      current = false;
      clearTimeout(timer);
    };
  }, [wif, manager, wallet, walletId, run, readOptions]);

  const canCash = quote !== null && sweepProblem(quote.preview) === null;

  const submit = async () => {
    if (!quote || !canCash || cashing) {
      return;
    }
    const passwordOptions = walletPassword.take();
    setCashing(true);
    setError(null);
    try {
      const res = await wallet.sweepCheque(
        {
          walletId,
          privateKeyWif: quote.wif,
          destinationAddress: quote.destination,
          feeSatPerVbyte: quote.preview.feeSatPerVbyte,
        },
        passwordOptions,
      );
      setText('');
      onCashed(res.txid, res.receiveSats);
    } catch (err) {
      setError(`Failed to cash check: ${errorText(err)}`);
      setCashing(false);
      onFailed();
    }
  };

  return (
    <Dialog
      title="Cash Check"
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!cashing}
      className="w-[480px]"
    >
      <div className="flex flex-col gap-1">
        <label htmlFor="cash-check-key" className="text-[13px] font-semibold">
          Enter the private key (WIF)
        </label>
        <p className="text-[13px] text-ink-2">
          Paste the private key from the check you received. The funds will be swept to your wallet.
        </p>
      </div>
      <textarea
        id="cash-check-key"
        rows={3}
        placeholder="Private key (WIF format)"
        autoComplete="off"
        autoCapitalize="off"
        autoCorrect="off"
        spellCheck={false}
        readOnly={cashing}
        value={text}
        onChange={(e) => setText(e.target.value)}
        className="w-full resize-none rounded-control bg-sunken px-4 py-[10px] font-mono text-[16px] break-all text-ink outline-none placeholder:text-ink-2 focus:outline-2 focus:outline-offset-1 focus:outline-accent/60 sm:text-[13px]"
      />
      {quote && quote.preview.amountSats > 0n && (
        <DetailGroup>
          <DetailLine label="Check amount:" value={coin(quote.preview.amountSats)} />
          <DetailLine label="Network fee:" value={coin(quote.preview.feeSats)} />
          <DetailLine label="You receive:" value={coin(quote.preview.receiveSats)} />
        </DetailGroup>
      )}
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={checking || cashing} disabled={!canCash} className="w-full">
        Cash Check
      </Button>
    </Dialog>
  );
}

function CashedDialog({
  txid,
  sats,
  ticker,
  onClose,
}: {
  txid: string;
  sats: bigint;
  ticker: Ticker;
  onClose: () => void;
}) {
  return (
    <Dialog title="Your Check was Cashed" onClose={onClose} onSubmit={onClose} className="w-[480px]">
      <p className="text-[13px] text-ink-2">Funds are on their way to your wallet</p>
      <DetailGroup>
        <DetailLine label="Amount:" value={formatCoin(sats, ticker.symbol)} />
        <DetailLine
          label="Transaction:"
          value={
            <span className="inline-flex items-center gap-2">
              {shortCashedTxid(txid)}
              <CopyValue label="Copy transaction" text={txid} />
            </span>
          }
          title={txid}
        />
      </DetailGroup>
      <Button type="submit" className="w-full">
        Done
      </Button>
    </Dialog>
  );
}

function DeleteCheckDialog({
  check,
  walletId,
  onDeleted,
  onFailed,
  onClose,
}: {
  check: Cheque;
  walletId: string;
  onDeleted: () => void;
  onFailed: () => void;
  onClose: () => void;
}) {
  const wallet = useBitwindowdClient(WalletService);
  const walletPassword = useWalletPassword('delete-check-password', true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async () => {
    if (busy) {
      return;
    }
    const passwordOptions = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      await wallet.deleteCheque({ walletId, id: check.id }, passwordOptions);
      onDeleted();
    } catch (err) {
      setError(`Could not delete the check: ${errorText(err)}`);
      setBusy(false);
      onFailed();
    }
  };

  return (
    <Dialog
      title="Delete Check"
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[480px]"
    >
      <p className="text-[13px] text-ink-2">Are you sure you want to delete this check?</p>
      {(check.fundedTxids.length === 0 || isSwept(check)) && (
        <div className="rounded-control bg-canvas p-3 text-[13px]">
          Make sure you have backed up the private key if funds were sent to this address.
        </div>
      )}
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" variant="danger" busy={busy} className="w-full">
        Delete
      </Button>
    </Dialog>
  );
}
