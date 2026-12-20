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
const marketId = () => env('WEBUI_TRUTHCOIN_MARKET', 'the id of a live binary Truthcoin market');

async function mineBlock(page: Page) {
  execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
  await page.waitForTimeout(3_000);
}

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

async function confirmWithPassword(page: Page, txidText: string) {
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: /^Confirm/ }).click();
  await expect(dialog.getByRole('alert')).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: /^Confirm/ }).click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByRole('status').filter({ hasText: txidText })).toBeVisible();
}

test('the Truthcoin tabs open each page', async ({ page }) => {
  await signIn(page);
  await page.goto('/chain?name=truthcoin');
  await expect(page.getByText('In Truthcoin')).toBeVisible();
  for (const [tab, heading] of [
    ['Markets', 'Prediction markets'],
    ['Portfolio', 'Portfolio'],
    ['Voting', 'Oracle voting'],
  ]) {
    await page.getByRole('link', { name: tab, exact: true }).click();
    await expect(page.getByRole('heading', { name: heading, exact: true })).toBeVisible();
    await noOverflow(page);
  }
});

test('a phone shows the Truthcoin tabs in the tab bar', async ({ page, isMobile }) => {
  test.skip(!isMobile, 'the tab bar is for phones');
  await signIn(page);
  await page.goto('/chain?name=truthcoin');
  const tabs = page.getByRole('navigation', { name: 'Tabs' });
  await expect(tabs.getByRole('link')).toHaveText(['Overview', 'Markets', 'Portfolio', 'Voting', 'Channels', 'More']);
  await tabs.getByRole('link', { name: 'Voting', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Oracle voting', exact: true })).toBeVisible();
  await expect(tabs.getByRole('link', { name: 'Voting', exact: true })).toHaveAttribute('aria-current', 'page');
  await noOverflow(page);
});

test('a buy and a sell need the wallet password', async ({ page }) => {
  test.setTimeout(180_000);
  await signIn(page);
  await page.goto('/chain?name=truthcoin&tab=markets');
  await page.locator(`[role="link"]`).first().waitFor();
  await page.goto(`/chain?name=truthcoin&tab=markets&market=${marketId()}`);
  await expect(page.getByRole('link', { name: 'Markets' }).first()).toBeVisible();
  await noOverflow(page);

  await page.getByLabel('Shares to buy').fill('10000');
  await expect(page.getByText('Total cost')).toBeVisible();
  await page.getByRole('button', { name: /^Buy / }).last().click();
  await confirmWithPassword(page, 'Bought shares.');
  await page.getByRole('tab', { name: 'Sell' }).click();
  await expect(async () => {
    await mineBlock(page);
    await expect(page.getByText(/you hold [1-9]\d{4,}/)).toBeVisible({ timeout: 5_000 });
  }).toPass({ timeout: 90_000 });
  await page.getByRole('button', { name: 'Max' }).click();
  await expect(page.getByText('You receive')).toBeVisible();
  await page.getByRole('button', { name: /^Sell / }).last().click();
  await confirmWithPassword(page, 'Sold shares.');
  await noOverflow(page);
});

test('the portfolio lists the open positions', async ({ page }) => {
  await signIn(page);
  await page.goto('/chain?name=truthcoin&tab=portfolio');
  await expect(page.getByText('Portfolio value')).toBeVisible();
  await expect(page.getByText('Positions load')).toHaveCount(0);
  await noOverflow(page);
});

test('a new Truthcoin address needs the wallet password', async ({ page }) => {
  await signIn(page);
  await page.goto('/chain?name=truthcoin');
  await page.getByRole('button', { name: 'Receive' }).click();
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Get address' }).click();
  await expect(page.getByRole('img', { name: 'QR code' })).toBeVisible();
  await noOverflow(page);
});

test('a Votecoin send needs the wallet password', async ({ page }) => {
  test.setTimeout(90_000);
  await signIn(page);
  await page.goto('/chain?name=truthcoin&tab=voting');
  await expect(page.getByRole('heading', { name: 'Send Votecoin' })).toBeVisible();
  test.skip(await page.getByText('This wallet holds no Votecoin.').isVisible(), 'the wallet holds no Votecoin');
  await page.goto('/chain?name=truthcoin');
  await page.getByRole('button', { name: 'Receive' }).click();
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Get address' }).click();
  const address = (await page.locator('p.font-mono').innerText()).trim();
  await page.goto('/chain?name=truthcoin&tab=voting');
  await page.getByLabel('To address').fill(address);
  await page.getByLabel('Amount (Votecoin)').fill('1');
  await page.getByRole('button', { name: 'Send Votecoin' }).click();
  await confirmWithPassword(page, 'Votecoin sent.');
  await noOverflow(page);
});
