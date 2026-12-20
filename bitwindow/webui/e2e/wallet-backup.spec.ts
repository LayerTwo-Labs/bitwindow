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

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
}

async function openWalletSettings(page: Page) {
  await page.goto('/settings?section=wallet');
  await expect(page.getByText('Restore from backup')).toBeVisible();
}

async function noSidewaysScroll(page: Page) {
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(overflow).toBe(0);
}

test('a backup downloads, and a restore asks its password and keeps the wallets here', async ({ page }, info) => {
  await signIn(page);
  await openWalletSettings(page);
  await page.getByRole('button', { name: 'Back up' }).click();
  await page.getByLabel('Wallet password').fill(walletPassword());
  const download = page.waitForEvent('download');
  await page.getByRole('button', { name: 'Create Backup' }).click();
  const file = info.outputPath('backup.zip');
  await (await download).saveAs(file);
  expect(readFileSync(file).subarray(0, 2).toString()).toBe('PK');
  await expect(page.getByText('Backup complete!')).toBeVisible();
  await page.getByRole('button', { name: 'Complete' }).click();

  await page.getByRole('button', { name: 'Restore', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Restore from backup' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Restore selected backup' })).toBeDisabled();
  await noSidewaysScroll(page);
  await page.locator('input[type=file]').setInputFiles(file);
  await expect(page.getByText('backup.zip')).toBeVisible();
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Restore selected backup' }).click();

  const dialog = page.getByRole('dialog', { name: 'Encrypted wallet backup' });
  await dialog.getByLabel('Password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Restore' }).click();
  await expect(dialog.getByText('Incorrect password. Please try again.')).toBeVisible();
  await dialog.getByLabel('Password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Restore' }).click();
  // A backup with multisig or cheque records adds them; a wallet-only backup of this node adds nothing.
  await expect(
    page.getByText(/^(Restored the backup\. Your other wallets stay\.|Restore failed: every wallet of the backup is here already)$/),
  ).toBeVisible();
  await noSidewaysScroll(page);
  await page.getByRole('button', { name: 'Close' }).click();
  await expect(page.getByText('Restore from backup')).toBeVisible();
});

test('a damaged backup file fails with no change', async ({ page }) => {
  await signIn(page);
  await openWalletSettings(page);
  await page.getByRole('button', { name: 'Restore', exact: true }).click();
  await page.locator('input[type=file]').setInputFiles({ name: 'broken.zip', mimeType: 'application/zip', buffer: Buffer.from('not a zip') });
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Restore selected backup' }).click();
  await expect(page.getByText(/^Restore failed: /)).toBeVisible();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await noSidewaysScroll(page);
  await page.getByRole('button', { name: 'Close' }).click();
  await expect(page.getByText('Restore from backup')).toBeVisible();
});

test('a wrong wallet password keeps the restore form', async ({ page }) => {
  await signIn(page);
  await openWalletSettings(page);
  await page.getByRole('button', { name: 'Restore', exact: true }).click();
  await page.locator('input[type=file]').setInputFiles({ name: 'broken.zip', mimeType: 'application/zip', buffer: Buffer.from('not a zip') });
  await page.getByLabel('Wallet password').fill('wrong password');
  await page.getByRole('button', { name: 'Restore selected backup' }).click();
  await expect(page.getByText('Incorrect password', { exact: true })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Restore from backup' })).toBeVisible();
});
