'use client';

import { ConnectError } from '@connectrpc/connect';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { ConfirmPanel } from '@/components/modern/ask';
import { Field, FieldButton } from '@/components/modern/field';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import {
  Action,
  ActionRow,
  Amount,
  BigValue,
  Button,
  CardError,
  Done,
  Empty,
  FormError,
  GroupTitle,
  Note,
  Row,
  Spinner,
  SumRow,
  ValueRow,
} from '@/components/modern/parts';
import { Qr } from '@/components/modern/qr';
import { CoinAmountField } from '@/components/modern/unit';
import { useNotifyTx } from '@/components/notifications';
import { copyText } from '@/components/ui';
import { type Cheque, type PreviewSweepResponse, WalletService } from '@/gen/wallet/v1/wallet_pb';
import { type PreviewSendResponse, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  awaitsFunding,
  checkAmount,
  checkDay,
  checkFundFeeTarget,
  checkMissingSats,
  checkStatus,
  formatCheckDate,
  fundProblem,
  holdsCoins,
  isSwept,
  needsFunds,
  serialQueue,
  sweepProblem,
  sweptOutsideTxid,
} from '@/lib/checks';
import { useExplorer } from '@/lib/core-network';
import { formatCoin, shortAddress, shortId } from '@/lib/format';
import { notifications } from '@/lib/notifications';
import { useNetwork, useSync, useWallets } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';

const pollMs = 5000;
const cashDebounceMs = 400;
const hiddenKey = '••••••••••';
const keyNote =
  'Share this private key with the recipient. They can import it into most Bitcoin wallets to access the funds.';

type Run = <T>(task: () => Promise<T>) => Promise<T>;

function toast(title: string, kind: 'info' | 'success' | 'error' = 'info') {
  notifications.add({ title, content: '', kind });
}

/** "…" while a quote loads, "-" when it has none. */
function quoted(sats: bigint | null | undefined, reading: boolean, ticker: Ticker): string {
  return sats === null || sats === undefined ? (reading ? '…' : '-') : formatCoin(sats, ticker.symbol);
}

/** The Checks page of the L1 wallet. The page forgets a shown check key when it closes. */
export function ChecksPage() {
  const wallets = useWallets();
  const walletId = wallets.data?.activeWalletId;
  if (walletId === undefined) {
    return (
      <ToolPage title="Checks">
        <ListCard
          title="Your Checks"
          error={wallets.error ? errorText(wallets.error) : null}
          loading={wallets.error ? null : 'Loading checks'}
          empty=""
        >
          {[]}
        </ListCard>
      </ToolPage>
    );
  }
  return <ChecksView key={walletId} walletId={walletId} />;
}

type PanelState = { kind: 'write' } | { kind: 'cash' } | { kind: 'check'; id: bigint };

