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

type Outpoint = { txid: string; vout?: number };

async function frozenCoins(page: Page, session: string, set?: Outpoint[]): Promise<Outpoint[]> {
  const headers: Record<string, string> = { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' };
  if (set) {
    headers['X-Wallet-Password'] = Buffer.from(walletPassword()).toString('base64');
  }
  const method = set ? 'SetFrozenCoins' : 'ListFrozenCoins';
  const res = await page.request.post(`/walletmanager.v1.WalletManagerService/${method}`, {
    headers,
    data: set ? { outpoints: set } : {},
  });
  expect(res.status(), `${method}: ${await res.text()}`).toBe(200);
  return set ?? ((await res.json()).frozen ?? []);
}

test('a coin freezes and unfreezes with the wallet password', async ({ page }) => {
  const session = await signIn(page);
  const before = await frozenCoins(page, session);
  try {
    await page.getByRole('link', { name: 'UTXOs' }).click();
    const rows = page.getByRole('table').getByRole('row');
    const row = rows.nth(1);
    await expect(row).toBeVisible();
    await expect(row).not.toContainText('Frozen');

    await row.click();
    const panel = page.locator('section').filter({ has: page.getByRole('button', { name: 'Send this UTXO' }) });
    await panel.getByRole('button', { name: 'UTXO menu' }).click();
    await page.getByRole('menuitem', { name: 'Freeze UTXO' }).click();
    let dialog = page.getByRole('dialog', { name: 'Freeze UTXO' });
    await dialog.getByLabel('Wallet password').fill('wrong password');
    await dialog.getByRole('button', { name: 'Freeze UTXO' }).click();
    await expect(dialog.getByText('BitWindow could not freeze the coin: wrong wallet password')).toBeVisible();
    await dialog.getByLabel('Wallet password').fill(walletPassword());
    await dialog.getByRole('button', { name: 'Freeze UTXO' }).click();
    await expect(dialog).toBeHidden();
    await expect(panel).toContainText('Frozen');
    await expect(panel.getByRole('button', { name: 'Send this UTXO' })).toBeDisabled();
    expect((await frozenCoins(page, session)).length).toBe(before.length + 1);

    await panel.getByRole('button', { name: 'UTXO menu' }).click();
    await page.getByRole('menuitem', { name: 'Unfreeze UTXO' }).click();
    dialog = page.getByRole('dialog', { name: 'Unfreeze UTXO' });
    await dialog.getByLabel('Wallet password').fill(walletPassword());
    await dialog.getByRole('button', { name: 'Unfreeze UTXO' }).click();
    await expect(dialog).toBeHidden();
    await expect(panel).toContainText('Spendable');

    await panel.getByRole('button', { name: 'Send this UTXO' }).click();
    await expect(page).toHaveURL(/\/send\?coins=/);
    await expect(page.getByText(/^1 UTXO · /)).toBeVisible();
  } finally {
    await frozenCoins(page, session, before);
  }
});
