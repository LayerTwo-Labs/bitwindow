'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useMemo, useRef, useState } from 'react';
import { encode } from 'uqr';
import { Dialog } from '@/components/dialog';
import { CaretLeftIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { useNotifyTx } from '@/components/notifications';
import { Button, Card, copyText, DotsMenu, IconButton, InlineError } from '@/components/ui';
import { cameraScanSupported, UrScanner } from '@/components/ur-scanner';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { downloadFile } from '@/lib/csv';
import {
  base64ToBytes,
  broadcastSignedPsbt,
  compactPsbt,
  isBase64Psbt,
  psbtFileText,
  reviewRows,
  SignedPsbtError,
} from '@/lib/psbt';
import { keys, useNetwork, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { encodePsbtFrames } from '@/lib/ur';

const textArea =
  'w-full resize-none rounded-control bg-sunken px-4 py-[10px] font-mono text-[16px] break-all text-ink outline-none placeholder:text-ink-2 focus:outline-2 focus:outline-offset-1 focus:outline-accent/60 sm:text-[13px]';

function ReviewRow({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex flex-col gap-0.5 py-1 text-[13px] sm:flex-row sm:gap-0">
      <div className="shrink-0 text-ink-2 sm:w-[160px]">{label}</div>
      <div className="min-w-0 flex-1 break-all text-ink-2">{value}</div>
    </div>
  );
}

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

/** Paste an unsigned PSBT, review what it pays, and run it through an external (airgap) signer. */
export function PsbtSigner() {
  const network = useNetwork();
  const queryClient = useQueryClient();
  const walletId = useWallets().data?.activeWalletId || null;
  const [text, setText] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [txid, setTxid] = useState<string | null>(null);
  const [signing, setSigning] = useState<{ psbt: string; walletId: string } | null>(null);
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
      const res = await decoded.refetch();
      if (res.error || !res.data) {
        return;
      }
    }
    setError(null);
    setSigning({ psbt, walletId });
  };

  const shownError = error ?? readError;
  return (
    <Card className="flex shrink-0 flex-col gap-4 p-4">
      <div className="flex flex-col gap-0.5">
        <h2 className="text-[16px] font-semibold">PSBT Signer</h2>
        <p className="text-[13px] text-ink-2">Paste an unsigned PSBT to sign it with an external (airgap) signer</p>
      </div>
      <InlineError>{shownError}</InlineError>
      <textarea
        aria-label="base64 PSBT"
        placeholder="base64 PSBT"
        rows={6}
        spellCheck={false}
        value={text}
        onChange={(e) => {
          setText(e.target.value);
          setError(null);
          if (compactPsbt(e.target.value) !== '') {
            setTxid(null);
          }
        }}
        className={textArea}
      />
      {review && (
        <div className="flex flex-col">
          <div className="mb-1 text-[13px]">Transaction</div>
          {review.warningMessage.trim() !== '' && (
            <div role="alert" className="mb-1 rounded-control bg-chip px-3 py-2 text-[13px] text-accent">
              {review.warningMessage}
            </div>
          )}
          {reviewRows(review, network.ticker).map((row, i) => (
            <ReviewRow key={`${row.label}-${i}`} label={row.label} value={row.value} />
          ))}
        </div>
      )}
      {txid && (
        <div className="flex flex-col">
          <div className="mb-1 text-[13px]">Broadcast</div>
          <ReviewRow label="TXID" value={txid} />
        </div>
      )}
      <div>
        <Button onClick={() => void start()}>Sign with external signer</Button>
      </div>
      {signing && (
        <AirgapDialog
          walletId={signing.walletId}
          unsigned={signing.psbt}
          onClose={() => setSigning(null)}
          onBroadcast={(id) => {
            setSigning(null);
            setText('');
            setTxid(id);
            void queryClient.invalidateQueries({ queryKey: keys.l1 });
          }}
        />
      )}
    </Card>
  );
}

/** The unsigned PSBT as an animated UR QR, six frames a second. */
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
      <div className="rounded-card border border-line bg-white p-4">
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

