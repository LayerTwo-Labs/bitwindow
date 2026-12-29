import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { TxidRow } from '@/components/txid-row';

const copyText = vi.hoisted(() => vi.fn(async () => {}));

vi.mock('@/components/ui', async (original) => ({ ...(await original<typeof import('@/components/ui')>()), copyText }));
vi.mock('@/lib/core-network', () => ({ useExplorer: () => ({ tx: (txid: string) => `https://explorer.test/tx/${txid}` }) }));

const txid = 'ab'.repeat(32);

describe('TxidRow', () => {
  afterEach(() => {
    cleanup();
    vi.restoreAllMocks();
    copyText.mockClear();
  });

  it('opens an L1 transaction in the block explorer', () => {
    const open = vi.spyOn(window, 'open').mockReturnValue(null);
    render(<TxidRow txid={txid} />);
    fireEvent.click(screen.getByRole('button'));
    expect(open).toHaveBeenCalledWith(`https://explorer.test/tx/${txid}`, '_blank', 'noopener,noreferrer');
    expect(copyText).not.toHaveBeenCalled();
  });

  it('copies a sidechain TXID, which the block explorer does not know', () => {
    const open = vi.spyOn(window, 'open').mockReturnValue(null);
    render(<TxidRow txid={txid} layer="sidechain" />);
    fireEvent.click(screen.getByRole('button'));
    expect(copyText).toHaveBeenCalledWith(txid);
    expect(open).not.toHaveBeenCalled();
  });
});
