import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';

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
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

async function encrypted(page: Page, session: string): Promise<boolean> {
  const res = await page.request.post('/walletmanager.v1.WalletManagerService/GetWalletStatus', {
    headers: { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' },
    data: {},
  });
  expect(res.status()).toBe(200);
  return (await res.json()).encrypted === true;
}

async function pick(page: Page, item: string) {
  await page.getByRole('button', { name: 'Wallets' }).click();
  await page.getByRole('menuitem', { name: item }).click();
}

async function checkToggle(dialog: Locator, label: string, autocomplete: string) {
  const field = dialog.getByLabel(label, { exact: true });
  const secret = `secret-${label.length}`;
  await field.fill(secret);
  await expect(field).toHaveAttribute('type', 'password');
  await expect(field).toHaveAttribute('autocomplete', autocomplete);

  const row = field.locator('xpath=..');
  const show = row.getByRole('button', { name: 'Show password' });
  await expect(show).toHaveAttribute('aria-pressed', 'false');
  const box = await show.boundingBox();
  expect(box?.width).toBeGreaterThanOrEqual(32);
  expect(box?.height).toBeGreaterThanOrEqual(32);

  await show.click();
  await expect(field).toHaveAttribute('type', 'text');
  await expect(field).toHaveValue(secret);
  const hide = row.getByRole('button', { name: 'Hide password' });
  await expect(hide).toHaveAttribute('aria-pressed', 'true');
  await expect(field).not.toHaveAttribute('value', secret);

  await hide.click();
  await expect(field).toHaveAttribute('type', 'password');
  await expect(field).toHaveValue(secret);
}

async function noLeak(page: Page) {
  expect(page.url()).not.toContain('secret-');
  const stored = await page.evaluate(() => JSON.stringify({ ...localStorage }) + JSON.stringify({ ...sessionStorage }));
  expect(stored).not.toContain('secret-');
}

test('the encryption dialogs show and hide each password', async ({ page }) => {
  const session = await signIn(page);
  expect(await encrypted(page, session)).toBe(true);

  await pick(page, 'Change Password');
  let dialog = page.getByRole('dialog', { name: 'Change Encryption Password' });
  await checkToggle(dialog, 'Current Encryption Password', 'current-password');
  await checkToggle(dialog, 'New Encryption Password', 'new-password');
  await checkToggle(dialog, 'Confirm New Encryption Password', 'new-password');
  await noLeak(page);
  await dialog.getByRole('button', { name: 'Close' }).click();
  await expect(dialog).toBeHidden();

  await pick(page, 'Change Password');
  dialog = page.getByRole('dialog', { name: 'Change Encryption Password' });
  await expect(dialog.getByLabel('Current Encryption Password')).toHaveAttribute('type', 'password');
  await expect(dialog.getByRole('button', { name: 'Show password' })).toHaveCount(3);
  await dialog.getByRole('button', { name: 'Close' }).click();

  await pick(page, 'Remove Encryption');
  dialog = page.getByRole('dialog', { name: 'Remove Encryption' });
  await checkToggle(dialog, 'Current Password', 'current-password');
  await noLeak(page);
  await dialog.getByRole('button', { name: 'Close' }).click();
  await expect(dialog).toBeHidden();
});

test('the unlock and wallet password fields have no toggle, as in BitWindow', async ({ page }) => {
  await signIn(page);
  await pick(page, 'Lock Wallet');
  const dialog = page.getByRole('dialog', { name: 'Lock Wallet' });
  await expect(dialog.getByLabel('Wallet password')).toHaveAttribute('type', 'password');
  await expect(dialog.getByRole('button', { name: 'Show password' })).toHaveCount(0);
  await dialog.getByRole('button', { name: 'Close' }).click();
});
