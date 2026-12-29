import { type ChainSync, type GetSyncStatusResponse, MainchainSyncPhase } from '@/gen/orchestrator/v1/orchestrator_pb';

function synced(sync: ChainSync | undefined): boolean {
  return (
    sync !== undefined &&
    !sync.error &&
    sync.mainchainSyncPhase === MainchainSyncPhase.UNSPECIFIED &&
    sync.headers > 0 &&
    sync.blocks >= sync.headers
  );
}

/** A synced chain one block behind its goal reports the goal as reached: each new block reaches the goal first. */
export function holdChain(last: ChainSync | undefined, next: ChainSync | undefined): ChainSync | undefined {
  if (!next || !synced(last) || next.error || next.mainchainSyncPhase !== MainchainSyncPhase.UNSPECIFIED) {
    return next;
  }
  return next.headers - next.blocks === 1 ? { ...next, headers: next.blocks } : next;
}

/** Applies [holdChain] to each chain of [next], after [last]. */
export function holdSynced(last: GetSyncStatusResponse | undefined, next: GetSyncStatusResponse): GetSyncStatusResponse {
  return {
    ...next,
    mainchain: holdChain(last?.mainchain, next.mainchain),
    enforcer: holdChain(last?.enforcer, next.enforcer),
    chainSource: holdChain(last?.chainSource, next.chainSource),
    sidechains: next.sidechains.map((s) => ({
      ...s,
      sync: holdChain(last?.sidechains.find((l) => l.type === s.type)?.sync, s.sync),
    })),
  };
}