/** Export the unsigned PSBT to an external signer, import the signed one, then combine, finalize and broadcast it. */
export function AirgapDialog({
  walletId,
  unsigned,
  onClose,
  onBroadcast,
}: {
  walletId: string;
  unsigned: string;
  onClose: () => void;
  onBroadcast: (txid: string) => void;
}) {
  const wallet = useClient(WalletManagerService);
  const notifyTx = useNotifyTx();
  const [stage, setStage] = useState<'export' | 'import'>('export');
  const [signed, setSigned] = useState('');
  const [password, setPassword] = useState('');
  const [scanning, setScanning] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [broadcastError, setBroadcastError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const fileInput = useRef<HTMLInputElement>(null);
  const bytes = useMemo(() => base64ToBytes(unsigned), [unsigned]);
  const exporting = stage === 'export';

  const finish = async (signedPsbt: string) => {
    if (busy) {
      return;
    }
    const options = withWalletPassword(password);
    setPassword('');
    setBusy(true);
    setBroadcastError(null);
    try {
      const txid = await broadcastSignedPsbt(wallet, { walletId, unsigned, signed: signedPsbt }, options);
      notifyTx('Transaction broadcast', txid);
      onBroadcast(txid);
    } catch (err) {
      setBroadcastError(err instanceof SignedPsbtError ? err.message : `Failed to broadcast: ${errorText(err)}`);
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
    setError(null);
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

  const menu = exporting
    ? [
        {
          label: 'Copy base64',
          onSelect: () =>
            void copyText(unsigned).then(
              () => setNotice('Unsigned PSBT copied'),
              (err: unknown) => setNotice(errorText(err)),
            ),
        },
        {
          label: 'Save .psbt',
          onSelect: () => {
            downloadFile(`unsigned_${Date.now()}.psbt`, bytes.slice(), 'application/octet-stream');
            setNotice('Saved unsigned PSBT');
          },
        },
      ]
    : [
        ...(cameraScanSupported() ? [{ label: 'Scan signed QR', onSelect: () => setScanning(true) }] : []),
        { label: 'Load from file', onSelect: () => fileInput.current?.click() },
      ];

  return (
    <Dialog
      title="External signer (airgap)"
      subtitle={exporting ? 'Show this unsigned PSBT to your signer' : 'Import the signed PSBT'}
      closable={!busy}
      onClose={onClose}
      onSubmit={
        exporting
          ? () => {
              setNotice(null);
              setStage('import');
            }
          : confirm
      }
      headerStart={
        exporting ? null : (
          <IconButton
            label="Back"
            disabled={busy}
            onClick={() => {
              setNotice(null);
              setStage('export');
              setScanning(false);
            }}
          >
            <CaretLeftIcon size={14} />
          </IconButton>
        )
      }
      headerEnd={<DotsMenu label="Signer menu" items={menu} />}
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
      {notice && <div className="text-[12px] text-ink-2">{notice}</div>}
      {exporting ? (
        <AnimatedUrQr psbt={bytes} />
      ) : (
        <div className="flex flex-col gap-4">
          {scanning && (
            <UrScanner
              onComplete={(psbt) => {
                setSigned(psbt);
                setScanning(false);
                setError(null);
                void finish(psbt);
              }}
            />
          )}
          <div>
            <label htmlFor="signed-psbt" className="mb-2 block text-[12px] font-semibold">
              Or paste signed PSBT (base64)
            </label>
            <textarea
              id="signed-psbt"
              placeholder="cHNidP8B..."
              rows={4}
              spellCheck={false}
              value={signed}
              onChange={(e) => {
                setSigned(e.target.value);
                setScanning(false);
              }}
              className={textArea}
            />
          </div>
          <WalletPasswordField id="airgap-password" value={password} onChange={setPassword} />
        </div>
      )}
      <InlineError>{exporting ? null : (error ?? broadcastError)}</InlineError>
      {exporting ? (
        <Button type="submit" className="w-full">
          Next: import signed
        </Button>
      ) : (
        <Button type="submit" className="w-full" busy={busy} disabled={scanning}>
          Confirm signed
        </Button>
      )}
    </Dialog>
  );
}
