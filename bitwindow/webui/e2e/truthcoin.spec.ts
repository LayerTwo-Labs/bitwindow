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
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

async function confirm(page: Page, title: string | RegExp, toast: string) {
  const panel = page.getByRole('region', { name: title });
  await panel.getByRole('button', { name: /^Confirm/ }).click();
  await expect(panel).toHaveCount(0);
  await expect(page.getByText(toast).first()).toBeVisible();
}

test('the Truthcoin pages open from Home and from More', async ({ page, isMobile }) => {
  await signIn(page);
  await page.goto('/chain?name=truthcoin');
  await page.getByRole('button', { name: 'Markets', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Markets', exact: true })).toBeVisible();
  const nav = page.getByRole('navigation', { name: isMobile ? 'Tabs' : 'Chains' });
  await expect(nav.getByRole('link', { name: 'More', exact: true })).toHaveAttribute('aria-current', 'page');
  for (const name of ['Portfolio', 'Voting', 'Channels']) {
    await nav.getByRole('link', { name: 'More', exact: true }).click();
    await expect(page.getByRole('heading', { name: 'More', exact: true })).toBeVisible();
    await page.getByRole('region', { name: 'Truthcoin' }).getByRole('button', { name, exact: true }).click();
    await expect(page.getByRole('heading', { name, exact: true })).toBeVisible();
    await noOverflow(page);
  }
  await page.getByRole('button', { name: 'Back' }).click();
  await expect(page.getByRole('heading', { name: 'More', exact: true })).toBeVisible();
  await expect(page).toHaveURL(/\/chain\?name=truthcoin&tab=more$/);
  await page.getByRole('region', { name: 'Parent Chain' }).getByRole('button', { name: 'Withdrawal Explorer' }).click();
  await expect(page).toHaveURL(/\/chain\?name=truthcoin&tab=withdrawals$/);
  await expect(nav.getByRole('link', { name: 'More', exact: true })).toHaveAttribute('aria-current', 'page');
});

test('a phone shows Home, Activity, Drivechain and More in the Truthcoin tab bar', async ({ page, isMobile }) => {
  test.skip(!isMobile, 'the tab bar is for phones');
  await signIn(page);
  await page.goto('/chain?name=truthcoin&tab=voting');
  const tabs = page.getByRole('navigation', { name: 'Tabs' });
  await expect(tabs.getByRole('link')).toHaveText(['Home', 'Activity', 'Drivechain', 'More']);
  await expect(tabs.getByRole('link', { name: 'More', exact: true })).toHaveAttribute('aria-current', 'page');
  await tabs.getByRole('link', { name: 'Home', exact: true }).click();
  await page.getByRole('button', { name: 'Voting', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Voting', exact: true })).toBeVisible();
  await noOverflow(page);
});

test('a buy and a sell go out after the confirm', async ({ page }) => {
  test.setTimeout(180_000);
  await signIn(page);
  await page.goto('/chain?name=truthcoin&tab=markets');
  await page.getByRole('list', { name: 'Open Markets' }).waitFor();
  await page.goto(`/chain?name=truthcoin&tab=markets&market=${marketId()}`);
  await expect(page.getByRole('region', { name: 'Trade' })).toBeVisible();
  await noOverflow(page);

  await page.getByLabel('Shares to buy').fill('10000');
  await expect(page.getByText('Total Cost')).toBeVisible();
  await page.getByRole('button', { name: /^Buy / }).last().click();
  await confirm(page, /^Buy /, 'Bought shares');
  await page.getByRole('tab', { name: 'Sell' }).click();
  await expect(async () => {
    await mineBlock(page);
    await expect(page.getByText(/You hold [1-9][\d,]{5,} shares/)).toBeVisible({ timeout: 5_000 });
  }).toPass({ timeout: 90_000 });
  await page.getByRole('button', { name: 'Max' }).click();
  await expect(page.getByText('You Receive', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: /^Sell / }).last().click();
  await confirm(page, /^Sell /, 'Sold shares');
  await noOverflow(page);
});

test('the portfolio lists the open positions', async ({ page }) => {
  await signIn(page);
  await page.goto('/chain?name=truthcoin&tab=portfolio');
  await expect(page.getByText(/^Pays at most/)).toBeVisible();
  await expect(page.getByText('Positions load')).toHaveCount(0);
  await noOverflow(page);
});

test('a new Truthcoin address shows at once', async ({ page }) => {
  await signIn(page);
  await page.goto('/chain?name=truthcoin');
  await page.getByRole('button', { name: 'Receive' }).click();
  await expect(page.getByRole('region', { name: 'Receive' }).getByRole('img', { name: 'QR code' })).toBeVisible();
  await noOverflow(page);
});

test('a Votecoin send goes out after the confirm', async ({ page }) => {
  test.setTimeout(90_000);
  await signIn(page);
  await page.goto('/chain?name=truthcoin&tab=voting');
  await page.getByRole('button', { name: 'Send Votecoin' }).click();
  await expect(page.getByRole('region', { name: 'Send Votecoin' })).toBeVisible();
  test.skip(await page.getByText('This wallet holds no Votecoin.').isVisible(), 'the wallet holds no Votecoin');
  await page.goto('/chain?name=truthcoin');
  await page.getByRole('button', { name: 'Receive' }).click();
  const copy = page.getByRole('region', { name: 'Receive' }).getByRole('button', { name: 'Copy address' });
  const address = ((await copy.locator('.sr-only').textContent()) ?? '').trim();
  expect(address).not.toBe('');
  await page.goto('/chain?name=truthcoin&tab=voting');
  await page.getByRole('button', { name: 'Send Votecoin' }).click();
  const send = page.getByRole('region', { name: 'Send Votecoin' });
  await send.getByLabel('To Address').fill(address);
  await send.getByLabel('Amount').fill('1');
  await send.getByRole('button', { name: 'Send Votecoin' }).click();
  await confirm(page, 'Send Votecoin', 'Votecoin sent');
  await noOverflow(page);
});
