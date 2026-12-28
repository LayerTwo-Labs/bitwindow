'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field } from '@/components/modern/field';
import { Panel } from '@/components/modern/page';
import {
  BigValue,
  Button,
  ChoiceRow,
  FormError,
  GroupTitle,
  Note,
  SkeletonRows,
  Spinner,
  ValueRow,
} from '@/components/modern/parts';
import { ReceiptButtons } from '@/components/modern/receipt';
import { copyText } from '@/components/ui';
import {
  type CancelPlan,
  type PreviewBumpFeeResponse,
  type PreviewCpfpResponse,
  WalletManagerService,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { bumpFeeChoices, estimateFailedText, feePreviewErrorDelay, noEstimateText, reasonSentence, typedFeeRate } from '@/lib/cpfp';
import { shortId } from '@/lib/format';
import { keys } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';
import { useMoneyOf } from '@/lib/unit';

const speeds = [
  { target: 1, title: 'Fast', blocks: '1 block', icon: 'zap' },
  { target: 3, title: 'Medium', blocks: '3 blocks', icon: 'clock' },
  { target: 6, title: 'Slow', blocks: '6 blocks', icon: 'hourglass' },
] as const;

type Estimate = { rate: number | null; error: string | null };

/** The fee rate of each speed, read one time. */
function useEstimates(): Map<number, Estimate> {
  const wallet = useClient(WalletManagerService);
  const [estimates, setEstimates] = useState(new Map<number, Estimate>());
  useEffect(() => {
    let live = true;
    for (const { target } of speeds) {
      wallet.estimateFee({ confTarget: target }).then(
        (res) =>
          live &&
          setEstimates((m) =>
            new Map(m).set(target, res.satPerVbyte > 0 ? { rate: res.satPerVbyte, error: null } : { rate: null, error: noEstimateText(target) }),
          ),
        (err) => live && setEstimates((m) => new Map(m).set(target, { rate: null, error: estimateFailedText(target, errorText(err)) })),
      );
    }
    return () => {
      live = false;
    };
  }, [wallet]);
  return estimates;
}

/** A preview of a fee change that follows the typed rate. A slower answer to an older rate never wins. */
function useFeePreview<T>(load: (rate: bigint) => Promise<T>, rateOf: (preview: T) => bigint, unit: string) {
  const [rateText, setRateText] = useState('');
  const [preview, setPreview] = useState<T | null>(null);
  const [loading, setLoading] = useState(true);
  const [stale, setStale] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const requestId = useRef(0);
  const changedAt = useRef(0);
  const mounted = useRef(true);
  const first = useRef(true);
  const loadRef = useRef(load);
  loadRef.current = load;
  const current = (id: number) => mounted.current && id === requestId.current;

  const run = async (text: string, typed: boolean) => {
    const id = ++requestId.current;
    const typedRate = typedFeeRate(text, unit);
    if (typedRate.error) {
      setLoading(false);
      setStale(true);
      setError(null);
      return;
    }
    setLoading(true);
    setError(null);
    try {
      const next = await loadRef.current(BigInt(typedRate.rate ?? 0));
      if (!current(id)) {
        return;
      }
      if (first.current && text === '') {
        setRateText(rateOf(next).toString());
      }
      first.current = false;
      setPreview(next);
      setStale(false);
      setLoading(false);
    } catch (err) {
      if (!current(id)) {
        return;
      }
      const show = () => {
        setError(errorText(err));
        setStale(true);
        setLoading(false);
      };
      const wait = feePreviewErrorDelay - (Date.now() - changedAt.current);
      if (!typed || wait <= 0) {
        show();
        return;
      }
      setTimeout(() => current(id) && show(), wait);
    }
  };
  const runRef = useRef(run);
  runRef.current = run;

  useEffect(() => {
    mounted.current = true;
    void runRef.current('', false);
    return () => {
      mounted.current = false;
    };
  }, []);

  const type = (text: string) => {
    setRateText(text);
    changedAt.current = Date.now();
    void run(text, true);
  };
  const pick = (rate: number) => {
    const text = Math.ceil(rate).toString();
    setRateText(text);
    void run(text, false);
  };
  const { rate, error: rateError } = typedFeeRate(rateText, unit);
  return { rateText, rate, rateError, preview, loading, stale, error, setError, type, pick };
}

/** The estimated fee rates, and a field for another rate. */
function RateFields({
  estimates,
  rateText,
  rate,
  rateError,
  suggested,
  loading,
  unit,
  onType,
  onPick,
  onEstimateError,
}: {
  estimates: Map<number, Estimate>;
  rateText: string;
  rate: number | null;
  rateError: string | null;
  suggested: string;
  loading: boolean;
  unit: string;
  onType: (text: string) => void;
  onPick: (rate: number) => void;
  onEstimateError: (error: string) => void;
}) {
  return (
    <>
      {speeds.map((s) => {
        const e = estimates.get(s.target);
        return (
          <ChoiceRow
            key={s.target}
            icon={s.icon}
            title={s.title}
            subtitle={s.blocks}
            value={e === undefined ? '' : e.rate !== null ? `${Math.ceil(e.rate)} ${unit}` : '-'}
            selected={e?.rate != null && rate === Math.ceil(e.rate)}
            onClick={() => {
              if (e?.rate != null) {
                onPick(e.rate);
              } else if (e?.error) {
                onEstimateError(e.error);
              }
            }}
          />
        );
      })}
      <div className="pt-1 pb-2">
        <Field
          label="Fee Rate"
          value={rateText}
          onChange={onType}
          placeholder={suggested}
          inputMode="numeric"
          error={rateError}
          trailing={<span className="flex h-[22px] items-center text-ink-2">{loading ? <Spinner size={16} /> : unit}</span>}
        />
      </div>
    </>
  );
}

function TxidRow({ txid }: { txid: string }) {
  return <ValueRow label="Transaction ID" value={shortId(txid)} title={txid} onClick={() => void copyText(txid)} />;
}

const rateText = (rate: number, unit: string) => `${rate.toFixed(1)} ${unit}`;

/** Replaces txid with a transaction that pays a higher fee, or cancels it. Its steps can also accelerate it. */
export function BumpFeePanel({
  txid,
  ticker,
  onBack,
  onAccelerate,
  onDone,
  onClose,
}: {
  txid: string;
  ticker: Ticker;
  onBack?: () => void;
  onAccelerate: () => void;
  /** The wallet replaced or cancelled txid. */
  onDone: () => void;
  onClose: () => void;
}) {
  const money = useMoneyOf(ticker);
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const unit = `${ticker.subunitSingular}/vB`;
  const estimates = useEstimates();
  const fee = useFeePreview<PreviewBumpFeeResponse>(
    (newFeeRate) => wallet.previewBumpFee({ txid, newFeeRate }),
    (p) => p.suggestedFeeRate,
    unit,
  );
  const [sending, setSending] = useState(false);
  const [cancelling, setCancelling] = useState(false);
  const preview = fee.preview;
  const choices = preview ? bumpFeeChoices(preview) : null;
  const showReplace = choices?.showReplace ?? true;
  const showAccelerate = choices?.showAccelerate ?? false;
  const showCancel = preview ? preview.cancel !== undefined || (preview.canReplace && preview.cancelReason !== '') : false;
  const rateFails = fee.rateError !== null || fee.stale;
  const plan = rateFails ? undefined : preview?.plan;
  const reason = rateFails ? '' : (choices?.reason ?? '');
  const sats = (n: bigint) => money.coin(n);

  const send = async (action: () => Promise<unknown>) => {
    setSending(true);
    fee.setError(null);
    try {
      await action();
      await queryClient.invalidateQueries({ queryKey: keys.l1 });
      onDone();
    } catch (err) {
      fee.setError(errorText(err));
      setSending(false);
    }
  };

  if (cancelling && preview) {
    const cancel: CancelPlan | undefined = preview.cancel;
    return (
      <Panel
        title="Cancel the Transaction"
        onClose={onClose}
        onBack={() => setCancelling(false)}
        busy={sending}
        footer={
          <>
            {!cancel && <FormError error={reasonSentence(preview.cancelReason)} />}
            <FormError error={fee.error} />
            <Button
              label="Cancel Transaction"
              destructive
              loading={sending}
              onClick={cancel && !sending ? () => void send(() => wallet.cancelTransaction({ txid, maxFeeSats: cancel.feeSats })) : null}
            />
          </>
        }
      >
        {cancel && (
          <>
            <BigValue value={sats(cancel.recoveredSats)} detail="Returns to this wallet" />
            <ValueRow label="Fee" value={sats(cancel.feeSats)} />
          </>
        )}
        <TxidRow txid={txid} />
        {cancel && cancel.alsoCancels.length > 0 && (
          <>
            <GroupTitle>Also Cancels</GroupTitle>
            {cancel.alsoCancels.map((t) => (
              <ValueRow
                key={t.txid}
                label={shortId(t.txid)}
                value={t.inWallet ? sats(t.netSats) : 'Not in this wallet'}
                onClick={() => void copyText(t.txid)}
              />
            ))}
            <Note>
              {cancel.alsoCancels.length === 1
                ? 'This also cancels 1 later transaction that spends this one.'
                : `This also cancels ${cancel.alsoCancels.length} later transactions that spend this one.`}
            </Note>
          </>
        )}
      </Panel>
    );
  }

  return (
    <Panel
      title="Bump the Fee"
      onClose={onClose}
      onBack={onBack}
      busy={sending}
      menu={showAccelerate && showReplace ? [{ label: 'Accelerate (CPFP)', onSelect: onAccelerate }] : undefined}
      footer={
        <ReceiptButtons>
          <FormError error={fee.error} />
          {showReplace ? (
            <Button
              label="Replace Transaction"
              loading={sending}
              onClick={
                plan && !fee.loading
                  ? () => void send(() => wallet.bumpFee({ txid, newFeeRate: BigInt(fee.rate ?? 0) }))
                  : null
              }
            />
          ) : (
            showAccelerate && <Button label="Accelerate (CPFP)" onClick={onAccelerate} />
          )}
          {showCancel && <Button label="Cancel the Transaction" secondary onClick={() => setCancelling(true)} />}
        </ReceiptButtons>
      }
    >
      {preview === null ? (
        !fee.error && <SkeletonRows label="Loading the fee" />
      ) : (
        <>
          <RateFields
            estimates={estimates}
            rateText={fee.rateText}
            rate={fee.rate}
            rateError={fee.rateError}
            suggested={`${preview.suggestedFeeRate}`}
            loading={fee.loading}
            unit={unit}
            onType={fee.type}
            onPick={fee.pick}
            onEstimateError={fee.setError}
          />
          <ValueRow label="Fee Now" value={`${sats(preview.oldFeeSats)} · ${rateText(preview.oldFeeRateSatVb, unit)}`} />
          {plan && (
            <>
              <ValueRow label="New Fee" value={`${sats(plan.newFeeSats)} · ${rateText(plan.newFeeRateSatVb, unit)}`} />
              <ValueRow label="You Pay More" value={sats(plan.extraFeeSats)} />
              <ValueRow
                label="Take the Fee From"
                value={
                  <span className="whitespace-pre-line">
                    {`${plan.reducesPayment ? 'Payment' : 'Change'} · output ${plan.feeFromVout}\n${sats(plan.amountBeforeSats)} →\n${plan.outputRemoved ? 'goes away' : sats(plan.amountAfterSats)}`}
                  </span>
                }
              />
              {plan.reducesPayment && (
                <FormError error={`The recipient of output ${plan.feeFromVout} gets ${sats(plan.extraFeeSats)} less.`} />
              )}
            </>
          )}
          {reason && (
            <div className="pt-2">
              <FormError error={reason} />
            </div>
          )}
          <TxidRow txid={txid} />
          <ValueRow label="Inputs" value={`${preview.inputCount} coins · ${preview.vsizeVbytes} vB`} />
        </>
      )}
    </Panel>
  );
}

/** Spends an output of txid with a child that pays for both. */
export function CpfpPanel({
  txid,
  ticker,
  onBack,
  onAccelerated,
  onClose,
}: {
  txid: string;
  ticker: Ticker;
  onBack?: () => void;
  onAccelerated: (childTxid: string) => void;
  onClose: () => void;
}) {
  const money = useMoneyOf(ticker);
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const unit = `${ticker.subunitSingular}/vB`;
  const estimates = useEstimates();
  const fee = useFeePreview<PreviewCpfpResponse>(
    (targetFeeRate) => wallet.previewCpfp({ parentTxid: txid, targetFeeRate }),
    (p) => p.targetFeeRate,
    unit,
  );
  const [sending, setSending] = useState(false);
  const preview = fee.preview;
  const ready =
    preview !== null &&
    !preview.reason &&
    fee.rateError === null &&
    !fee.stale &&
    !fee.loading &&
    (fee.rate === null || Number(preview.targetFeeRate) === fee.rate);
  const sats = (n: bigint) => money.coin(n);
  const shown = fee.rateError === null && !fee.stale;

  const accelerate = async (plan: PreviewCpfpResponse) => {
    setSending(true);
    fee.setError(null);
    try {
      const res = await wallet.createCpfp({ parentTxid: txid, parentVout: plan.parentVout, targetFeeRate: plan.targetFeeRate });
      void queryClient.invalidateQueries({ queryKey: keys.l1 });
      onAccelerated(res.childTxid);
    } catch (err) {
      fee.setError(errorText(err));
      setSending(false);
    }
  };

  const vsize = preview ? Number(preview.paidForVsizeVbytes) : 0;
  return (
    <Panel
      title="Accelerate (CPFP)"
      onClose={onClose}
      onBack={onBack}
      busy={sending}
      footer={
        <>
          <FormError error={fee.error} />
          <Button
            label="Accelerate"
            loading={sending}
            onClick={ready && preview ? () => void accelerate(preview) : null}
          />
        </>
      }
    >
      {preview === null ? (
        !fee.error && <SkeletonRows label="Loading the fee" />
      ) : (
        <>
          <RateFields
            estimates={estimates}
            rateText={fee.rateText}
            rate={fee.rate}
            rateError={fee.rateError}
            suggested={`${preview.suggestedFeeRate}`}
            loading={fee.loading}
            unit={unit}
            onType={fee.type}
            onPick={fee.pick}
            onEstimateError={fee.setError}
          />
          <ValueRow
            label="Fee Now"
            value={`${sats(preview.paidForFeeSats)} · ${rateText(vsize === 0 ? 0 : Number(preview.paidForFeeSats) / vsize, unit)}`}
          />
          {shown && !preview.reason && (
            <>
              <ValueRow label="Child Fee" value={`${sats(preview.childFeeSats)} · ${preview.childVsizeVbytes} vB`} />
              <ValueRow label="Comes Back" value={sats(preview.amountBackSats)} />
              <ValueRow label="Package Rate" value={rateText(preview.packageFeeRateSatVb, unit)} />
            </>
          )}
          <ValueRow
            label="Waits On"
            value={`${preview.paidForCount} unconfirmed transaction${preview.paidForCount === 1 ? '' : 's'} · ${vsize} vB`}
          />
          <TxidRow txid={txid} />
          {shown && preview.reason && (
            <div className="pt-2">
              <FormError error={reasonSentence(preview.reason)} />
            </div>
          )}
        </>
      )}
    </Panel>
  );
}
