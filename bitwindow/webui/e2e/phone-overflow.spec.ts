import { readFileSync } from 'node:fs';
import { create, toBinary } from '@bufbuild/protobuf';
import { expect, type Page, test } from '@playwright/test';
import {
  DrivechainEventKind,
  DrivechainEventSchema,
  ListDrivechainActivityResponseSchema,
} from '../src/gen/drivechain/v1/drivechain_pb';
import { isPhone, noOverflow } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
}

const hex = 'f3a1'.repeat(16);
const bmmFeeError = `list the bids of block ${hex}: read block ${hex}: Block not found (code -5) ${hex}`;

const activity = toBinary(
  ListDrivechainActivityResponseSchema,
  create(ListDrivechainActivityResponseSchema, {
    tipHeight: 987414,
    bmmFeeError,
    events: [
      create(DrivechainEventSchema, {
        kind: DrivechainEventKind.BMM_BLOCK,
        slot: 9,
        sidechainName: 'Thunder',
        blockHeight: 987414,
        blockHash: hex,
        txid: hex,
        address: hex,
      }),
      create(DrivechainEventSchema, {
        kind: DrivechainEventKind.DEPOSIT,
        slot: 9,
        sidechainName: 'Thunder',
        blockHeight: 987413,
        blockHash: hex,
        amountSatoshi: 123456789n,
        txid: hex,
        address: `s9_${hex}`,
      }),
    ],
  }),
);

const routes = [
  '/',
  '/wallet',
  '/sidechains',
  '/more',
  '/address-book',
  '/bitdrive',
  '/censorship',
  '/chain?name=thunder',
  '/checks',
  '/console',
  '/consolidate',
  '/converter',
  '/debug',
  '/deniability',
  '/explorer',
  '/graffiti',
  '/hash-calculator',
  '/hd-wallet',
  '/learn',
  '/logs',
  '/merchants',
  '/message-signer',
  '/mining',
  '/multisig',
  '/network',
  '/pools',
  '/psbt-signer',
  '/receive',
  '/send',
  '/settings',
  '/settings?section=network',
  '/settings?section=wallet',
  '/settings?section=reset',
  '/settings/conf',
  '/sidechains/withdrawal-admin',
  '/timestamps',
  '/utxos',
  '/wallet/create',
];

test('no phone page scrolls sideways, also with a long BMM error', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  test.setTimeout(180_000);
  await page.route('**/drivechain.v1.DrivechainService/ListDrivechainActivity', (route) =>
    route.fulfill({ status: 200, contentType: 'application/proto', body: Buffer.from(activity) }),
  );
  await signIn(page);
  for (const path of routes) {
    await test.step(path, async () => {
      await page.goto(path);
      await expect(page.getByRole('main')).toBeVisible();
      if (path === '/') {
        await expect(page.getByText(/Could not read the BMM fees/)).toBeVisible();
      }
      await page.waitForTimeout(500);
      await noOverflow(page);
    });
  }
});
