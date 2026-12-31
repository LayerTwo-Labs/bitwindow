import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ActivityRow } from '@/components/activity-card';
import { RpcProvider } from '@/lib/rpc';
import type { ActivityEntry } from '@/lib/wallet-activity';

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ push: vi.fn(), replace: vi.fn() }), usePathname: () => '/' }));

afterEach(cleanup);

const entry = (slot: number | null): ActivityEntry => ({
  id: 'tx:a',
  type: slot === null ? 'sent' : 'deposit',
  title: slot === null ? 'Sent' : 'Deposited to Thunder',
  state: null,
  sats: -100_000_000n,
  time: null,
  pending: true,
  muted: false,
  crossChain: slot !== null,
  slot,
  timestamp: false,
  tx: null,
  move: null,
  bitnames: null,
});

function view(e: ActivityEntry) {
  return render(
    <RpcProvider transport={createRouterTransport(() => {})}>
      <ActivityRow entry={e} now={new Date()} onClick={() => {}} />
    </RpcProvider>,
  );
}

describe('ActivityRow', () => {
  it('draws a deposit with the icon of its sidechain in the tint of the chain', () => {
    const { container } = view(entry(9));
    expect(screen.getByText('Deposited to Thunder')).toBeTruthy();
    expect(container.querySelector('.text-tint-thunder\\!')).not.toBeNull();
  });

  it('draws a send with the accent arrow', () => {
    const { container } = view(entry(null));
    expect(container.querySelector('.text-tint-thunder\\!')).toBeNull();
    expect(container.querySelector('.bg-accent')).not.toBeNull();
  });

  it('draws a lost BitNames claim with the negative circle', () => {
    const { container } = view({
      ...entry(null),
      title: 'carol is taken',
      state: 'Claim lost',
      pending: false,
      bitnames: { kind: 'claim', nameHash: 'ab'.repeat(32), state: 'lost' },
    });
    expect(screen.getByText('carol is taken')).toBeTruthy();
    expect(screen.getByText('Claim lost')).toBeTruthy();
    expect(container.querySelector('.bg-negative')).not.toBeNull();
  });
});
