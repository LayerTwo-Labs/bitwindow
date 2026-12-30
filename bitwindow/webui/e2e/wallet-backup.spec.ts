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
  await expect(page.getByText('Restore from Backup')).toBeVisible();
}

async function noSidewaysScroll(page: Page) {
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(overflow).toBe(0);
}

test('a backup goes to the folder the user picks, and Create Backup waits for one', async ({ page, isMobile }) => {
  test.skip(isMobile, 'a phone downloads the backup');
  await page.addInitScript(() => {
    const store = window as unknown as { backupHead: number[]; showDirectoryPicker: () => Promise<unknown> };
    store.backupHead = [];
    store.showDirectoryPicker = async () => ({
      name: 'Backups',
      getFileHandle: async () => ({
        createWritable: async () => ({
          write: async (data: Uint8Array) => {
            store.backupHead = [...data.subarray(0, 2)];
          },
          close: async () => {},
        }),
      }),
    });
  });
  await signIn(page);
  await openWalletSettings(page);
  await page.getByRole('button', { name: 'Create Backup' }).click();
  await expect(page.getByRole('button', { name: 'Create Backup' })).toBeDisabled();
  await page.getByRole('button', { name: /Save Location/ }).click();
  await expect(page.getByText('Backups', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Create Backup' }).click();
  await expect(page.getByText('Backup Complete!')).toBeVisible();
  await expect(page.getByText(/^Backups\/bitwindow-backup-.+\.zip$/)).toBeVisible();
  const head = await page.evaluate(() => (window as unknown as { backupHead: number[] }).backupHead);
  expect(String.fromCharCode(...head)).toBe('PK');
});

test('a backup downloads, and a restore asks its password and keeps the wallets here', async ({ page }, info) => {
  await page.addInitScript(() => {
    delete (window as unknown as { showDirectoryPicker?: unknown }).showDirectoryPicker;
  });
  await signIn(page);
  await openWalletSettings(page);
  await page.getByRole('button', { name: 'Create Backup' }).click();
  const download = page.waitForEvent('download');
  await page.getByRole('button', { name: 'Create Backup' }).click();
  const file = info.outputPath('backup.zip');
  await (await download).saveAs(file);
  expect(readFileSync(file).subarray(0, 2).toString()).toBe('PK');
  await expect(page.getByText('Backup Complete!')).toBeVisible();
  await page.getByRole('button', { name: 'Complete' }).click();

  await page.getByRole('button', { name: 'Restore from Backup' }).click();
  await expect(page.getByRole('heading', { name: 'Restore from Backup' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Restore Selected Backup' })).toBeDisabled();
  await noSidewaysScroll(page);
  await page.locator('input[type=file]').setInputFiles(file);
  await expect(page.getByText('backup.zip')).toBeVisible();
  await page.getByRole('button', { name: 'Restore Selected Backup' }).click();

  const ask = page.getByRole('region', { name: 'Encrypted Wallet Backup' });
  await ask.getByPlaceholder('Enter wallet password').fill('wrong password');
  await ask.getByRole('button', { name: 'Restore' }).click();
  await expect(ask.getByText('Incorrect password. Please try again.')).toBeVisible();
  await ask.getByPlaceholder('Enter wallet password').fill(walletPassword());
  await ask.getByRole('button', { name: 'Restore' }).click();
  // A backup with multisig or cheque records adds them; a wallet-only backup of this node adds nothing.
  await expect(
    page.getByText(/^(Restored the backup\. Your other wallets stay\.|Restore failed: every wallet of the backup is here already)$/),
  ).toBeVisible();
  await noSidewaysScroll(page);
  await page.getByRole('button', { name: 'Close' }).click();
  await expect(page.getByText('Restore from Backup')).toBeVisible();
});

test('a damaged backup file fails with no change', async ({ page }) => {
  await signIn(page);
  await openWalletSettings(page);
  await page.getByRole('button', { name: 'Restore from Backup' }).click();
  await page.locator('input[type=file]').setInputFiles({ name: 'broken.zip', mimeType: 'application/zip', buffer: Buffer.from('not a zip') });
  await page.getByRole('button', { name: 'Restore Selected Backup' }).click();
  await expect(page.getByText(/^Restore failed: /)).toBeVisible();
  await expect(page.getByRole('region', { name: 'Encrypted Wallet Backup' })).toHaveCount(0);
  await noSidewaysScroll(page);
  await page.getByRole('button', { name: 'Close' }).click();
  await expect(page.getByText('Restore from Backup')).toBeVisible();
});

test('a broken backup file shows why the restore failed', async ({ page }) => {
  await signIn(page);
  await openWalletSettings(page);
  await page.getByRole('button', { name: 'Restore from Backup' }).click();
  await page.locator('input[type=file]').setInputFiles({ name: 'broken.zip', mimeType: 'application/zip', buffer: Buffer.from('not a zip') });
  await page.getByRole('button', { name: 'Restore Selected Backup' }).click();
  await expect(page.getByText(/^Restore failed: invalid zip/)).toBeVisible();
});
