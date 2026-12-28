import { execFileSync } from 'node:child_process';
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

const mine = () => execFileSync(env('WEBUI_MINE', 'a command that mines one block'));

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}').drivechaind);
}

async function newAddress(page: Page, token: string): Promise<string> {
  const res = await page.request.post('/walletmanager.v1.WalletManagerService/GetNewAddress', {
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    data: {},
  });
  return ((await res.json()) as { address: string }).address;
}

const bell = (page: Page) => page.getByRole('button', { name: 'Notifications' });
const panel = (page: Page) => page.getByRole('dialog').filter({ hasText: 'Notifications' });

async function openPanel(page: Page) {
  if (!(await panel(page).isVisible())) {
    await bell(page).click();
  }
  await expect(panel(page)).toBeVisible();
}

async function closePanel(page: Page) {
  await page.keyboard.press('Escape');
  await expect(panel(page)).toHaveCount(0);
}

async function clearAll(page: Page) {
  await openPanel(page);
  const clear = panel(page).getByRole('button', { name: 'Clear all' });
  if (await clear.isVisible()) {
    await clear.click();
  }
  await expect(panel(page).getByText('No notifications')).toBeVisible();
}

async function inViewport(page: Page) {
  const box = await panel(page).boundingBox();
  const width = page.viewportSize()?.width ?? 0;
  expect(box).not.toBeNull();
  expect(box?.x ?? -1).toBeGreaterThanOrEqual(0);
  expect((box?.x ?? 0) + (box?.width ?? 0)).toBeLessThanOrEqual(width + 1);
}

test('the bell opens an empty panel, and Escape closes it', async ({ page }) => {
  await signIn(page);
  await clearAll(page);
  await expect(panel(page).getByRole('button', { name: 'Clear all' })).toHaveCount(0);
  await inViewport(page);
  await closePanel(page);
});

test('a send shows a toast and a bell entry, and the stream adds the server events', async ({ page }) => {
  test.setTimeout(150_000);
  const token = await signIn(page);
  await clearAll(page);
  await closePanel(page);

  await page.goto('/send');
  await page.getByRole('region', { name: 'Send' }).getByLabel('To', { exact: true }).fill(await newAddress(page, token));
  await page.getByRole('region', { name: 'Send' }).getByLabel('Amount', { exact: true }).fill('0.0001');
  const create = page.getByRole('region', { name: 'Send' }).getByRole('button', { name: 'Send', exact: true });
  await expect(create).toBeEnabled({ timeout: 30_000 });
  await create.click();

  const toast = page.getByRole('status').filter({ hasText: /Transaction sent/ });
  await expect(toast).toBeVisible({ timeout: 30_000 });
  const toastLink = toast.getByRole('link', { name: 'View transaction' });
  expect(await toastLink.getAttribute('href')).toMatch(/^https:\/\/[a-z0-9.-]+\/tx\/[0-9a-f]{64}$/);
  await expect(toast).toHaveCount(0, { timeout: 10_000 });
  if (isPhone(page)) {
    await page.getByRole('button', { name: 'Done', exact: true }).click();
  }

  await openPanel(page);
  const sent = panel(page).getByRole('listitem').filter({ hasText: /Transaction sent/ });
  await expect(sent).toContainText('just now');
  expect(await sent.getByRole('link', { name: 'View transaction' }).getAttribute('target')).toBe('_blank');
  await inViewport(page);
  await closePanel(page);

  await openPanel(page);
  await expect(panel(page).getByRole('listitem').filter({ hasText: /Transaction (Sent|Received)/ }).first()).toBeVisible({
    timeout: 60_000,
  });
  await closePanel(page);
  mine();
  await expect(page.getByRole('status').filter({ hasText: 'Transaction Confirmed' }).first()).toBeVisible({ timeout: 60_000 });
  await openPanel(page);
  await expect(panel(page).getByRole('listitem').filter({ hasText: 'Transaction Confirmed' }).first()).toBeVisible();
});

test('the history stays over a reload, and Dismiss and Clear all remove it', async ({ page }) => {
  await signIn(page);
  await clearAll(page);
  await page.evaluate(() =>
    localStorage.setItem(
      'bitwindow.notifications',
      JSON.stringify([
        { id: 'e2e-a', title: 'E2E first', content: 'one', kind: 'info', timestamp: Date.now() - 120_000, links: [] },
        { id: 'e2e-b', title: 'E2E second', content: 'two', kind: 'success', timestamp: Date.now() - 60_000, links: [] },
      ]),
    ),
  );
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  await openPanel(page);
  const first = panel(page).getByRole('listitem').filter({ hasText: 'E2E first' });
  await expect(first).toContainText('2m ago');
  await first.getByRole('button', { name: 'Dismiss' }).click();
  await expect(first).toHaveCount(0);
  await expect(panel(page).getByText('E2E second')).toBeVisible();
  await panel(page).getByRole('button', { name: 'Clear all' }).click();
  await expect(panel(page).getByText('No notifications')).toBeVisible();
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  await openPanel(page);
  await expect(panel(page).getByText('No notifications')).toBeVisible();
});
