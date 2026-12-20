import { readFileSync } from 'node:fs';
import { create, fromBinary, toBinary } from '@bufbuild/protobuf';
import { expect, type Page, type Route, test } from '@playwright/test';
import {
  ClaimFaucetRequestSchema,
  ClaimFaucetResponseSchema,
  GetFaucetResponseSchema,
} from '../src/gen/walletmanager/v1/walletmanager_pb';
import { noOverflow } from './shell';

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

const txid = 'b7'.repeat(32);
const proto = (body: Uint8Array) => ({ status: 200, contentType: 'application/proto', body: Buffer.from(body) });

async function mockFaucet(page: Page, claim: () => Parameters<Route['fulfill']>[0]) {
  await page.route('**/walletmanager.v1.WalletManagerService/GetFaucet', (route) =>
    route.fulfill(
      proto(toBinary(GetFaucetResponseSchema, create(GetFaucetResponseSchema, { available: true, amountBtc: 2.1 }))),
    ),
  );
  await page.route('**/walletmanager.v1.WalletManagerService/ClaimFaucet', (route) => route.fulfill(claim()));
}

test('Get Coins claims from the faucet and shows the txid', async ({ page }) => {
  const claims: { destination: string; amountBtc: number }[] = [];
  await mockFaucet(page, () => proto(toBinary(ClaimFaucetResponseSchema, create(ClaimFaucetResponseSchema, { txid }))));
  page.on('request', (req) => {
    if (req.url().endsWith('/ClaimFaucet')) {
      const { destination, amountBtc } = fromBinary(ClaimFaucetRequestSchema, req.postDataBuffer() ?? Buffer.alloc(0));
      claims.push({ destination, amountBtc });
    }
  });
  await signIn(page);
  await page.goto('/wallet');

  await page.getByRole('button', { name: 'Get Coins' }).click();
  const toast = page.getByRole('status').filter({ hasText: 'is on the way to your wallet' });
  await expect(toast).toContainText(/2\.1 (ECX|BTC) is on the way to your wallet/);
  await expect(toast).toContainText(txid);
  await expect(toast.getByRole('link', { name: 'View transaction' })).toHaveAttribute(
    'href',
    new RegExp(`/tx/${txid}$`),
  );
  expect(claims).toEqual([{ destination: '', amountBtc: 2.1 }]);
  await noOverflow(page);
});

test('Get Coins shows the faucet error next to the button', async ({ page }) => {
  await mockFaucet(page, () => ({
    status: 503,
    contentType: 'application/json',
    body: JSON.stringify({ code: 'unavailable', message: 'address already claimed' }),
  }));
  await signIn(page);
  await page.goto('/wallet');

  await page.getByRole('button', { name: 'Get Coins' }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'Failed to claim' })).toHaveText(
    'Failed to claim from faucet: address already claimed',
  );
  await expect(page.getByRole('button', { name: 'Get Coins' })).toBeEnabled();
  await noOverflow(page);
});

test('the wallet page has no Get Coins button without a faucet', async ({ page }) => {
  await signIn(page);
  await page.goto('/wallet');
  await expect(page.getByRole('link', { name: 'Receive' })).toBeVisible();
  await page.waitForTimeout(1000);
  await expect(page.getByRole('button', { name: 'Get Coins' })).toHaveCount(0);
});
