import { execFileSync } from 'node:child_process';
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

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
}

async function open(page: Page, item: string, path: RegExp) {
  await openMenuItem(page, item);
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
  const results = page.getByRole('list', { name: 'Hashes' });
  const hash = async (name: string, value: string) => {
    await results.getByRole('button', { name: new RegExp(`^${name} `) }).click();
    const panel = page.getByRole('region', { name, exact: true });
    await expect(panel).toContainText(value);
    await panel.getByRole('button', { name: 'Close' }).click();
  };
  await page.getByPlaceholder('Enter text to hash').fill('abc');
  await hash('SHA256', 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  await hash('Hash160', 'bb1be98c142444d7a56aa3981c3942a978e4dc33');
  await page.getByRole('tab', { name: 'Hex' }).click();
  const input = page.getByPlaceholder('Enter hex without spaces or 0x prefix');
  await expect(page.getByRole('alert').filter({ hasText: 'Input:' })).toHaveText('Input: Invalid length');
  await input.fill('636261');
  await page.getByRole('button', { name: 'More Actions' }).click();
  await page.getByRole('menuitem', { name: 'Flip Bytes' }).click();
  await expect(input).toHaveValue('616263');
  await hash('SHA256', 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  await page.getByRole('switch', { name: 'HMAC' }).click();
  await page.getByPlaceholder('Enter key hex').fill('4a656665');
  await input.fill('7768617420646f2079612077616e7420666f72206e6f7468696e673f');
  await hash('HMAC-SHA256', '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843');
  await page.getByRole('button', { name: 'Help' }).click();
  const help = page.getByRole('region', { name: 'Hash Calculator Help' });
  await expect(help).toBeVisible();
  await help.getByRole('button', { name: 'Close' }).click();
  await fits(page);
});

test('the converter reads the input through bitwindowd', async ({ page }) => {
  await signIn(page);
  await open(page, 'Converter', /\/converter$/);
  const input = page.getByPlaceholder('Paste an address, key, hash or text');
  await input.fill('deadbeef');
  await expect(page.getByText('Read as Hex')).toBeVisible();
  await expect(page.getByRole('list', { name: 'Encodings' })).toContainText('3q2+7w==');
  await expect(page.getByRole('list', { name: 'Hashes' })).toContainText(
    '281dd50f6f56bc6e867fe73dd614a73c55a647a479704f64804b574cafb0f5c5',
  );
  await page.getByRole('button', { name: 'Auto-Detect' }).click();
  await page.getByRole('menuitem', { name: 'Brainwallet Passphrase' }).click();
  await expect(input).toHaveAttribute('type', 'password');
  await input.fill('satoshi');
  await expect(page.getByRole('list', { name: 'Keys & Addresses' })).toContainText('cUtmkcvBd5HKk7cbQoAH7kDg3BnDCu7678Xs8S1PqVQrRNYaRDaW');
  await page.getByRole('button', { name: 'Show passphrase' }).click();
  await expect(input).toHaveAttribute('type', 'text');
  await fits(page);
});

test('graffiti goes on chain and shows in the explorer', async ({ page }, info) => {
  test.setTimeout(120_000);
  const message = `graffiti ${info.project.name} ${Date.now()}`;
  await signIn(page);
  await open(page, 'OP_RETURN Graffiti', /\/graffiti$/);
  await expect(page.getByRole('heading', { name: 'Graffiti', level: 1 })).toBeVisible();
  await fits(page);

  await page.getByRole('button', { name: 'New Graffiti' }).click();
  const panel = page.getByRole('region', { name: 'New Graffiti' });
  await expect(panel.getByRole('button', { name: 'Broadcast' })).toBeDisabled();
  await panel.getByLabel('Message').fill(message);
  await panel.getByRole('button', { name: 'Broadcast' }).click();
  await expect(panel.getByText('Graffiti broadcast')).toBeVisible({ timeout: 30_000 });
  await expect(panel.getByLabel('Message')).toHaveValue('');
  await panel.getByRole('button', { name: 'Close' }).click();

  execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
  const list = page.getByRole('list', { name: 'Graffiti' });
  const row = list.getByRole('listitem').filter({ hasText: message });
  await expect(row).toBeVisible({ timeout: 30_000 });
  await expect(row).toContainText(/Block \d/, { timeout: 30_000 });

  await page.getByRole('main').getByRole('button', { name: 'Search', exact: true }).click();
  await page.getByPlaceholder('Search by message or txid...').fill(message);
  await expect(list.getByRole('listitem')).toHaveCount(1);
  const today = await page.evaluate(() => {
    const d = new Date();
    return `${d.getFullYear()}-${`${d.getMonth() + 1}`.padStart(2, '0')}-${`${d.getDate()}`.padStart(2, '0')}`;
  });
  await page.getByLabel('From', { exact: true }).fill(today);
  await page.getByLabel('To', { exact: true }).fill(today);
  await expect(page.getByRole('button', { name: /^Clear From / })).toBeVisible();
  await expect(row).toBeVisible();
  await page.getByRole('button', { name: /^Clear From / }).click();
  await page.getByRole('button', { name: /^Clear To / }).click();
  await page.getByRole('main').getByRole('button', { name: 'Search', exact: true }).click();
  await expect(page.getByPlaceholder('Search by message or txid...')).toBeHidden();
  await page.getByRole('button', { name: 'Filter' }).click();
  await page.getByRole('menuitem', { name: 'Sort by Message' }).click();
  await page.getByRole('button', { name: 'Filter' }).click();
  await expect(page.getByRole('menuitem', { name: /^Sort by Message [↑↓]$/ })).toBeVisible();
  await page.keyboard.press('Escape');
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
