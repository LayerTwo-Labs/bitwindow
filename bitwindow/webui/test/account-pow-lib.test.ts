// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create } from '@bufbuild/protobuf';
import { beforeAll, describe, expect, it } from 'vitest';
import { ChallengeSchema } from '@/gen/web/v1/challenge_pb';
import { accountChallenge } from '@/lib/wallet/account-pow';
import { solveAccountChallenge } from '@/lib/wallet/account-pow-search';
import { accountPowCounter, loadWalletCore } from '@/lib/wallet-core';

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

const challenge = {
  nonce: new Uint8Array(16).fill(3),
  difficultyBits: 6,
  memoryKib: 64,
  iterations: 1,
  parallelism: 1,
  hashBytes: 32,
};

describe('account challenge', () => {
  it('finds the first counter with the zero bits asked', async () => {
    const counter = await solveAccountChallenge(challenge);
    expect(accountPowCounter(challenge, counter, 1n)).toBe(counter);
    expect(accountPowCounter(challenge, 0n, counter)).toBeUndefined();
  });

  it('refuses a challenge with bad Argon2id parameters', async () => {
    await expect(solveAccountChallenge({ ...challenge, memoryKib: 1 })).rejects.toThrow('Argon2id');
    expect(() => accountChallenge(create(ChallengeSchema, { token: 't' }))).toThrow('Argon2id');
  });
});
