import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { openMenuItem } from './shell';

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

type Outpoint = { txid: string; vout?: number };

async function frozenCoins(page: Page, session: string, set?: Outpoint[]): Promise<Outpoint[]> {
  const headers: Record<string, string> = { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' };
  const method = set ? 'SetFrozenCoins' : 'ListFrozenCoins';
  const res = await page.request.post(`/walletmanager.v1.WalletManagerService/${method}`, {
    headers,
    data: set ? { outpoints: set } : {},
  });
  expect(res.status(), `${method}: ${await res.text()}`).toBe(200);
  return set ?? ((await res.json()).frozen ?? []);
}

test('a coin freezes and unfreezes', async ({ page }) => {
  const session = await signIn(page);
  const before = await frozenCoins(page, session);
  try {
    await openMenuItem(page, 'UTXOs');
    const row = page.getByRole('list', { name: 'Your UTXOs' }).getByRole('button').filter({ hasNotText: 'Frozen' }).first();
    await expect(row).toBeVisible();

    await row.click();
    const panel = page.getByRole('region').filter({ has: page.getByRole('button', { name: 'Send This UTXO' }) });
    await panel.getByRole('button', { name: 'Freeze UTXO' }).click();
    await expect(panel).toContainText('Frozen');
    await expect(panel.getByRole('button', { name: 'Send This UTXO' })).toBeDisabled();
    expect((await frozenCoins(page, session)).length).toBe(before.length + 1);

    await panel.getByRole('button', { name: 'Unfreeze UTXO' }).click();
    await expect(panel.getByRole('button', { name: 'Freeze UTXO' })).toBeVisible();
    await expect(panel).not.toContainText('Frozen');

    await panel.getByRole('button', { name: 'Send This UTXO' }).click();
    await expect(page).toHaveURL(/\/send\?coins=/);
    await expect(page.getByText(/^1 UTXO · /)).toBeVisible();
  } finally {
    await frozenCoins(page, session, before);
  }
});
