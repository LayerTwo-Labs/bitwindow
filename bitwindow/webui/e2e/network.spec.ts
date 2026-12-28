import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';
import { openMenuItem, openTab } from './shell';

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

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

/** The value of a detail line, by its label. */
function detail(scope: Locator, label: string): Locator {
  return scope.getByText(label, { exact: true }).locator('xpath=following-sibling::*[1]');
}

async function openDebugWindow(page: Page) {
  await openMenuItem(page, 'Debug Window');
  await expect(page).toHaveURL(/\/debug$/);
}

test('Network shows the node statistics and the bandwidth bars', async ({ page }) => {
  await signIn(page);
  await openTab(page, 'Activity');
  await page.getByRole('link', { name: 'Network', exact: true }).click();
  await expect(page).toHaveURL(/\/network$/);
  const main = page.getByRole('main');
  await expect(main.getByRole('heading', { name: 'Network Statistics' })).toBeVisible();
  await expect(detail(main, 'Peers')).toHaveText(/^\d+ out, \d+ in$/);
  await expect(detail(main, 'Block Height')).toHaveText(/^[\d ]+$/);
  await expect(detail(main, 'Bitcoin Core')).toHaveText(/^PID \d+ · \d+ connections$/);
  await expect(main.getByRole('list', { name: 'Bars' })).toBeVisible({ timeout: 20_000 });
  await noOverflow(page);
});

test('the status bar lists the peers', async ({ page }) => {
  await signIn(page);
  const count = page.getByRole('contentinfo').getByRole('button', { name: /^\d+ peers?$/ });
  await expect(count).toBeVisible();
  await count.click();
  const list = page.getByRole('dialog', { name: 'Peers' });
  await expect(list.getByText(/^Peer id=\d+ addr=/).first()).toBeVisible();
  const box = await list.boundingBox();
  expect(box?.x ?? -1).toBeGreaterThanOrEqual(0);
  expect((box?.x ?? 0) + (box?.width ?? 0)).toBeLessThanOrEqual(page.viewportSize()?.width ?? 0);
  await noOverflow(page);
  await page.getByRole('main').click({ position: { x: 5, y: 5 } });
  await expect(list).toBeHidden();
});

test('the Debug Window shows the node, its peers and its binaries', async ({ page }) => {
  await signIn(page);
  await openDebugWindow(page);
  const main = page.getByRole('main');

  await expect(detail(main, 'Chain')).toHaveText('regtest');
  await expect(detail(main, 'Network Activity')).toHaveText('Enabled');
  await expect(detail(main, 'Client Version')).toHaveText(/^\d+$/);
  await noOverflow(page);

  await main.getByRole('tab', { name: 'Processes' }).click();
  await expect(main.getByRole('list', { name: 'Processes' }).getByRole('listitem').filter({ hasText: 'Connected' }).first()).toBeVisible();
  await noOverflow(page);

  await main.getByRole('tab', { name: 'Network' }).click();
  await expect(main.getByRole('heading', { name: /^Bitcoind Process \(PID \d+\)$/ })).toBeVisible();
  await main.getByRole('button', { name: 'Refresh' }).click();
  await expect(detail(main, 'Connected Peers')).toHaveText(/^\d+$/);
  await noOverflow(page);

  await main.getByRole('tab', { name: 'Peers' }).click();
  const peers = main.getByRole('list', { name: 'Peers' });
  const first = peers.getByRole('button').first();
  await expect(first).toBeVisible();
  await first.click();
  const peer = page.getByRole('region', { name: /^Peer \d+$/ });
  await expect(peer).toBeVisible();
  await expect(peer.getByText('Transport Protocol', { exact: true })).toBeVisible();
  await noOverflow(page);
  await peer.getByRole('button', { name: 'Close' }).click();
  await expect(peer).toBeHidden();

  await main.getByRole('tab', { name: 'Binaries' }).click();
  await main.getByRole('list', { name: 'Binary Hashes' }).getByRole('button', { name: /Bitcoin Core/ }).click();
  const binary = page.getByRole('region', { name: 'Bitcoin Core' });
  await expect(detail(binary, 'SHA256 Hash')).toHaveText(/^[0-9a-f]{64}$/);
  await expect(binary.getByRole('button', { name: 'Copy Hash' })).toBeVisible();
  await noOverflow(page);

  await main.getByRole('tab', { name: 'Console' }).click();
  await expect(page.getByRole('textbox', { name: 'Command' })).toBeVisible();
  await noOverflow(page);
});
