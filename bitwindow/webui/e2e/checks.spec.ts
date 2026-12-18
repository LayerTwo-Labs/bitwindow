import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const walletPassword = () => env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet');
const mine = () => execFileSync(env('WEBUI_MINE', 'a command that mines one block'));

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
}

async function withPassword(scope: Locator, button: string, wrongText: string) {
  await scope.getByLabel('Wallet password').fill('wrong password');
  await scope.getByRole('button', { name: button, exact: true }).click();
  await expect(scope.getByText(wrongText)).toBeVisible();
  await scope.getByLabel('Wallet password').fill(walletPassword());
  await scope.getByRole('button', { name: button, exact: true }).click();
}

function panel(page: Page): Locator {
  return page.getByRole('heading', { name: /^Check for / }).locator('xpath=../..');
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
  await page.getByRole('link', { name: 'Send/Receive' }).click();
  await page.getByRole('link', { name: 'Checks', exact: true }).click();
  await expect(page).toHaveURL(/\/checks$/);

  await page.getByLabel('Wallet password').fill('wrong password');
  await page.getByRole('button', { name: 'Continue' }).click();
  await expect(page.getByText('wrong wallet password')).toBeVisible();
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Continue' }).click();
  const create = page.getByRole('button', { name: /^Create (New Check|Your First Check)$/ });
  await expect(create).toBeVisible();

  await create.click();
  const createDialog = page.getByRole('dialog', { name: 'Create Check' });
  await createDialog.getByLabel('How much should the check be for?').fill('0.00123');
  await createDialog.getByLabel('Wallet password').fill(walletPassword());
  await createDialog.getByRole('button', { name: 'Create', exact: true }).click();
  await expect(createDialog).toBeHidden();

  const check = panel(page);
  await expect(check.getByRole('heading', { name: 'Check for 0.0012,3000 ECX' })).toBeVisible();
  await expect(check.getByText('Awaiting funding')).toBeVisible();
  await expect(check.getByRole('img', { name: 'QR code' })).toBeVisible();
  await expect(check.getByText('From your wallet')).toBeVisible();
  await check.getByLabel('Wallet password').fill(walletPassword());
  await check.getByRole('button', { name: 'Fund with Wallet' }).click();
  await expect(page.getByText(/Transaction sent\. TXID/)).toBeVisible();
  mine();

  const rows = page.locator('main [role="row"], main li').filter({ hasText: '0.0012,3000 ECX' });
  await expect(rows.first()).toBeVisible();
  const phone = (page.viewportSize()?.width ?? 1280) < 640;
  if (phone) {
    await rows.first().getByRole('button', { name: 'View Details' }).click({ timeout: 30_000 });
  } else {
    await expect(rows.first().getByText('Funded', { exact: true })).toBeVisible({ timeout: 30_000 });
    await rows.first().click();
  }
  await expect(check.getByText('Private Key (WIF)')).toBeVisible({ timeout: 30_000 });
  const key = (await check.locator('.font-mono').innerText()).trim();
  expect(key).toMatch(/^[cKL5][1-9A-HJ-NP-Za-km-z]{50,51}$/);
  await expect(check.getByText('You receive')).toBeVisible();
  await check.getByRole('button', { name: 'Close' }).click();
  await expect(check).toBeHidden();

  await page.getByRole('button', { name: 'Cash Check', exact: true }).click();
  const cash = page.getByRole('dialog', { name: 'Cash Check' });
  await cash.getByPlaceholder('Private key (WIF format)').fill(key);
  await expect(cash.getByText('You receive:')).toBeVisible();
  await withPassword(cash, 'Cash Check', 'Failed to cash check: wrong wallet password');
  const cashed = page.getByRole('dialog', { name: 'Your Check was Cashed' });
  await expect(cashed.getByText('Funds are on their way to your wallet')).toBeVisible();
  await cashed.getByRole('button', { name: 'Done' }).click();
  mine();

  await page.getByRole('button', { name: 'Cash Check', exact: true }).click();
  await cash.getByPlaceholder('Private key (WIF format)').fill(key);
  await expect(cash.getByText('This key holds no coins.')).toBeVisible({ timeout: 30_000 });
  await expect(cash.getByRole('button', { name: 'Cash Check' })).toBeDisabled();
  await cash.getByRole('button', { name: 'Close' }).click();

  const swept = page.locator('main [role="row"], main li').filter({ hasText: /Swept/ }).first();
  await expect(swept).toBeVisible({ timeout: 30_000 });
  if (phone) {
    await swept.getByRole('button', { name: 'Delete check' }).click();
  } else {
    await swept.getByRole('button', { name: 'Row menu' }).click();
    await page.getByRole('menuitem', { name: 'Delete' }).click();
  }
  const remove = page.getByRole('dialog', { name: 'Delete Check' });
  await withPassword(remove, 'Delete', 'Could not delete the check: wrong wallet password');
  await expect(remove).toBeHidden();
  await expect(page.getByText('Check deleted successfully')).toBeVisible();

  await page.getByRole('link', { name: 'Receive', exact: true }).click();
  await expect(page).toHaveURL(/\/receive$/);
  await noKeyLeft(page, key);
  await page.goBack();
  await expect(page.getByLabel('Wallet password')).toBeVisible();
  await noKeyLeft(page, key);
});

test('Write a Check opens Create Check after the password', async ({ page }) => {
  await signIn(page);
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'Write a Check' }).click();
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Continue' }).click();
  await expect(page.getByRole('dialog', { name: 'Create Check' })).toBeVisible();
  await expect(page).toHaveURL(/\/checks$/);
});
