import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

async function openTruthcoin(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  await page.goto('/chain?name=truthcoin');
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

test('a ballot needs the wallet password and seals', async ({ page }, info) => {
  test.setTimeout(120_000);
  await openTruthcoin(page);
  await page.getByRole('link', { name: 'Voting', exact: true }).click();
  await expect(page).toHaveURL(/tab=voting/);
  const submit = page.getByRole('button', { name: 'Submit ballot' });
  await expect(submit).toBeVisible();
  const voter = page.getByLabel('Vote as');
  await expect(voter).toBeVisible();
  const count = await voter.locator('option').count();
  await voter.selectOption({ index: (info.project.name.length + Date.now()) % count });
  await page.getByRole('tablist', { name: /^Answer to / }).first().getByRole('tab', { name: 'Yes' }).click();
  await page.getByRole('button', { name: 'Rest inconclusive' }).click();
  await noOverflow(page);
  await submit.click();
  const dialog = page.getByRole('dialog', { name: 'Submit ballot' });
  await dialog.getByLabel('Wallet password').fill('not the password');
  await dialog.getByRole('button', { name: 'Confirm submit' }).click();
  await expect(dialog.getByText(/wrong wallet password/)).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet'));
  await dialog.getByRole('button', { name: 'Confirm submit' }).click();
  await expect(page.getByText(/Ballot sealed|already sealed a ballot/).first()).toBeVisible();
});

test('a private key import checks the key before it asks the node', async ({ page }) => {
  await openTruthcoin(page);
  await page.getByRole('link', { name: 'Portfolio', exact: true }).click();
  await page.getByRole('button', { name: 'Portfolio menu' }).click();
  await page.getByRole('menuitem', { name: 'Import private key' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel('Private key').fill('ab');
  await expect(dialog.getByText('A key is 64 characters long. This one is 2.')).toBeVisible();
  await noOverflow(page);
});

test('the create and channel tabs open', async ({ page }) => {
  await openTruthcoin(page);
  await page.getByRole('link', { name: 'Markets', exact: true }).click();
  await page.getByRole('button', { name: 'Create market' }).first().click();
  await expect(page).toHaveURL(/tab=create/);
  await expect(page.getByLabel('Title', { exact: true })).toBeVisible();
  await noOverflow(page);
  await page.getByRole('link', { name: 'Channels', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Channels' })).toBeVisible();
  await noOverflow(page);
});
