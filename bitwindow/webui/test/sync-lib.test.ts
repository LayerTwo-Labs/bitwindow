import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import {
  ChainSyncSchema,
  GetSyncStatusResponseSchema,
  MainchainSyncPhase,
  SidechainType,
} from '@/gen/orchestrator/v1/orchestrator_pb';
import { holdChain, holdSynced } from '@/lib/sync';

const chain = (fields: MessageInitShape<typeof ChainSyncSchema>) => create(ChainSyncSchema, fields);

describe('holdChain', () => {
  it('keeps a synced chain synced while the goal is one block ahead', () => {
    const held = holdChain(chain({ blocks: 111, headers: 111 }), chain({ blocks: 111, headers: 112 }));
    expect(held?.headers).toBe(111);
    expect(holdChain(held, chain({ blocks: 111, headers: 112 }))?.headers).toBe(111);
    expect(holdChain(held, chain({ blocks: 112, headers: 112 }))?.headers).toBe(112);
  });

  it('shows a synced chain two blocks behind as behind', () => {
    const held = holdChain(chain({ blocks: 111, headers: 111 }), chain({ blocks: 111, headers: 112 }));
    const behind = holdChain(held, chain({ blocks: 111, headers: 113 }));
    expect(behind?.headers).toBe(113);
    expect(holdChain(behind, chain({ blocks: 112, headers: 113 }))?.headers).toBe(113);
  });

  it('shows a chain that starts behind as behind', () => {
    expect(holdChain(undefined, chain({ blocks: 999, headers: 1000 }))?.headers).toBe(1000);
    expect(holdChain(chain({ blocks: 998, headers: 1000 }), chain({ blocks: 999, headers: 1000 }))?.headers).toBe(1000);
  });

  it('does not hold an error or a mainchain sync phase', () => {
    const last = chain({ blocks: 5, headers: 5 });
    expect(holdChain(last, chain({ blocks: 5, headers: 6, error: 'down' }))?.headers).toBe(6);
    expect(
      holdChain(last, chain({ blocks: 5, headers: 6, mainchainSyncPhase: MainchainSyncPhase.HEADERS }))?.headers,
    ).toBe(6);
  });
});

describe('holdSynced', () => {
  it('holds each chain after the same chain of the last status', () => {
    const last = create(GetSyncStatusResponseSchema, {
      mainchain: { blocks: 111, headers: 111 },
      enforcer: { blocks: 111, headers: 111 },
      sidechains: [{ type: SidechainType.THUNDER, sync: { blocks: 7, headers: 7 } }],
    });
    const next = create(GetSyncStatusResponseSchema, {
      mainchain: { blocks: 112, headers: 112 },
      enforcer: { blocks: 111, headers: 112 },
      sidechains: [{ type: SidechainType.THUNDER, sync: { blocks: 7, headers: 8 } }],
    });
    const held = holdSynced(last, next);
    expect(held.enforcer?.headers).toBe(111);
    expect(held.mainchain?.headers).toBe(112);
    expect(held.sidechains[0].sync?.headers).toBe(7);
    expect(holdSynced(undefined, next).enforcer?.headers).toBe(112);
  });
});
