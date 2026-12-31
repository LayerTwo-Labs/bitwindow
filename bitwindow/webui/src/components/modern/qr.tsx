'use client';

import { useEffect, useMemo, useState } from 'react';
import { CopyAddress } from '@/components/modern/copy';
import { plainError, Spinner } from '@/components/modern/parts';
import { loadWalletCore, type QrMatrix, qrEncode, walletCoreLoaded } from '@/lib/wallet-core';

/** The QR code of text, or null while the wallet core loads. */
export function useQrMatrix(text: string): QrMatrix | null {
  const [ready, setReady] = useState(walletCoreLoaded);
  const [error, setError] = useState<unknown>(null);
  useEffect(() => {
    if (ready) {
      return;
    }
    let live = true;
    loadWalletCore().then(
      () => live && setReady(true),
      (err: unknown) => live && setError(err),
    );
    return () => {
      live = false;
    };
  }, [ready]);
  const code = useMemo(() => (ready ? qrEncode(text) : null), [ready, text]);
  if (error) {
    throw error;
  }
  return code;
}

/** An SVG path with one unit square for each dark module. */
export function qrPath(code: QrMatrix): string {
  let d = '';
  for (let y = 0; y < code.size; y++) {
    for (let x = 0; x < code.size; x++) {
      if (code.modules[y * code.size + x]) {
        d += `M${x} ${y}h1v1h-1z`;
      }
    }
  }
  return d;
}

/** text as a QR code in the colour of the text. */
export function QrCode({ text, size }: { text: string; size: number }) {
  const code = useQrMatrix(text);
  const d = useMemo(() => (code ? qrPath(code) : ''), [code]);
  return (
    <svg width={size} height={size} viewBox={`0 0 ${code?.size ?? 1} ${code?.size ?? 1}`} shapeRendering="crispEdges" aria-label="QR code" role="img">
      <path d={d} fill="currentColor" />
    </svg>
  );
}

/** An address as a black QR code on a white field in both themes, over its text. A tap on the text copies it. */
export function Qr({
  data,
  address,
  error,
}: {
  /** What the code holds. Null shows the error, or a spinner. */
  data: string | null;
  /** Shows under the code. */
  address?: string;
  error?: string | null;
}) {
  return (
    <div className="flex flex-col items-center pt-1 pb-4">
      {data ? (
        <div className="rounded-[12px] bg-white p-3 text-black">
          <QrCode text={data} size={190} />
        </div>
      ) : (
        <div className="flex size-[214px] items-center justify-center text-center">
          {error ? <span className="text-[14px] text-negative">{plainError(error)}</span> : <Spinner />}
        </div>
      )}
      {address && data && (
        <CopyAddress address={address} center className="mt-4 max-w-full rounded-[6px] px-1 text-center hover:bg-ink/[0.03]" />
      )}
    </div>
  );
}