function ChecksView({ walletId }: { walletId: string }) {
  const wallet = useBitwindowdClient(WalletService);
  const router = useRouter();
  const path = usePathname();
  const params = useSearchParams();
  const network = useNetwork();
  const sync = useSync();
  const explorer = useExplorer();
  const ticker = network.ticker;
  const run = useMemo<Run>(() => serialQueue(), []);
  const [loaded, setLoaded] = useState<Cheque[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [panel, setPanel] = useState<PanelState | null>(null);
  const checks = loaded ?? [];
  const live = useRef({ checks, error });
  live.current = { checks, error };

  const fetchChecks = useCallback(
    async (scan: boolean) => {
      try {
        const list = await run(() => wallet.listChequeStates({ walletId, scan }));
        setLoaded(list.cheques);
        setError(list.scanError || null);
      } catch (err) {
        setError(errorText(err));
      }
    },
    [run, wallet, walletId],
  );

  useEffect(() => {
    void fetchChecks(true);
  }, [fetchChecks]);

  const blocks = sync.data?.mainchain?.blocks;
  const seenBlocks = useRef(blocks);
  useEffect(() => {
    if (blocks === undefined || blocks === seenBlocks.current) {
      return;
    }
    const first = seenBlocks.current === undefined;
    seenBlocks.current = blocks;
    if (!first) {
      void fetchChecks(true);
    }
  }, [blocks, fetchChecks]);

  useEffect(() => {
    let busy = false;
    const timer = setInterval(() => {
      const failed = live.current.error !== null;
      if (busy || (!failed && !live.current.checks.some((c) => !c.sweepConfirmed))) {
        return;
      }
      busy = true;
      void fetchChecks(failed).finally(() => {
        busy = false;
      });
    }, pollMs);
    return () => clearInterval(timer);
  }, [fetchChecks]);

  const createAsked = params.get('create') === '1';
  const leaveCreate = useRef(() => router.replace(path));
  leaveCreate.current = () => router.replace(path);
  useEffect(() => {
    if (createAsked) {
      setPanel({ kind: 'write' });
      leaveCreate.current();
    }
  }, [createAsked]);

  const close = () => setPanel(null);
  const openId = panel?.kind === 'check' ? panel.id : null;
  const opened = openId === null ? null : (checks.find((c) => c.id === openId) ?? null);
  const shownPanel =
    panel?.kind === 'write' ? (
      <WriteCheckPanel
        walletId={walletId}
        ticker={ticker}
        onCreated={async (id) => {
          await fetchChecks(false);
          setPanel({ kind: 'check', id });
        }}
        onClose={close}
      />
    ) : panel?.kind === 'cash' ? (
      <CashCheckPanel walletId={walletId} ticker={ticker} onSwept={() => void fetchChecks(false)} onClose={close} />
    ) : panel?.kind === 'check' ? (
      <CheckPanel
        key={`${panel.id}`}
        check={opened}
        loading={loaded === null}
        readError={error}
        walletId={walletId}
        ticker={ticker}
        run={run}
        onExplorer={explorer ? (address) => window.open(explorer.address(address), '_blank', 'noopener,noreferrer') : null}
        onDeleted={(id) => {
          setLoaded((shown) => shown?.filter((c) => c.id !== id) ?? null);
          close();
        }}
        onRefresh={() => fetchChecks(false)}
        onClose={close}
      />
    ) : undefined;

  return (
    <ToolPage title="Checks" panel={shownPanel} phonePage>
      <ActionRow>
        <Action icon="iconPen" label="Write a Check" onClick={() => setPanel({ kind: 'write' })} />
        <Action icon="arrowDown" label="Cash a Check" onClick={() => setPanel({ kind: 'cash' })} />
      </ActionRow>
      <ListCard
        title="Your Checks"
        error={error}
        loading={loaded === null && error === null ? 'Loading checks' : null}
        empty={`Checks let you transfer ${ticker.name} to anyone. The recipient can cash a check later.`}
      >
        {checks.map((check) => (
          <Row
            key={`${check.id}`}
            icon="clipboardPaste"
            accent={needsFunds(check)}
            title={shortId(check.address)}
            subtitle={[checkStatus(check), checkDay(check)].filter(Boolean).join(' · ')}
            trailing={<Amount value={formatCoin(check.expectedAmountSats)} detail={ticker.symbol} />}
            chevron
            onClick={() => setPanel(openId === check.id ? null : { kind: 'check', id: check.id })}
          />
        ))}
      </ListCard>
    </ToolPage>
  );
}

type FundQuote = { amountSats: bigint; rate: number; preview: PreviewSendResponse };
type SweepQuote = { wif: string; destination: string; preview: PreviewSweepResponse };

/** The payment that fills a check, read again each time round changes. */
function useFundQuote(check: Cheque | null, walletId: string, round: number) {
  const manager = useClient(WalletManagerService);
  const [quote, setQuote] = useState<FundQuote | null>(null);
  const [quoting, setQuoting] = useState(false);
  const [readError, setReadError] = useState<string | null>(null);
  const missing = check ? checkMissingSats(check) : 0n;
  const data = check && needsFunds(check) && missing > 0n ? `${check.address}:${missing}:${check.fundedTxids.join(',')}` : null;
  const address = check?.address ?? '';
  const key = data === null ? null : `${data}:${round}`;
  useEffect(() => {
    setQuote(null);
    setReadError(null);
    setQuoting(key !== null);
    if (key === null) {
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
      const preview = await manager.previewSend({ walletId, destinations: { [address]: missing }, feeRateSatPerVbyte: rate });
      if (current) {
        setQuote({ amountSats: missing, rate, preview });
      }
    })()
      .catch((err) => {
        if (current) {
          setReadError(
            `Failed to read the payment: ${err instanceof ConnectError || !(err instanceof Error) ? errorText(err) : err.message}`,
          );
        }
      })
      .finally(() => {
        if (current) {
          setQuoting(false);
        }
      });
    return () => {
      current = false;
    };
  }, [key, manager, walletId, address, missing]);
  return { data, quote, quoting, readError };
}

