'use client';

import { useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useEffect, useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CaretDownIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Button, DetailGroup, DetailLine, InlineError, Menu, StackedDetail, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { type PreviewCpfpResponse, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  estimateFailedText,
  estimateTargets,
  feePreviewErrorDelay,
  noEstimateText,
  reasonSentence,
  typedFeeRate,
} from '@/lib/cpfp';
import { formatCoin } from '@/lib/format';
import { keys } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';

/** Spends an unconfirmed output of txid with a child that lifts it to a target fee rate. */
export function CpfpDialog({
  txid,
  ticker,
  onClose,
  onAccelerated,
}: {
  txid: string;
  ticker: Ticker;
  onClose: () => void;
  onAccelerated: (childTxid: string) => void;
}) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('cpfp-password');
  const unit = `${ticker.subunitSingular}/vB`;
  const [rateText, setRateText] = useState('');
  const [preview, setPreview] = useState<PreviewCpfpResponse | null>(null);
  const [loading, setLoading] = useState(true);
  const [sending, setSending] = useState(false);
  // Set when a preview fails: the plan on screen answers an older rate.
  const [stale, setStale] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // A slower answer to an older rate must not overwrite the newer one.
  const requestId = useRef(0);
  const changedAt = useRef(0);
  const mounted = useRef(true);
  const hasPreview = useRef(false);

  const current = (id: number) => mounted.current && id === requestId.current;

  const loadPreview = async (text: string, typed: boolean) => {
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
      const next = await wallet.previewCpfp({ parentTxid: txid, targetFeeRate: BigInt(typedRate.rate ?? 0) });
      if (!current(id)) {
        return;
      }
      if (!hasPreview.current && text === '') {
        setRateText(next.targetFeeRate.toString());
      }
      hasPreview.current = true;
      setPreview(next);
      setStale(false);
      setLoading(false);
    } catch (err) {
      if (!current(id)) {
        return;
      }
      const showError = () => {
        setError(errorText(err));
        setStale(true);
        setLoading(false);
      };
      const wait = feePreviewErrorDelay - (Date.now() - changedAt.current);
      if (!typed || wait <= 0) {
        showError();
        return;
      }
      setTimeout(() => current(id) && showError(), wait);
    }
  };

  // biome-ignore lint/correctness/useExhaustiveDependencies: the first preview runs one time per dialog.
  useEffect(() => {
    mounted.current = true;
    void loadPreview('', false);
    return () => {
      mounted.current = false;
    };
  }, []);

  const onRateChanged = (text: string) => {
    setRateText(text);
    changedAt.current = Date.now();
    requestId.current++;
    setLoading(true);
    setStale(false);
    setError(null);
    void loadPreview(text, true);
  };

  const applyEstimate = async (target: number) => {
    if (sending) {
      return;
    }
    const id = ++requestId.current;
    setLoading(true);
    setStale(false);
    setError(null);
    let rate: number | null = null;
    let estimateError: string | null = null;
    try {
      const res = await wallet.estimateFee({ confTarget: target });
      if (res.satPerVbyte > 0) {
        rate = res.satPerVbyte;
      } else {
        estimateError = noEstimateText(target);
      }
    } catch (err) {
      estimateError = estimateFailedText(target, errorText(err));
    }
    // A rate typed while the estimate ran is newer than the estimate.
    if (!current(id)) {
      return;
    }
    if (rate === null) {
      setError(estimateError);
      setLoading(false);
      setStale(true);
      return;
    }
    const text = Math.ceil(rate).toString();
    setRateText(text);
    await loadPreview(text, false);
  };

  const { rate, error: rateError } = typedFeeRate(rateText, unit);
  // An empty field asks for the backend's rate, so any target answers it.
  const ready =
    preview !== null && !preview.reason && rateError === null && (rate === null || Number(preview.targetFeeRate) === rate);
  const failed = preview === null && !loading && error !== null;

  const accelerate = async () => {
    if (!ready || loading || sending || stale || !preview) {
      return;
    }
    const passwordOptions = walletPassword.take();
    setSending(true);
    setError(null);
    try {
      const res = await wallet.createCpfp(
        { parentTxid: txid, parentVout: preview.parentVout, targetFeeRate: preview.targetFeeRate },
        passwordOptions,
      );
      onAccelerated(res.childTxid);
      void queryClient.invalidateQueries({ queryKey: keys.l1 });
    } catch (err) {
      if (!mounted.current) {
        return;
      }
      setError(errorText(err));
      setSending(false);
    }
  };

  let body: ReactNode;
  if (failed) {
    body = <InlineError>{error}</InlineError>;
  } else if (preview === null) {
    body = <div className="py-12 text-center text-[13px] text-ink-2">Loading</div>;
  } else {
    const vsize = Number(preview.paidForVsizeVbytes);
    const count = preview.paidForCount;
    const nowRate = vsize === 0 ? 0 : Number(preview.paidForFeeSats) / vsize;
    body = (
      <>
        <DetailGroup title="This transaction">
          <StackedDetail label="Transaction ID" value={txid} />
        </DetailGroup>
        <DetailGroup>
          <DetailLine label="Waits on" value={`${count} unconfirmed transaction${count === 1 ? '' : 's'} · ${vsize} vB`} />
          <DetailLine label="Fee now" value={`${formatCoin(preview.paidForFeeSats, ticker.symbol)} · ${nowRate.toFixed(1)} ${unit}`} />
        </DetailGroup>
        <div className="flex flex-col gap-2">
          <label htmlFor="cpfp-rate" className="text-[13px] font-semibold">
            Target fee rate
          </label>
          <div className="flex items-center gap-2">
            <TextInput
              id="cpfp-rate"
              className="min-w-0 flex-1"
              inputMode="numeric"
              value={rateText}
              placeholder={preview.suggestedFeeRate.toString()}
              disabled={sending}
              onChange={(e) => onRateChanged(e.target.value)}
              trailing={<span className="text-[13px] text-ink-2">{unit}</span>}
            />
            <Menu
              items={estimateTargets.map((t) => ({ label: t.label, onSelect: () => void applyEstimate(t.target) }))}
              trigger={(toggle) => (
                <Button variant="secondary" className="h-10 gap-1" onClick={toggle} disabled={sending}>
                  Estimate
                  <CaretDownIcon size={10} className="text-ink-2" />
                </Button>
              )}
            />
          </div>
          <InlineError>{rateError}</InlineError>
        </div>
        {rateError === null && !preview.reason && (
          <DetailGroup>
            <DetailLine
              label="Child fee"
              value={`${formatCoin(preview.childFeeSats, ticker.symbol)} · ${preview.childVsizeVbytes} vB`}
            />
            <DetailLine label="Comes back" value={formatCoin(preview.amountBackSats, ticker.symbol)} />
            <DetailLine label="Package rate" value={`${preview.packageFeeRateSatVb.toFixed(1)} ${unit}`} />
          </DetailGroup>
        )}
        {rateError === null && preview.reason && <InlineError>{reasonSentence(preview.reason)}</InlineError>}
        {loading && !sending && <div className="text-[13px] text-ink-2">…</div>}
        <InlineError>{error}</InlineError>
      </>
    );
  }

  return (
    <Dialog title="Accelerate (CPFP)" onClose={onClose} onSubmit={() => void accelerate()} closable={!sending}>
      {body}
      {walletPassword.field}
      <Button type="submit" className="w-full" disabled={!ready || loading || sending || stale}>
        {sending ? 'Accelerating...' : 'Accelerate'}
      </Button>
    </Dialog>
  );
}
