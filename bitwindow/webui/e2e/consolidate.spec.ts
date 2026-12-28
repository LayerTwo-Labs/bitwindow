import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { openTab } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const mine = () => execFileSync(env('WEBUI_MINE', 'a command that mines one block'));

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

const sats = (text: string) => Number(text.replace(/[^\d]/g, ''));

test('small coins merge into one coin', async ({ page }) => {
  const session = await signIn(page);
  execFileSync(env('WEBUI_PAY_SMALL_COINS', 'a command that pays its count argument of 0.0002 coins to the wallet'), [
    '12',
  ]);
  mine();

  await openTab(page, 'Activity');
  await page.getByRole('link', { name: 'UTXOs' }).click();
  await page.getByRole('button', { name: 'Consolidate Small UTXOs' }).click();
  await expect(page).toHaveURL(/\/consolidate$/);
  let plan = page.getByRole('region', { name: 'Plan', exact: true });
  if (!(await plan.isVisible())) {
    await page.getByRole('button', { name: /^Plan/ }).click();
    plan = page.getByRole('region', { name: 'Plan', exact: true });
  }
  const start = plan.getByRole('button', { name: /^Consolidate \d+ Coins?$/ });
  await expect(start).toBeEnabled({ timeout: 15_000 });
  const fee = sats((await plan.getByText('Total Fee').locator('xpath=following-sibling::*[1]').textContent()) ?? '');
  expect(fee).toBeGreaterThan(0);

  await start.click();
  const runs = page.locator('section').filter({ has: page.getByRole('heading', { name: 'Consolidation Runs' }) });
  await expect(runs.getByText(/In the mempool$/)).toHaveCount(1, { timeout: 60_000 });
  if (await page.getByRole('region', { name: 'Plan', exact: true }).isVisible()) {
    await page.keyboard.press('Escape');
  }

  await runs.getByRole('button', { name: /^1 of 1/ }).click();
  await page.getByRole('region', { name: '1 of 1' }).getByRole('button', { name: 'Show Transaction' }).click();
  await expect(page).toHaveURL(/\?tx=[0-9a-f]{64}$/);
  const txid = new URL(page.url()).searchParams.get('tx') ?? '';
  const sent = await call<{ feeSats: string; inputs: unknown[]; outputs: unknown[] }>(
    page,
    session,
    'GetTransactionDetails',
    { txid },
  );
  expect(sent.outputs).toHaveLength(1);
  expect(sent.inputs.length).toBeGreaterThanOrEqual(12);
  expect(Number(sent.feeSats)).toBeLessThanOrEqual(fee);

  mine();
  await page.goBack();
  await expect(runs.getByText(/(^| · )Confirmed$/)).toHaveCount(1, { timeout: 60_000 });
  await runs.getByRole('button', { name: 'Clear' }).click();
  await expect(runs).toBeHidden();
});