/** The sweep of the key of a check to a new wallet address, read again each time round changes. */
function useSweepQuote(wif: string, data: string | null, walletId: string, round: number) {
  const wallet = useBitwindowdClient(WalletService);
  const manager = useClient(WalletManagerService);
  const [quote, setQuote] = useState<SweepQuote | null>(null);
  const [quoting, setQuoting] = useState(false);
  const [readError, setReadError] = useState<string | null>(null);
  const key = data === null ? null : `${data}:${round}`;
  useEffect(() => {
    setQuote(null);
    setReadError(null);
    setQuoting(key !== null);
    if (key === null) {
      return;
    }
    let current = true;
    (async () => {
      const destination = (await manager.getNewAddress({ walletId })).address;
      const preview = await wallet.previewSweep({ privateKeyWif: wif, destinationAddress: destination });
      if (current) {
        setQuote({ wif, destination, preview });
      }
    })()
      .catch((err) => {
        if (current) {
          setReadError(`Failed to read the sweep: ${errorText(err)}`);
        }
      })
      .finally(() => {
        if (current) {
          setQuoting(false);
        }
      });
    return () => {
      current = false;
    };
  }, [key, manager, wallet, walletId, wif]);
  return { quote, quoting, readError };
}

type CheckView = 'home' | 'key' | 'fund' | 'delete';

