'use client';

import { useQuery } from '@tanstack/react-query';
import { type PointerEvent, useEffect, useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { Button } from '@/components/ui';
import { WalletManagerService, type WalletMetadata } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useClient } from '@/lib/rpc';
import {
  clampOffset,
  coverScale,
  drawRect,
  type Offset,
  picturePathOf,
  pictureOutput,
  pictureSide,
  pngDataUrl,
  zoomAfter,
} from '@/lib/wallet-picture';

/** The picture the user chose for the wallet, as a data URL. Null when it has none. */
export function useWalletPicture(wallet: WalletMetadata): string | null {
  const manager = useClient(WalletManagerService);
  const path = picturePathOf(wallet.gradientJson);
  const picture = useQuery({
    queryKey: ['walletPicture', wallet.id, path],
    queryFn: async () => {
      const png = (await manager.getWalletPicture({ walletId: wallet.id })).png;
      return png.length > 0 ? pngDataUrl(png) : null;
    },
    enabled: path !== '',
    staleTime: Infinity,
  });
  return path === '' ? null : (picture.data ?? null);
}

/** Asks the user to place a picture in a round window, and gives the cropped PNG. */
export function PlacePictureDialog({ file, onClose, onUse }: { file: File; onClose: () => void; onUse: (png: Uint8Array, url: string) => void }) {
  const [image, setImage] = useState<HTMLImageElement | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [zoom, setZoom] = useState(1);
  const [offset, setOffset] = useState<Offset>({ x: 0, y: 0 });
  const drag = useRef<{ id: number; x: number; y: number } | null>(null);

  useEffect(() => {
    const img = new Image();
    img.onload = () => setImage(img);
    img.onerror = () => setError('That file is not a picture this app can read.');
    const reader = new FileReader();
    reader.onload = () => {
      img.src = reader.result as string;
    };
    reader.onerror = () => setError('That file is not a picture this app can read.');
    reader.readAsDataURL(file);
  }, [file]);

  const size = image ? { width: image.naturalWidth, height: image.naturalHeight } : { width: 1, height: 1 };
  const scale = coverScale(size, pictureSide) * zoom;
  const scaled = { width: size.width * scale, height: size.height * scale };
  const place = (next: Offset, nextZoom = zoom) => {
    const s = coverScale(size, pictureSide) * nextZoom;
    setOffset(clampOffset(next, { width: size.width * s, height: size.height * s }, pictureSide));
  };
  const zoomTo = (next: number) => {
    setZoom(next);
    place(offset, next);
  };

  const use = () => {
    if (!image) {
      return;
    }
    const canvas = document.createElement('canvas');
    canvas.width = pictureOutput;
    canvas.height = pictureOutput;
    const ctx = canvas.getContext('2d');
    if (!ctx) {
      setError('This browser cannot draw the picture.');
      return;
    }
    const r = drawRect(size, pictureSide, zoom, offset, pictureOutput);
    ctx.drawImage(image, r.x, r.y, r.width, r.height);
    canvas.toBlob((blob) => {
      if (!blob) {
        setError('This browser cannot draw the picture.');
        return;
      }
      void blob.arrayBuffer().then((buffer) => {
        const png = new Uint8Array(buffer);
        onUse(png, pngDataUrl(png));
      });
    }, 'image/png');
  };

  const down = (e: PointerEvent<HTMLDivElement>) => {
    drag.current = { id: e.pointerId, x: e.clientX, y: e.clientY };
    e.currentTarget.setPointerCapture(e.pointerId);
  };
  const move = (e: PointerEvent<HTMLDivElement>) => {
    const d = drag.current;
    if (!d || d.id !== e.pointerId) {
      return;
    }
    drag.current = { id: d.id, x: e.clientX, y: e.clientY };
    place({ x: offset.x + e.clientX - d.x, y: offset.y + e.clientY - d.y });
  };
  const up = () => {
    drag.current = null;
  };

  return (
    <Dialog title="Place the picture" onClose={onClose} onSubmit={use} className="w-[360px]">
      <div
        role="group"
        aria-label="Picture window"
        className="relative mx-auto shrink-0 cursor-grab touch-none overflow-hidden rounded-full bg-sunken bg-no-repeat select-none"
        style={{
          width: pictureSide,
          height: pictureSide,
          ...(image
            ? {
                backgroundImage: `url("${image.src}")`,
                backgroundSize: `${scaled.width}px ${scaled.height}px`,
                backgroundPosition: `${pictureSide / 2 + offset.x - scaled.width / 2}px ${pictureSide / 2 + offset.y - scaled.height / 2}px`,
              }
            : {}),
        }}
        onPointerDown={down}
        onPointerMove={move}
        onPointerUp={up}
        onPointerCancel={up}
        onWheel={(e) => zoomTo(zoomAfter(zoom, e.deltaY))}
      >
      </div>
      <input
        type="range"
        aria-label="Zoom"
        min={1}
        max={8}
        step={0.01}
        value={zoom}
        disabled={!image}
        onChange={(e) => zoomTo(Number(e.target.value))}
        className="w-full accent-[var(--color-accent)]"
      />
      <p className="text-[13px] text-ink-2">{error ?? 'Drag the picture. Scroll to zoom.'}</p>
      <div className="flex gap-2">
        <Button variant="secondary" onClick={onClose}>
          Cancel
        </Button>
        <Button type="submit" disabled={!image}>
          Use the picture
        </Button>
      </div>
    </Dialog>
  );
}
