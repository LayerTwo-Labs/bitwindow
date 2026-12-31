import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, render, screen } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { DrivechainEventRow } from '@/components/drivechain-events';
import { DrivechainEventKind, DrivechainEventSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ push: vi.fn(), replace: vi.fn() }), usePathname: () => '/' }));

afterEach(cleanup);

function view(child: ReactNode) {
  const transport = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
  });
  return render(
    <RpcProvider transport={transport} bitwindowdTransport={createRouterTransport(() => {})}>
      {child}
    </RpcProvider>,
  );
}

const deposit = create(DrivechainEventSchema, {
  kind: DrivechainEventKind.DEPOSIT,
  slot: 9,
  sidechainName: 'Thunder',
  blockHeight: 300,
  amountSatoshi: 100_000n,
});

describe('DrivechainEventRow', () => {
  it('marks a row of the wallet with a badge on its icon', () => {
    view(<DrivechainEventRow event={deposit} now={new Date()} isMine onClick={() => {}} />);
    const badge = screen.getByRole('img', { name: 'Yours' });
    expect(badge.style.left).toBe('28px');
    expect(badge.style.top).toBe('28px');
  });

  it('gives other rows no badge', () => {
    view(<DrivechainEventRow event={deposit} now={new Date()} isMine={false} onClick={() => {}} />);
    expect(screen.queryByRole('img', { name: 'Yours' })).toBeNull();
    expect(screen.getByText('Deposit')).toBeTruthy();
  });
});