/** One check: its amount and status, its address or its key, and the payment to or from it. */
function CheckPanel({
  check,
  loading,
  readError,
  walletId,
  ticker,
  run,
  onExplorer,
  onDeleted,
  onRefresh,
  onClose,
}: {
  check: Cheque | null;
  loading: boolean;
  readError: string | null;
  walletId: string;
  ticker: Ticker;
  run: Run;
  onExplorer: ((address: string) => void) | null;
  onDeleted: (id: bigint) => void;
  onRefresh: () => Promise<void>;
  onClose: () => void;
}) {
  const wallet = useBitwindowdClient(WalletService);
  const manager = useClient(WalletManagerService);
  const notifyTx = useNotifyTx();
  const [view, setView] = useState<CheckView>('home');
  const [wif, setWif] = useState('');
  const [keyError, setKeyError] = useState<string | null>(null);
  const [keyRound, setKeyRound] = useState(0);
  const [fundRound, setFundRound] = useState(0);
  const [funding, setFunding] = useState(false);
  const [fundFailure, setFundFailure] = useState<{ data: string | null; text: string } | null>(null);
  const [sweepRound, setSweepRound] = useState(0);
  const [sweeping, setSweeping] = useState(false);
  const [sweepFailure, setSweepFailure] = useState<{ data: string | null; text: string } | null>(null);
  const holding = check !== null && holdsCoins(check);
  const checkId = check?.id;
  const fund = useFundQuote(check, walletId, fundRound);
  const key = holding ? wif : '';
  const sweepData = check && key !== '' ? `${key}:${check.onCheckSats}:${check.fundedTxids.join(',')}` : null;
  const sweep = useSweepQuote(key, sweepData, walletId, sweepRound);

  const keyRead = holding ? `${checkId}:${keyRound}` : null;
  useEffect(() => {
    if (keyRead === null || checkId === undefined) {
      return;
    }
    let current = true;
    setKeyError(null);
    run(() => wallet.getChequePrivateKey({ walletId, id: checkId }))
      .then((res) => current && setWif(res.privateKeyWif))
      .catch((err) => current && setKeyError(`Failed to read the private key: ${errorText(err)}`));
    return () => {
      current = false;
    };
  }, [keyRead, checkId, run, wallet, walletId]);

  if (!check) {
    return (
      <Panel title="Check" onClose={onClose}>
        {loading ? (
          <div className="flex justify-center p-8">
            <Spinner />
          </div>
        ) : (
          <Empty>{readError ?? 'Check not found'}</Empty>
        )}
      </Panel>
    );
  }

  const coin = (sats: bigint) => formatCoin(sats, ticker.symbol);
  const swept = isSwept(check);
  const needs = needsFunds(check);
  const awaits = awaitsFunding(check);
  const cashed = check.cashedSats;
  const missing = checkMissingSats(check);
  const fundError = fundFailure?.data === fund.data ? fundFailure.text : null;
  const sweepError = sweepFailure?.data === sweepData ? sweepFailure.text : null;
  const canFund = !funding && !fund.quoting;
  const canSweep = key !== '' && !sweeping && !sweep.quoting;
  const sweepPreview = sweep.quote && sweep.quote.preview.amountSats > 0n ? sweep.quote.preview : null;

  const doFund = async () => {
    if (!canFund) {
      return;
    }
    if (!fund.quote) {
      setFundRound((r) => r + 1);
      return;
    }
    setFunding(true);
    setFundFailure(null);
    try {
      const res = await manager.sendTransaction({
        walletId,
        destinations: { [check.address]: fund.quote.amountSats },
        feeRateSatPerVbyte: fund.quote.rate,
        requiredInputs: fund.quote.preview.inputs,
      });
      notifyTx('Transaction sent', res.txid);
      onClose();
    } catch (err) {
      setFundFailure({ data: fund.data, text: `Failed to fund check: ${errorText(err)}` });
      setFundRound((r) => r + 1);
    } finally {
      setFunding(false);
      await onRefresh();
    }
  };

  const doSweep = async () => {
    if (!canSweep) {
      return;
    }
    if (!sweep.quote || sweepProblem(sweep.quote.preview) !== null) {
      setSweepRound((r) => r + 1);
      return;
    }
    setSweeping(true);
    setSweepFailure(null);
    try {
      const res = await wallet.sweepCheque({
        walletId,
        privateKeyWif: sweep.quote.wif,
        destinationAddress: sweep.quote.destination,
        feeSatPerVbyte: sweep.quote.preview.feeSatPerVbyte,
      });
      toast(`Check swept! TXID: ${res.txid.slice(0, 10)}...`, 'success');
      onClose();
    } catch (err) {
      setSweepFailure({ data: sweepData, text: `Failed to sweep check: ${errorText(err)}` });
      setSweepRound((r) => r + 1);
    } finally {
      setSweeping(false);
      await onRefresh();
    }
  };

  const fundLabel = check.fundedTxids.length === 0 ? 'Fund with Wallet' : 'Fund the Rest with Wallet';
  const fundButton = (
    <>
      <FormError error={fundError ?? fund.readError} />
      <Button label={fundLabel} loading={!canFund} onClick={() => void doFund()} />
    </>
  );
  const sweepButton = (
    <>
      <FormError error={sweepError ?? sweep.readError ?? keyError ?? (sweep.quote && sweepProblem(sweep.quote.preview))} />
      <Button
        label="Sweep to Wallet"
        loading={key === '' ? keyError === null : !canSweep}
        onClick={key === '' ? () => setKeyRound((r) => r + 1) : () => void doSweep()}
      />
    </>
  );
  const fundRows = (
    <>
      <ValueRow label="Network Fee" value={quoted(fund.quote?.preview.feeSats, fund.quoting, ticker)} />
      <ValueRow
        label="From Your Wallet"
        value={quoted(fund.quote ? fund.quote.amountSats + fund.quote.preview.feeSats : null, fund.quoting, ticker)}
      />
    </>
  );
  const askDelete = () => {
    if (check.onCheckSats > 0n && !swept) {
      toast('Cannot delete funded check. Sweep the funds first.', 'error');
      return;
    }
    setView('delete');
  };

  if (view === 'key' && key !== '') {
    return (
      <Panel
        title="Private Key"
        onClose={onClose}
        onBack={() => setView('home')}
        footer={<Button label="Copy" onClick={() => void copyText(key)} />}
      >
        <Qr data={key} address={key} onCopy={() => void copyText(key)} />
        <Note>{keyNote}</Note>
      </Panel>
    );
  }
  if (view === 'fund') {
    return needs ? (
      <Panel title="Fund Check" onClose={onClose} onBack={() => setView('home')} footer={fundButton}>
        <BigValue value={coin(missing)} detail="Still to Fund" />
        {fundRows}
      </Panel>
    ) : (
      <Panel title="Fund Check" onClose={onClose} onBack={() => setView('home')}>
        <Empty>This check is funded</Empty>
      </Panel>
    );
  }
  if (view === 'delete') {
    const mayHoldCoins = check.fundedTxids.length === 0 || swept;
    return (
      <ConfirmPanel
        title="Delete Check"
        text="Are you sure you want to delete this check?"
        action="Delete"
        destructive
        onConfirm={async () => {
          try {
            await wallet.deleteCheque({ walletId, id: check.id });
          } catch (err) {
            await onRefresh();
            throw new Error(`Could not delete the check: ${errorText(err)}`);
          }
          toast('Check deleted successfully', 'success');
        }}
        onDone={() => onDeleted(check.id)}
        onClose={() => setView('home')}
      >
        {mayHoldCoins && (
          <p className="text-[16px] leading-[1.25]">
            Make sure you have backed up the private key if funds were sent to this address.
          </p>
        )}
      </ConfirmPanel>
    );
  }

  return (
    <Panel title="Check" onClose={onClose} footer={holding ? sweepButton : needs ? fundButton : undefined}>
      {readError && <CardError error={`Failed to read the checks: ${readError}`} />}
      <BigValue value={coin(check.expectedAmountSats)} detail={checkStatus(check)} />
      {awaits ? (
        <Qr data={check.address} address={check.address} onCopy={() => void copyText(check.address)} />
      ) : (
        <ValueRow
          label="Address"
          value={shortAddress(check.address, 6, 6)}
          title={check.address}
          onClick={() => void copyText(check.address)}
        />
      )}
      {checkDay(check) !== null && <ValueRow label="Created" value={formatCheckDate(check.createdAt)} />}
      {!awaits && check.actualAmountSats !== undefined && (
        <ValueRow label="Funded Amount" value={coin(check.actualAmountSats)} />
      )}
      {cashed > 0n && !(swept && cashed === check.actualAmountSats) && (
        <ValueRow label={swept ? 'Amount Swept' : 'Cashed'} value={coin(cashed)} />
      )}
      {!swept && cashed > 0n && <ValueRow label="On the Check" value={coin(check.onCheckSats)} />}
      {needs && !awaits && missing > 0n && <ValueRow label="Still to Fund" value={coin(missing)} />}
      {swept &&
        (check.sweptTxid === sweptOutsideTxid ? (
          <ValueRow label="Sweep Transaction" value="Cashed outside this wallet" />
        ) : (
          <ValueRow
            label="Sweep Transaction"
            value={shortId(check.sweptTxid ?? '')}
            title={check.sweptTxid}
            onClick={() => void copyText(check.sweptTxid ?? '')}
          />
        ))}
      {key !== '' && <ValueRow label="Private Key" value={hiddenKey} onClick={() => void copyText(key)} />}
      {holding ? (
        <>
          <ValueRow label="Network Fee" value={quoted(sweepPreview?.feeSats, sweep.quoting, ticker)} />
          <ValueRow label="You Receive" value={quoted(sweepPreview?.receiveSats, sweep.quoting, ticker)} />
        </>
      ) : (
        needs && fundRows
      )}
      <GroupTitle>Other Actions</GroupTitle>
      {key !== '' && <Row icon="eye" title="Show Private Key" onClick={() => setView('key')} />}
      {holding && needs && <Row icon="coins" title="Fund the Rest with Wallet" onClick={() => setView('fund')} />}
      <Row
        icon="externalLink"
        title="View on mempool.space"
        onClick={onExplorer ? () => onExplorer(check.address) : null}
      />
      <Row icon="trash" title="Delete" onClick={askDelete} />
    </Panel>
  );
}

