import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';
import { openTab } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const mine = () => execFileSync(env('WEBUI_MINE', 'a command that mines one block'));

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
}

async function press(scope: Locator, button: string) {
  await scope.getByRole('button', { name: button, exact: true }).click();
}

function panel(page: Page, name = 'Check'): Locator {
  return page.getByRole('region', { name, exact: true });
}

async function noKeyLeft(page: Page, key: string) {
  expect(page.url()).not.toContain(key);
  const stored = await page.evaluate(() => JSON.stringify({ ...sessionStorage, ...localStorage }));
  expect(stored).not.toContain(key);
  await expect(page.locator('body')).not.toContainText(key);
}

test('creates, funds, cashes and deletes a check', async ({ page }) => {
  test.setTimeout(180_000);
  await signIn(page);
  await openTab(page, 'Activity');
  await page.getByRole('link', { name: 'Send', exact: true }).click();
  await page.getByRole('link', { name: 'Checks', exact: true }).click();
  await expect(page).toHaveURL(/\/checks$/);
  const write = page.getByRole('button', { name: 'Write a Check', exact: true });
  await expect(write).toBeVisible({ timeout: 30_000 });

  await write.click();
  const writePanel = panel(page, 'Write a Check');
  await writePanel.getByLabel('Amount').fill('0.00123');
  await press(writePanel, 'Create');
  await expect(writePanel).toBeHidden();

  const check = panel(page);
  await expect(check.getByText('0.0012,3000 ECX', { exact: true })).toBeVisible();
  await expect(check.getByText('Unfunded', { exact: true })).toBeVisible();
  await expect(check.getByRole('img', { name: 'QR code' })).toBeVisible();
  await expect(check.getByText('From Your Wallet')).toBeVisible();
  await press(check, 'Fund with Wallet');
  await expect(check).toBeHidden();
  mine();

  const rows = page.getByRole('list', { name: 'Your Checks' }).getByRole('button').filter({ hasText: '0.0012,3000' });
  await expect(rows.first()).toContainText('Funded ·', { timeout: 30_000 });
  await rows.first().click();
  await expect(check.getByRole('button', { name: 'Show Private Key' })).toBeVisible({ timeout: 30_000 });
  await expect(check.getByText('You Receive')).toBeVisible();
  await press(check, 'Show Private Key');
  const keyPanel = panel(page, 'Private Key');
  const key = (await keyPanel.locator('.sr-only').innerText()).trim();
  expect(key).toMatch(/^[cKL5][1-9A-HJ-NP-Za-km-z]{50,51}$/);
  await keyPanel.getByRole('button', { name: 'Close' }).click();
  await expect(keyPanel).toBeHidden();

  await page.getByRole('button', { name: 'Cash a Check', exact: true }).click();
  const cash = panel(page, 'Cash a Check');
  await cash.getByPlaceholder('Private key (WIF format)').fill(key);
  await expect(cash.getByRole('button', { name: 'Cash Check' })).toBeEnabled({ timeout: 30_000 });
  await press(cash, 'Cash Check');
  await expect(cash.getByText('Funds are on their way to your wallet')).toBeVisible();
  await press(cash, 'Done');
  mine();

  await page.getByRole('button', { name: 'Cash a Check', exact: true }).click();
  await cash.getByPlaceholder('Private key (WIF format)').fill(key);
  await expect(cash.getByText('This key holds no coins.')).toBeVisible({ timeout: 30_000 });
  await expect(cash.getByRole('button', { name: 'Cash Check' })).toBeDisabled();
  await cash.getByRole('button', { name: 'Close' }).click();

  const swept = page.getByRole('list', { name: 'Your Checks' }).getByRole('button').filter({ hasText: 'Swept' }).first();
  await expect(swept).toBeVisible({ timeout: 30_000 });
  await swept.click();
  await press(check, 'Delete');
  const remove = panel(page, 'Delete Check');
  await press(remove, 'Delete');
  await expect(remove).toBeHidden();
  await expect(page.getByText('Check deleted successfully')).toBeVisible();

  await page.getByRole('link', { name: 'Receive', exact: true }).click();
  await expect(page).toHaveURL(/\/receive$/);
  await noKeyLeft(page, key);
  await page.goBack();
  await expect(write).toBeVisible({ timeout: 30_000 });
  await noKeyLeft(page, key);
});

test('the create link opens the Write a Check panel', async ({ page }) => {
  await signIn(page);
  await page.goto('/checks?create=1');
  await expect(panel(page, 'Write a Check')).toBeVisible();
  await expect(page).toHaveURL(/\/checks$/);
});
