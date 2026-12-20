import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const walletPassword = () => env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet');

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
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

  const row = page.getByRole('row').filter({ hasText: `${parent.slice(0, 4)}…${parent.slice(-4)}` });
  await expect(row).toBeVisible({ timeout: 15_000 });
  await row.click();
  await page.getByRole('button', { name: 'Accelerate (CPFP)' }).click();

  const dialog = page.getByRole('dialog', { name: 'Accelerate (CPFP)' });
  await expect(dialog.getByText(parent)).toBeVisible();
  await expect(dialog.getByText('Child fee')).toBeVisible();
  await expect(dialog.getByText('1 unconfirmed transaction · 141 vB')).toBeVisible();
  await dialog.getByLabel('Target fee rate').fill('4');
  await expect(dialog.getByText(/^4\.0 \S+\/vB$/)).toBeVisible();

  const accelerate = dialog.getByRole('button', { name: 'Accelerate', exact: true });
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await accelerate.click();
  await expect(dialog.getByText('wrong wallet password')).toBeVisible();

  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await accelerate.click();
  await expect(dialog).toBeHidden();
  const line = page.getByText(/Accelerated! Child txid:/);
  await expect(line).toBeVisible();
  const child = ((await line.innerText()).split(':').pop() ?? '').trim();
  expect(child).toMatch(/^[0-9a-f]{64}$/);

  const details = await call<{ confirmations?: number; inputs: { prevTxid: string }[] }>(page, session, 'GetTransactionDetails', {
    txid: child,
  });
  expect(details.confirmations ?? 0).toBe(0);
  expect(details.inputs.map((i) => i.prevTxid)).toContain(parent);
});
