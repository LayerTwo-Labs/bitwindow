import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { isPhone } from './shell';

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
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
}

const tabBar = (page: Page) => page.getByRole('navigation', { name: 'Tabs' });

async function expectActive(page: Page, tab: string) {
  await expect(tabBar(page).getByRole('link', { name: tab, exact: true })).toHaveAttribute('aria-current', 'page');
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

test('a phone shows the tab bar on the tab pages and a back button on the other pages', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  await expect(page.getByRole('navigation', { name: 'Chains' })).toHaveCount(0);
  await expectActive(page, 'Wallet');
  await expect(page.getByRole('link', { name: 'Send/Receive' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Wallets' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Network' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Settings' })).toHaveCount(0);

  await page.getByRole('link', { name: 'UTXOs' }).click();
  await expect(page).toHaveURL(/\/utxos$/);
  await expectActive(page, 'Wallet');

  await tabBar(page).getByRole('link', { name: 'Overview' }).click();
  await expect(page).toHaveURL(/\/overview$/);
  await expectActive(page, 'Overview');
  await expect(page.getByRole('link', { name: 'Send/Receive' })).toHaveCount(0);
  await noOverflow(page);

  await tabBar(page).getByRole('link', { name: 'Sidechains' }).click();
  await expect(page).toHaveURL(/\/sidechains$/);
  await expectActive(page, 'Sidechains');

  await tabBar(page).getByRole('link', { name: 'More' }).click();
  await expect(page).toHaveURL(/\/more$/);
  await expectActive(page, 'More');
  const main = page.getByRole('main');
  await expect(main.getByRole('heading', { name: 'More', exact: true })).toBeVisible();
  const network = main.getByRole('region', { name: 'Network' });
  await expect(network.getByText('L1 blocks')).toBeVisible();
  await expect(network.getByText(/^\d+$/).first()).toBeVisible();
  await noOverflow(page);

  const signOut = main.getByRole('button', { name: 'Sign out' });
  await signOut.scrollIntoViewIfNeeded();
  await main.evaluate((m) => m.scrollTo(0, m.scrollHeight));
  const row = await signOut.boundingBox();
  const bar = await tabBar(page).boundingBox();
  expect((row?.y ?? 0) + (row?.height ?? 0)).toBeLessThanOrEqual(bar?.y ?? 0);

  await main.getByRole('link', { name: 'Address Book', exact: true }).click();
  await expect(page).toHaveURL(/\/address-book$/);
  await expect(tabBar(page)).toHaveCount(0);
  await expect(page.getByRole('banner').getByText('Address Book', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Back' }).click();
  await expect(page).toHaveURL(/\/more$/);
  await expectActive(page, 'More');
});

test('a phone back button opens the tab of a page that has no history entry before it', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  await page.goto('/deniability');
  await expect(page.getByRole('banner').getByText('Deniability', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Back' }).click();
  await expect(page).toHaveURL(/\/more$/);

  await page.goto('/settings');
  await page.getByRole('button', { name: 'Back' }).click();
  await expect(page).toHaveURL(/\/more$/);
});

test('a phone opens the wallet menu and the network facts from the top bar', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  await page.getByRole('button', { name: 'Wallets' }).click();
  await expect(page.getByRole('menuitem').first()).toBeVisible();
  await page.keyboard.press('Escape');
  await page.getByRole('button', { name: 'Network' }).click();
  await expect(page.getByText('Enforcer blocks')).toBeVisible();
  await noOverflow(page);
});

test('a phone opens a chain from the chain sheet', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  const button = page.getByRole('button', { name: 'Chains' });
  await expect(button).toBeVisible();
  for (const tab of ['Overview', 'Sidechains', 'More']) {
    await tabBar(page).getByRole('link', { name: tab, exact: true }).click();
    await expectActive(page, tab);
    await expect(button).toBeVisible();
  }

  await button.click();
  const sheet = page.getByRole('dialog', { name: 'Chains' });
  const l1 = sheet.getByRole('link').first();
  await expect(l1).toContainText(/^(eCash|Bitcoin)L1/);
  await expect(l1).toHaveAttribute('aria-current', 'page');
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);

  await button.click();
  const running = sheet.getByRole('link').filter({ hasText: /Slot \d+ · Running/ }).first();
  await expect(running, 'a sidechain runs in the kit').toBeVisible();
  const href = (await running.getAttribute('href')) ?? '';
  expect(href).toMatch(/^\/chain\?name=\w+$/);
  await running.click();
  await expect(sheet).toHaveCount(0);
  await expect(page).toHaveURL(new RegExp(`${href.replace('?', '\\?')}$`));
  await expect(tabBar(page).getByRole('link')).toHaveText(['Overview', 'More']);
  await expectActive(page, 'Overview');
  await expect(page.getByRole('button', { name: 'Back' })).toHaveCount(0);
  await noOverflow(page);

  await button.click();
  await expect(sheet.locator('a[aria-current=page]')).toHaveAttribute('href', href);
  await sheet.getByRole('link').first().click();
  await expect(page).toHaveURL(/\/$/);
  await expect(tabBar(page).getByRole('link')).toHaveText(['Overview', 'Wallet', 'Sidechains', 'More']);
});

test('a desktop keeps the rail, the top tabs and the gear menu', async ({ page }) => {
  test.skip(isPhone(page), 'desktop layout');
  await signIn(page);
  await expect(page.getByRole('navigation', { name: 'Chains' })).toBeVisible();
  await expect(tabBar(page)).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Chains' })).toHaveCount(0);
  await page.goto('/address-book');
  await expect(page.getByRole('button', { name: 'Back' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Settings' })).toBeVisible();
});
