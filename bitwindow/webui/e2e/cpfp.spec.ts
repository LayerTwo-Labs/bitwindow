import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { txRow } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

async function call<T>(page: Page, session: string, method: string, data: object): Promise<T> {
  const res = await page.request.post(`/walletmanager.v1.WalletManagerService/${method}`, {
    headers: { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' },
    data,
  });
  expect(res.status(), `${method}: ${await res.text()}`).toBe(200);
  return res.json();
}

/** A payment to the wallet at 1 sat/vB that no block holds yet. */
function payWallet(address: string): string {
  const command = env('WEBUI_PAY_WALLET', 'a command that pays its address argument at 1 sat/vB and prints the txid');
  return execFileSync(command, [address]).toString().trim();
}

test('a payment that waits pays for itself with a child', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/wallet');
  const { address } = await call<{ address: string }>(page, session, 'GetNewAddress', {});
  const parent = payWallet(address);

  const row = await txRow(page, parent);
  await expect(row).toBeVisible({ timeout: 15_000 });
  await row.click();
  await page.getByRole('button', { name: 'More actions' }).click();
  await page.getByRole('menuitem', { name: 'Accelerate (CPFP)' }).click();

  const panel = page.getByRole('region', { name: 'Accelerate (CPFP)' });
  await expect(panel.getByText('Child Fee')).toBeVisible();
  await expect(panel.getByText('1 unconfirmed transaction · 141 vB')).toBeVisible();
  await panel.getByLabel('Fee Rate').fill('4');
  await expect(panel.getByText(/^4\.0 \S+\/vB$/)).toBeVisible();

  await panel.getByRole('button', { name: 'Accelerate', exact: true }).click();
  await expect(panel).toBeHidden();
  const children = await call<{ transactions: { txid: string; confirmations?: number }[] }>(page, session, 'ListTransactions', {
    count: 10,
  });
  type Details = { confirmations?: number; inputs: { prevTxid: string }[] };
  const waiting = children.transactions.filter((t) => t.txid !== parent && !t.confirmations);
  const details = await Promise.all(
    waiting.map((t) => call<Details>(page, session, 'GetTransactionDetails', { txid: t.txid })),
  );
  expect(details.some((d) => (d.confirmations ?? 0) === 0 && d.inputs.some((i) => i.prevTxid === parent))).toBe(true);
});