/** Makes a check, then shows it. */
function WriteCheckPanel({
  walletId,
  ticker,
  onCreated,
  onClose,
}: {
  walletId: string;
  ticker: Ticker;
  onCreated: (id: bigint) => Promise<void>;
  onClose: () => void;
}) {
  const wallet = useBitwindowdClient(WalletService);
  const [amount, setAmount] = useState('');
  const [creating, setCreating] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const create = async () => {
    if (creating) {
      return;
    }
    const parsed = checkAmount(amount);
    if ('error' in parsed) {
      setError(parsed.error);
      return;
    }
    setCreating(true);
    setError(null);
    try {
      const created = await wallet.createCheque({ walletId, expectedAmountSats: parsed.sats });
      await onCreated(created.id);
    } catch (err) {
      setError(errorText(err));
      setCreating(false);
    }
  };

  return (
    <Panel
      title="Write a Check"
      onClose={onClose}
      busy={creating}
      footer={
        <>
          <FormError error={error} />
          <Button label="Create" loading={creating} onClick={() => void create()} />
        </>
      }
    >
      <CoinAmountField
        value={amount}
        onChange={(text) => {
          setAmount(text);
          setError(null);
        }}
        ticker={ticker}
      />
      <p className="line-clamp-2 text-center text-[16px] leading-[1.25] text-ink-2">How Much Should the Check Be For?</p>
    </Panel>
  );
}

