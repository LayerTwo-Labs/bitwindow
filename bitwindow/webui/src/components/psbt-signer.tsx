'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useEffect, useMemo, useRef, useState } from 'react';
import { encode } from 'uqr';
import { errorText } from '@/components/l1-overview';
import { copyIcon, copyLabel, useCopy } from '@/components/modern/copy';
import { Field } from '@/components/modern/field';
import { Panel, useBack } from '@/components/modern/page';
import { BigValue, Button, CardError, FactRow, FormError, Note, Row, ValueRow } from '@/components/modern/parts';
import { MorePage } from '@/components/more';
import { useNotifyTx } from '@/components/notifications';
import { TxidRow } from '@/components/txid-row';
import { cameraScanSupported, UrScanner } from '@/components/ur-scanner';
import { type DecodeTransactionResponse, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { downloadFile } from '@/lib/csv';
import { middleEllipsis } from '@/lib/explorer';
import { base64ToBytes, broadcastSignedPsbt, compactPsbt, feeRateText, isBase64Psbt, psbtFileText, SignedPsbtError } from '@/lib/psbt';
import { keys, useNetwork, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';
import { useMoneyOf } from '@/lib/unit';
import { encodePsbtFrames } from '@/lib/ur';

/** The decoded PSBT of the active wallet, or null for text that is no PSBT. */
function useDecodedPsbt(psbt: string, walletId: string | null) {
  const wallet = useClient(WalletManagerService);
  return useQuery({
    queryKey: ['psbtDecode', walletId, psbt],
    queryFn: () => wallet.decodeTransaction({ input: psbt, walletId: walletId ?? '', checkOwnership: true }),
    enabled: walletId !== null && isBase64Psbt(psbt),
    staleTime: Number.POSITIVE_INFINITY,
    retry: false,
  });
}

/** The PSBT that the external signer signs, and the wallet that broadcasts it. */
type Signing = { psbt: string; walletId: string; step: 'export' | 'import' };

/** The panel that reads an unsigned PSBT, shows what it pays, and runs it through an external (airgap) signer. */
export function PsbtSignerPanel({ onClose }: { onClose: () => void }) {
  const network = useNetwork();
  const queryClient = useQueryClient();
  const walletId = useWallets().data?.activeWalletId || null;
  const [text, setText] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [txid, setTxid] = useState<string | null>(null);
  const [signing, setSigning] = useState<Signing | null>(null);
  const [checking, setChecking] = useState(false);
  const { copy, error: copyError } = useCopy();
  const psbt = compactPsbt(text);
  const decoded = useDecodedPsbt(psbt, walletId);
  const review = decoded.data && isBase64Psbt(psbt) ? decoded.data : null;
  const readError = decoded.error ? `Could not read the PSBT: ${errorText(decoded.error)}` : null;

  const start = async () => {
    if (psbt === '') {
      setError('Paste an unsigned PSBT first');
      return;
    }
    if (!isBase64Psbt(psbt)) {
      setError('Not a valid base64 PSBT');
      return;
    }
    if (walletId === null) {
      setError('No active wallet');
      return;
    }
    if (!review) {
      setChecking(true);
      const res = await decoded.refetch();
      setChecking(false);
      if (res.error || !res.data) {
        return;
      }
    }
    setError(null);
    setSigning({ psbt, walletId, step: 'export' });
  };

  let panel: ReactNode;
  if (signing?.step === 'export') {
    panel = (
      <PsbtExportPanel
        unsigned={signing.psbt}
        onBack={() => setSigning(null)}
        onNext={() => setSigning({ ...signing, step: 'import' })}
      />
    );
  } else if (signing?.step === 'import') {
    panel = (
      <PsbtImportPanel
        walletId={signing.walletId}
        unsigned={signing.psbt}
        onBack={() => setSigning({ ...signing, step: 'export' })}
        onBroadcast={(id) => {
          setSigning(null);
          setText('');
          setTxid(id);
          void queryClient.invalidateQueries({ queryKey: keys.l1 });
        }}
      />
    );
  } else {
    panel = (
      <Panel
        title="PSBT Signer"
        onClose={onClose}
        footer={
          <>
            <FormError error={error ?? readError} />
            <Button label="Sign with External Signer" loading={checking} onClick={() => void start()} />
          </>
        }
      >
        {review && <Review decoded={review} ticker={network.ticker} onCopy={copy} />}
        {txid && (
          <>
            <FactRow icon="check" title="Broadcast" />
            <TxidRow txid={txid} />
          </>
        )}
        <CardError error={copyError} />
        <Field
          label="PSBT"
          value={text}
          onChange={(next) => {
            setText(next);
            setError(null);
            if (compactPsbt(next) !== '') {
              setTxid(null);
            }
          }}
          placeholder="base64 PSBT"
          lines={5}
        />
      </Panel>
    );
  }
  return panel;
}

/** What the PSBT pays, where its change goes, and what it costs. */
function Review({ decoded, ticker, onCopy }: { decoded: DecodeTransactionResponse; ticker: Ticker; onCopy: (text: string) => void }) {
  const money = useMoneyOf(ticker);
  const pays = decoded.outputs.filter((o) => !o.isChange);
  const change = decoded.outputs.filter((o) => o.isChange);
  const amount = (sats: bigint) => money.coin(sats);
  const address = (a: string) => (a === '' ? 'An unknown script' : a);
  return (
    <>
      <BigValue
        value={amount(pays.reduce((sum, o) => sum + o.valueSats, 0n))}
        detail={`${decoded.signedInputs} of ${decoded.inputs.length} inputs signed`}
      />
      {decoded.warningMessage.trim() !== '' && <FormError error={decoded.warningMessage} />}
      {pays.map((o) => (
        <ValueRow
          key={o.index}
          label="Pays"
          value={
            pays.length === 1 ? (
              address(o.address)
            ) : (
              <span className="whitespace-pre-line">{`${amount(o.valueSats)}\n${address(o.address)}`}</span>
            )
          }
          onClick={o.address === '' ? undefined : () => onCopy(o.address)}
        />
      ))}
      {change.map((o) => (
        <ValueRow
          key={o.index}
          label="Change"
          value={<span className="whitespace-pre-line">{`${amount(o.valueSats)}\n${middleEllipsis(address(o.address), 6)}`}</span>}
          onClick={o.address === '' ? undefined : () => onCopy(o.address)}
        />
      ))}
      <ValueRow label="Fee" value={decoded.hasFee ? amount(decoded.feeSats) : 'Unknown'} />
      <ValueRow label="Fee Rate" value={feeRateText(decoded, ticker)} />
    </>
  );
}

/** The unsigned PSBT as an animated UR QR, six frames a second, on a white field. */
export function AnimatedUrQr({ psbt }: { psbt: Uint8Array }) {
  const frames = useMemo(() => encodePsbtFrames(psbt), [psbt]);
  const [index, setIndex] = useState(0);
  useEffect(() => {
    setIndex(0);
    if (frames.length < 2) {
      return;
    }
    const timer = setInterval(() => setIndex((i) => (i + 1) % frames.length), Math.round(1000 / 6));
    return () => clearInterval(timer);
  }, [frames]);
  const qr = useMemo(() => {
    const code = encode(frames[index % frames.length].toUpperCase(), { border: 0 });
    let d = '';
    code.data.forEach((row, y) => {
      row.forEach((on, x) => {
        if (on) {
          d += `M${x} ${y}h1v1h-1z`;
        }
      });
    });
    return { d, size: code.size };
  }, [frames, index]);
  return (
    <div className="flex flex-col items-center gap-2">
      <div className="rounded-[12px] bg-white p-3">
        <svg
          viewBox={`0 0 ${qr.size} ${qr.size}`}
          shapeRendering="crispEdges"
          role="img"
          aria-label="qr code"
          className="h-auto w-[280px] max-w-[calc(100vw-100px)]"
        >
          <path d={qr.d} fill="black" />
        </svg>
      </div>
      <span className="text-[12px] text-ink-2">
        {frames.length > 1 ? `Frame ${(index % frames.length) + 1} of ${frames.length}` : 'Single frame'}
      </span>
    </div>
  );
}

/** Shows the unsigned PSBT to the external signer. */
function PsbtExportPanel({ unsigned, onBack, onNext }: { unsigned: string; onBack: () => void; onNext: () => void }) {
  const bytes = useMemo(() => base64ToBytes(unsigned), [unsigned]);
  const { copy, error, copied } = useCopy();
  return (
    <Panel title="External Signer (Airgap)" onClose={null} onBack={onBack} footer={<Button label="Next: Import Signed" onClick={onNext} />}>
      <Note>Show this unsigned PSBT to your signer</Note>
      <div className="pt-2 pb-4">
        <AnimatedUrQr psbt={bytes} />
      </div>
      <Row icon={copyIcon(copied === unsigned)} title={copyLabel(copied === unsigned, 'Copy Base64')} onClick={() => copy(unsigned)} />
      <Row
        icon="download"
        title="Save .psbt"
        onClick={() => downloadFile(`unsigned_${Date.now()}.psbt`, bytes.slice(), 'application/octet-stream')}
      />
      <CardError error={error} />
    </Panel>
  );
}

/** Takes the signed PSBT back, then combines, finalizes and broadcasts it. */
function PsbtImportPanel({
  walletId,
  unsigned,
  onBack,
  onBroadcast,
}: {
  walletId: string;
  unsigned: string;
  onBack: () => void;
  onBroadcast: (txid: string) => void;
}) {
  const wallet = useClient(WalletManagerService);
  const notifyTx = useNotifyTx();
  const [signed, setSigned] = useState('');
  const [scanning, setScanning] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const fileInput = useRef<HTMLInputElement>(null);

  const finish = async (signedPsbt: string) => {
    if (busy) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const txid = await broadcastSignedPsbt(wallet, { walletId, unsigned, signed: signedPsbt });
      notifyTx('Transaction broadcast', txid);
      onBroadcast(txid);
    } catch (err) {
      setError(err instanceof SignedPsbtError ? err.message : `Failed to broadcast: ${errorText(err)}`);
      setBusy(false);
    }
  };

  const confirm = () => {
    const text = compactPsbt(signed);
    if (text === '') {
      setError('Provide the signed PSBT first');
      return;
    }
    if (!isBase64Psbt(text)) {
      setError('Not a valid base64 PSBT');
      return;
    }
    void finish(text);
  };

  const loadFile = async (file: File) => {
    setError(null);
    try {
      setSigned(psbtFileText(new Uint8Array(await file.arrayBuffer())));
      setScanning(false);
    } catch (err) {
      setError(`Could not read file: ${err instanceof Error ? err.message : String(err)}`);
    }
  };

  return (
    <Panel
      title="Import the Signed PSBT"
      onClose={null}
      onBack={onBack}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Confirm Signed" loading={busy} onClick={scanning || busy ? null : confirm} />
        </>
      }
    >
      <input
        ref={fileInput}
        type="file"
        aria-label="Signed PSBT file"
        className="hidden"
        onChange={(e) => {
          const file = e.target.files?.[0];
          e.target.value = '';
          if (file) {
            void loadFile(file);
          }
        }}
      />
      {scanning && (
        <div className="flex justify-center pb-4">
          <UrScanner
            onComplete={(psbt) => {
              setSigned(psbt);
              setScanning(false);
              void finish(psbt);
            }}
          />
        </div>
      )}
      {cameraScanSupported() && <Row icon="qrCode" title="Scan Signed QR" onClick={() => setScanning(true)} />}
      <Row icon="folderOpen" title="Load from File" onClick={() => fileInput.current?.click()} />
      <div className="pt-2">
        <Field
          label="Or Paste Signed PSBT (Base64)"
          value={signed}
          onChange={(next) => {
            setSigned(next);
            setScanning(false);
          }}
          placeholder="cHNidP8B..."
          lines={5}
        />
      </div>
    </Panel>
  );
}

/** More, with the PSBT signer beside it. A phone shows it over the whole screen. */
export function PsbtSignerPage() {
  const back = useBack();
  return <MorePage panel={<PsbtSignerPanel onClose={back} />} phonePage />;
}
