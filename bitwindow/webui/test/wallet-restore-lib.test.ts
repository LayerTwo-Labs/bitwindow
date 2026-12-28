import { create } from '@bufbuild/protobuf';
import { Code, ConnectError } from '@connectrpc/connect';
import { describe, expect, it } from 'vitest';
import { BinaryType } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  RestoreWalletBackupProgressStatusSchema,
  RestoreWalletBackupStepState,
  WalletBackupSchema,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { wrongPasswordMessage } from '@/lib/transport';
import {
  applyStatus,
  backendPlan,
  backupBalance,
  backupLabel,
  balanceBreakdown,
  backupLine,
  binaryName,
  endStep,
  failStep,
  isWrongBackupPassword,
  nextStep,
  plannedSteps,
} from '@/lib/wallet-restore';

const coin = (sats: bigint) => `${sats} sat`;

describe('restore steps', () => {
  it('moves through the planned steps', () => {
    let p = plannedSteps(['a', 'b'], 0);
    expect(p.current).toBe(-1);
    p = nextStep(p, 10);
    expect(p.current).toBe(0);
    expect(p.steps[0]).toMatchObject({ started: 10, ended: null });
    p = nextStep(p, 30);
    expect(p.steps[0].ended).toBe(30);
    expect(p.steps[1].started).toBe(30);
    expect(endStep(p, 45).steps[1].ended).toBe(45);
    expect(failStep(p, 50).steps[1]).toMatchObject({ ended: 50, failed: true });
  });

  it('applies the plan and the status of a local restore', () => {
    const status = (init: Parameters<typeof create<typeof RestoreWalletBackupProgressStatusSchema>>[1]) =>
      create(RestoreWalletBackupProgressStatusSchema, init);
    let p = backendPlan(
      [
        { stepId: 'v', name: 'Validate' },
        { stepId: 'r', name: 'Restore' },
      ] as never,
      0,
    );
    let r = applyStatus(p, status({ stepId: 'v', state: RestoreWalletBackupStepState.STARTED }), 5);
    expect(r.progress.current).toBe(0);
    expect(r.progress.steps[0]).toMatchObject({ started: 5, ended: null });
    r = applyStatus(r.progress, status({ stepId: 'v', state: RestoreWalletBackupStepState.COMPLETED }), 8);
    expect(r.progress.steps[0].ended).toBe(8);
    const failed = applyStatus(r.progress, status({ stepId: 'r', state: RestoreWalletBackupStepState.FAILED }), 9);
    expect(failed.progress.steps[1].failed).toBe(true);
    expect(failed.error).toBe('Restore failed');
    p = applyStatus(r.progress, status({ stepId: 'r', state: RestoreWalletBackupStepState.STARTED }), 9).progress;
    const done = applyStatus(p, status({ complete: true }), 12);
    expect(done.complete).toBe(true);
    expect(done.error).toBeNull();
    expect(done.progress.steps[1].ended).toBe(12);
    expect(applyStatus(p, status({ stepId: 'x', error: 'boom' }), 1).error).toBe('boom');
  });
});

describe('local backups', () => {
  it('labels a backup by its date, its source or its id', () => {
    expect(backupLabel(create(WalletBackupSchema, { backupId: 'id', sourceName: 'src' }))).toBe('src');
    expect(backupLabel(create(WalletBackupSchema, { backupId: 'id' }))).toBe('id');
  });

  it('sums the balance and lists each binary', () => {
    const backup = create(WalletBackupSchema, {
      latestKnownBalance: [
        { binary: BinaryType.BITCOIND, confirmedSats: 10n, pendingSats: 0n },
        { binary: BinaryType.THUNDER, displayName: 'My Thunder', confirmedSats: 5n, pendingSats: 2n },
      ],
    });
    expect(backupBalance(backup, coin)).toBe('15 sat + 2 sat pending');
    expect(balanceBreakdown(backup, coin)).toBe('Bitcoin Core: 10 sat · My Thunder: 5 sat + 2 sat pending');
    const empty = create(WalletBackupSchema, {});
    expect(backupBalance(empty, coin)).toBe('Balance unavailable');
    expect(balanceBreakdown(empty, coin)).toBe('No latestKnownBalance metadata');
    expect(binaryName(BinaryType.SIDEPOT)).toBe('Sidepot');
  });

  it('gives a backup the reason it is not valid, or its balance', () => {
    const one = { binary: BinaryType.BITCOIND, confirmedSats: 10n, pendingSats: 0n };
    const two = { binary: BinaryType.THUNDER, confirmedSats: 5n, pendingSats: 0n };
    expect(backupLine(create(WalletBackupSchema, { valid: false, errorMessage: 'bad zip' }), coin)).toBe('bad zip');
    expect(backupLine(create(WalletBackupSchema, { valid: true }), coin)).toBe('Balance unavailable');
    expect(backupLine(create(WalletBackupSchema, { valid: true, latestKnownBalance: [one] }), coin)).toBe('Bitcoin Core: 10 sat');
    expect(backupLine(create(WalletBackupSchema, { valid: true, latestKnownBalance: [one, two] }), coin)).toBe(
      '15 sat · Bitcoin Core: 10 sat · Thunder: 5 sat',
    );
    expect(binaryName(BinaryType.ENFORCER)).toBe('ENFORCER');
  });
});

it('tells a wrong backup password from a dead session', () => {
  expect(isWrongBackupPassword(new ConnectError(wrongPasswordMessage, Code.Unauthenticated))).toBe(true);
  expect(isWrongBackupPassword(new ConnectError('token invalid', Code.Unauthenticated))).toBe(false);
  expect(isWrongBackupPassword(new ConnectError('wrong wallet password', Code.PermissionDenied))).toBe(false);
});