/** Sweeps the private key of a check to the wallet. */
function CashCheckPanel({
  walletId,
  ticker,
  onSwept,
  onClose,
}: {
  walletId: string;
  ticker: Ticker;
  onSwept: () => void;
  onClose: () => void;
}) {
  const wallet = useBitwindowdClient(WalletService);
  const manager = useClient(WalletManagerService);
  const [text, setText] = useState('');
  const [quote, setQuote] = useState<SweepQuote | null>(null);
  const [checking, setChecking] = useState(false);
  const [cashing, setCashing] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [result, setResult] = useState<{ txid: string; sats: bigint } | null>(null);
  const wif = text.trim();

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
        const preview = await wallet.previewSweep({ privateKeyWif: wif, destinationAddress: destination });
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
  }, [wif, manager, wallet, walletId]);

  const canCash = quote !== null && sweepProblem(quote.preview) === null;

  const cash = async () => {
    if (!quote || !canCash || cashing) {
      return;
    }
    setCashing(true);
    setError(null);
    try {
      const res = await wallet.sweepCheque({
        walletId,
        privateKeyWif: quote.wif,
        destinationAddress: quote.destination,
        feeSatPerVbyte: quote.preview.feeSatPerVbyte,
      });
      setText('');
      setResult({ txid: res.txid, sats: res.receiveSats });
    } catch (err) {
      setError(`Failed to cash check: ${errorText(err)}`);
    } finally {
      setCashing(false);
      onSwept();
    }
  };

  const paste = async () => {
    try {
      setText((await navigator.clipboard.readText()).trim());
    } catch (err) {
      setError(`Could not paste: ${errorText(err)}`);
    }
  };

  if (result) {
    return (
      <Panel title="Cash a Check" onClose={onClose} footer={<Button label="Done" onClick={onClose} />}>
        <Done title="Your Check Was Cashed">
          <p className="line-clamp-2 text-[16px] leading-[1.25] text-ink-2">Funds are on their way to your wallet</p>
          <div className="h-3" />
          <SumRow label="Amount" value={formatCoin(result.sats, ticker.symbol)} />
          <SumRow
            label="Transaction"
            value={
              <button
                type="button"
                title={result.txid}
                onClick={() => void copyText(result.txid)}
                className="rounded-[6px] hover:bg-ink/[0.03]"
              >
                {shortId(result.txid)}
              </button>
            }
          />
        </Done>
      </Panel>
    );
  }

  const preview = quote && quote.preview.amountSats > 0n ? quote.preview : null;
  return (
    <Panel
      title="Cash a Check"
      onClose={onClose}
      busy={cashing}
      footer={
        <>
          <FormError error={error} />
          <Button label="Cash Check" loading={cashing || checking} onClick={canCash ? () => void cash() : null} />
        </>
      }
    >
      <Field
        label="Private Key (WIF)"
        placeholder="Private key (WIF format)"
        value={text}
        onChange={setText}
        detail="Paste the private key from the check you received. The funds will be swept to your wallet."
        trailing={<FieldButton icon="clipboardPaste" label="Paste" onClick={() => void paste()} />}
      />
      <div className="h-3" />
      <SumRow label="Amount" value={quoted(preview?.amountSats, checking, ticker)} />
      <SumRow label="Network Fee" value={quoted(preview?.feeSats, checking, ticker)} />
      <SumRow label="You Receive" value={quoted(preview?.receiveSats, checking, ticker)} />
    </Panel>
  );
}
