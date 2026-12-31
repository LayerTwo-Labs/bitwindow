import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { beforeAll } from 'vitest';
import { loadWalletCore } from '@/lib/wallet-core';

/** Loads the built wallet core before the tests of the file, as the test page cannot fetch it. */
export function loadWalletCoreBeforeAll(): void {
  beforeAll(async () => {
    await loadWalletCore(await readFile(join(__dirname, '../src/gen/wallet-core/wallet_core_bg.wasm')));
  });
}
