import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { act, cleanup, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

let wasm: Uint8Array;
/** Set by a test to hold the wasm download until it calls the release. */
let hold: Promise<void> | undefined;
let release: () => void = () => {};

beforeEach(async () => {
  wasm ??= await readFile(join(__dirname, '../src/gen/wallet-core/wallet_core_bg.wasm'));
  vi.resetModules();
  vi.spyOn(console, 'warn').mockImplementation(() => {});
  vi.stubGlobal(
    'fetch',
    vi.fn(async () => {
      await hold;
      return new Response(wasm.slice(), { headers: { 'Content-Type': 'application/octet-stream' } });
    }),
  );
});

afterEach(() => {
  cleanup();
  hold = undefined;
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

const svgPath = () => screen.getByRole('img', { name: 'QR code' }).querySelector('path')?.getAttribute('d');

describe('WalletCorePreload', () => {
  it('loads the wallet core at app start, so the first QR code shows at once', async () => {
    const { WalletCorePreload } = await import('@/components/wallet-core-preload');
    const { walletCoreLoaded } = await import('@/lib/wallet-core');
    const { QrCode } = await import('@/components/modern/qr');
    render(<WalletCorePreload />);
    await waitFor(() => expect(walletCoreLoaded()).toBe(true));
    render(<QrCode text="HELLO WORLD" size={100} />);
    expect(screen.getByRole('img', { name: 'QR code' }).getAttribute('viewBox')).toBe('0 0 21 21');
    expect(svgPath()).toMatch(/^M0 0h1v1h-1z/);
  });

  it('shows an empty square of the same size until a slow load ends', async () => {
    hold = new Promise<void>((resolve) => {
      release = resolve;
    });
    const { WalletCorePreload } = await import('@/components/wallet-core-preload');
    const { QrCode } = await import('@/components/modern/qr');
    render(
      <>
        <WalletCorePreload />
        <QrCode text="HELLO WORLD" size={100} />
      </>,
    );
    const svg = screen.getByRole('img', { name: 'QR code' });
    expect(svg.getAttribute('width')).toBe('100');
    expect(svgPath()).toBe('');
    await act(async () => release());
    await waitFor(() => expect(svgPath()).toMatch(/^M0 0h1v1h-1z/));
    expect(svg.getAttribute('viewBox')).toBe('0 0 21 21');
  });
});
