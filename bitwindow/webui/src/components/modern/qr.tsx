'use client';

import { useMemo } from 'react';
import { encode } from 'uqr';
import { Address, plainError, Spinner } from '@/components/modern/parts';

/** text as a QR code in the colour of the text. */
export function QrCode({ text, size }: { text: string; size: number }) {
  const path = useMemo(() => {
    const qr = encode(text, { border: 0 });
    let d = '';
    qr.data.forEach((row, y) => {
      row.forEach((on, x) => {
        if (on) {
          d += `M${x} ${y}h1v1h-1z`;
        }
      });
    });
    return { d, size: qr.size };
  }, [text]);
  return (
    <svg width={size} height={size} viewBox={`0 0 ${path.size} ${path.size}`} shapeRendering="crispEdges" aria-label="QR code" role="img">
      <path d={path.d} fill="currentColor" />
    </svg>
  );
}

/** An address as a black QR code on a white field in both themes, over its text. A tap on the text copies it. */
export function Qr({
  data,
  address,
  error,
  onCopy,
}: {
  /** What the code holds. Null shows the error, or a spinner. */
  data: string | null;
  /** Shows under the code. */
  address?: string;
  error?: string | null;
  onCopy?: () => void;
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
        <button type="button" aria-label="Copy address" onClick={onCopy} className="mt-4 max-w-full rounded-[6px] px-1 text-center hover:bg-ink/[0.03]">
          <Address address={address} center />
        </button>
      )}
    </div>
  );
}
