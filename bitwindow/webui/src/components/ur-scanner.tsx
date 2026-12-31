'use client';

import { useEffect, useRef, useState } from 'react';
import { Card } from '@/components/ui';
import { bytesToBase64 } from '@/lib/psbt';
import { UrDecoder } from '@/lib/ur';
import { loadWalletCore, qrDecode } from '@/lib/wallet-core';

/** True when the browser can open a camera: a secure page with the media API. */
export function cameraScanSupported(): boolean {
  return typeof window !== 'undefined' && window.isSecureContext && !!navigator.mediaDevices?.getUserMedia;
}

/** What one scanned frame does to the capture. */
export type ScanStep<T = string> = { decoder: UrDecoder; done: T | null; note: string | null };

/** Feeds one QR text to the decoder. A frame of another PSBT starts a new capture. */
export function scanFrame(decoder: UrDecoder, raw: string): ScanStep {
  if (!raw.toLowerCase().startsWith('ur:crypto-psbt/')) {
    return { decoder, done: null, note: null };
  }
  let current = decoder;
  let note: string | null = null;
  try {
    current.receive(raw);
  } catch {
    current = new UrDecoder();
    try {
      current.receive(raw);
    } catch {
      return { decoder: current, done: null, note: null };
    }
    return { decoder: current, done: null, note: 'Different PSBT detected, restarting' };
  }
  if (!current.complete) {
    return { decoder: current, done: null, note };
  }
  try {
    return { decoder: current, done: bytesToBase64(current.result()), note: null };
  } catch (err) {
    note = err instanceof Error ? err.message : String(err);
    return { decoder: new UrDecoder(), done: null, note };
  }
}

/** A live camera view that puts an animated UR QR back together. With no scan it reads a `ur:crypto-psbt`. */
export function UrScanner<T = string>({
  onComplete,
  scan = scanFrame as unknown as (decoder: UrDecoder, raw: string) => ScanStep<T>,
  newDecoder = () => new UrDecoder(),
}: {
  onComplete: (result: T) => void;
  scan?: (decoder: UrDecoder, raw: string) => ScanStep<T>;
  newDecoder?: () => UrDecoder;
}) {
  const video = useRef<HTMLVideoElement>(null);
  const decoder = useRef(newDecoder());
  const read = useRef(scan);
  read.current = scan;
  const done = useRef(false);
  const finish = useRef(onComplete);
  finish.current = onComplete;
  const [progress, setProgress] = useState<{ received: number; expected: number | null }>({
    received: 0,
    expected: null,
  });
  const [note, setNote] = useState<string | null>(null);
  const [cameraError, setCameraError] = useState<string | null>(null);

  useEffect(() => {
    let stream: MediaStream | null = null;
    let frame = 0;
    let stopped = false;
    const canvas = document.createElement('canvas');
    const context = canvas.getContext('2d', { willReadFrequently: true });
    const tick = () => {
      if (stopped || done.current) {
        return;
      }
      const el = video.current;
      if (el && context && el.readyState >= el.HAVE_CURRENT_DATA && el.videoWidth > 0) {
        canvas.width = el.videoWidth;
        canvas.height = el.videoHeight;
        context.drawImage(el, 0, 0);
        const image = context.getImageData(0, 0, canvas.width, canvas.height);
        const text = qrDecode(image.data, image.width, image.height);
        if (text) {
          const step = read.current(decoder.current, text);
          decoder.current = step.decoder;
          setProgress({ received: step.decoder.received, expected: step.decoder.expected });
          setNote(step.note);
          if (step.done !== null) {
            done.current = true;
            finish.current(step.done);
            return;
          }
        }
      }
      frame = requestAnimationFrame(tick);
    };
    navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false }).then(
      (media) => {
        if (stopped) {
          for (const track of media.getTracks()) {
            track.stop();
          }
          return;
        }
        stream = media;
        if (video.current) {
          video.current.srcObject = media;
          void video.current
            .play()
            .catch((err: unknown) => setCameraError(err instanceof Error ? err.name : String(err)));
        }
        loadWalletCore().then(
          () => {
            frame = requestAnimationFrame(tick);
          },
          (err: unknown) => setCameraError(err instanceof Error ? err.message : String(err)),
        );
      },
      (err: unknown) => setCameraError(err instanceof Error ? err.name : String(err)),
    );
    return () => {
      stopped = true;
      cancelAnimationFrame(frame);
      for (const track of stream?.getTracks() ?? []) {
        track.stop();
      }
    };
  }, []);

  return (
    <div className="flex flex-col items-center gap-2">
      <Card className="flex h-[280px] w-[280px] max-w-full items-center justify-center overflow-hidden p-4">
        {cameraError ? (
          <span className="text-center text-[13px] text-ink-2">Camera error: {cameraError}</span>
        ) : (
          <video ref={video} muted playsInline aria-label="Camera" className="h-full w-full object-cover" />
        )}
      </Card>
      <span className="text-[12px] text-ink-2">
        {progress.expected !== null
          ? `Scanned ${progress.received} of ${progress.expected} parts`
          : 'Point camera at the animated QR'}
      </span>
      {note && <span className="text-[12px] text-ink-2">{note}</span>}
    </div>
  );
}
