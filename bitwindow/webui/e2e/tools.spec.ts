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

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
}

async function open(page: Page, item: string, path: RegExp) {
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: item }).click();
  await expect(page).toHaveURL(path);
}

/** No sideways scroll, and each control is inside the viewport. */
async function fits(page: Page) {
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
  const outside = await page.evaluate(() =>
    Array.from(document.querySelectorAll('main button, main input, main select, main textarea, main a'))
      .map((e) => e.getBoundingClientRect())
      .filter((r) => r.width > 0 && (r.left < -0.5 || r.right > window.innerWidth + 0.5)).length,
  );
  expect(outside).toBe(0);
}

test('the hash calculator hashes text and hex in the browser', async ({ page }) => {
  await signIn(page);
  await open(page, 'Hash Calculator', /\/hash-calculator$/);
  const results = page.getByRole('list', { name: 'Hash results' });
  await page.getByLabel('Input').fill('abc');
  await expect(results).toContainText('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  await expect(results).toContainText('bb1be98c142444d7a56aa3981c3942a978e4dc33');
  await page.getByRole('checkbox', { name: 'Hex' }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'Input:' })).toHaveText('Input: Invalid length');
  await page.getByLabel('Input').fill('636261');
  await page.getByRole('button', { name: 'More actions' }).click();
  await page.getByRole('menuitem', { name: 'Flip Bytes' }).click();
  await expect(page.getByLabel('Input')).toHaveValue('616263');
  await expect(results).toContainText('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  await page.getByRole('checkbox', { name: 'HMAC' }).click();
  await page.getByLabel('Key').fill('4a656665');
  await page.getByLabel('Input').fill('7768617420646f2079612077616e7420666f72206e6f7468696e673f');
  await expect(results).toContainText('5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843');
  await page.getByRole('button', { name: 'Help' }).click();
  await expect(page.getByRole('dialog', { name: 'Hash Calculator Help' })).toBeVisible();
  await page.getByRole('button', { name: 'Close' }).first().click();
  await fits(page);
});

test('the converter reads the input through bitwindowd', async ({ page }) => {
  await signIn(page);
  await open(page, 'Converter', /\/converter$/);
  await page.getByLabel('Input').fill('deadbeef');
  await expect(page.getByText('read as Hex')).toBeVisible();
  await expect(page.getByRole('list', { name: 'Encodings' })).toContainText('3q2+7w==');
  await expect(page.getByRole('list', { name: 'Hashes' })).toContainText(
    '281dd50f6f56bc6e867fe73dd614a73c55a647a479704f64804b574cafb0f5c5',
  );
  await page.getByRole('combobox', { name: 'Format' }).selectOption({ label: 'Brainwallet passphrase' });
  await expect(page.getByLabel('Input')).toHaveAttribute('type', 'password');
  await page.getByLabel('Input').fill('satoshi');
  await expect(page.getByRole('list', { name: 'Keys & Addresses' })).toContainText('cUtmkcvBd5HKk7cbQoAH7kDg3BnDCu7678Xs8S1PqVQrRNYaRDaW');
  await page.getByRole('checkbox', { name: 'Show passphrase' }).click();
  await expect(page.getByLabel('Input')).toHaveAttribute('type', 'text');
  await fits(page);
});

test('graffiti goes on chain and shows in the explorer', async ({ page }, info) => {
  test.setTimeout(120_000);
  const message = `graffiti ${info.project.name} ${Date.now()}`;
  await signIn(page);
  await open(page, 'OP_RETURN Graffiti', /\/graffiti$/);
  await expect(page.getByRole('heading', { name: 'Graffiti Explorer' })).toBeVisible();
  await fits(page);

  await page.getByRole('button', { name: 'New Graffiti' }).click();
  const dialog = page.getByRole('dialog', { name: 'New Graffiti' });
  await expect(dialog.getByRole('button', { name: 'Broadcast' })).toBeDisabled();
  await dialog.getByLabel('Message').fill(message);
  await dialog.getByLabel('Wallet password').fill(`${walletPassword()}-wrong`);
  await dialog.getByRole('button', { name: 'Broadcast' }).click();
  await expect(dialog.getByRole('alert')).toContainText('Could not broadcast graffiti');
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Broadcast' }).click();
  await expect(dialog.getByText('Graffiti broadcast')).toBeVisible({ timeout: 30_000 });
  await expect(dialog.getByLabel('Message')).toHaveValue('');
  await dialog.getByRole('button', { name: 'Close' }).click();

  execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
  const table = page.getByRole('table', { name: 'Graffiti' });
  const row = table.getByRole('row').filter({ hasText: message });
  await expect(row).toBeVisible({ timeout: 30_000 });
  await expect(row.getByRole('cell').nth(1)).toHaveText(/^\d+$/, { timeout: 30_000 });

  await page.getByLabel('Search').fill(message);
  await expect(table.getByRole('row')).toHaveCount(2);
  const today = await page.evaluate(() => {
    const d = new Date();
    return `${d.getFullYear()}-${`${d.getMonth() + 1}`.padStart(2, '0')}-${`${d.getDate()}`.padStart(2, '0')}`;
  });
  await page.getByLabel('From').fill(today);
  await page.getByLabel('To').fill(today);
  await expect(row).toBeVisible();
  await page.getByRole('button', { name: 'Clear' }).click();
  await expect(page.getByLabel('Search')).toHaveValue('');
  await table.getByRole('columnheader', { name: 'Message' }).click();
  await expect(table.getByRole('columnheader', { name: /Message/ })).toHaveAttribute('aria-sort', 'ascending');
  await fits(page);
});

test('chain merchants link out in a new tab', async ({ page }) => {
  await signIn(page);
  await open(page, 'Chain Merchants', /\/merchants$/);
  const link = page.getByRole('link', { name: 'Bare Bitcoin' });
  await expect(link).toHaveAttribute('href', 'https://barebitcoin.no');
  await expect(link).toHaveAttribute('target', '_blank');
  await expect(page.getByRole('link', { name: 'River' })).toBeVisible();
  await fits(page);
});
