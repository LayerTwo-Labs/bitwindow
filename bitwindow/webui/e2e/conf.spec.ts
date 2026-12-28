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

const phone = (page: Page) => (page.viewportSize()?.width ?? 1280) < 640;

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

async function openNetworkSettings(page: Page) {
  await openMenuItem(page, 'Settings');
  await page.getByRole('navigation', { name: 'Settings sections' }).getByRole('button', { name: 'Network', exact: true }).click();
}

/** Shows the file as text, or its difference to the saved file. */
async function show(page: Page, tab: 'File' | 'Diff') {
  await page.getByRole('tab', { name: tab }).click();
}

async function search(page: Page, text: string) {
  await page.getByRole('main').getByRole('button', { name: 'Search', exact: true }).click();
  await page.getByPlaceholder('Search config options').fill(text);
}

async function select(page: Page, option: string, value: string) {
  await page.getByRole('group', { name: option, exact: true }).getByRole('button').click();
  await page.getByRole('menuitem', { name: value, exact: true }).click();
}

const saved = (page: Page) => page.getByText('Saved', { exact: true });

function mempoolBytes(): number | null {
  const bcli = process.env.WEBUI_BCLI;
  if (!bcli) {
    return null;
  }
  return JSON.parse(execFileSync(bcli, ['getmempoolinfo'], { encoding: 'utf8' })).maxmempool;
}

test('bitcoin.conf opens from the settings', async ({ page }) => {
  await signIn(page);
  await openNetworkSettings(page);
  await page.getByRole('button', { name: 'Edit bitcoin.conf' }).click();
  await expect(page).toHaveURL(/\/settings\/conf\?file=bitcoin$/);
  await expect(page.getByRole('heading', { name: 'Conf File Configurator' })).toBeVisible();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/chain=regtest/);
  await expect(saved(page)).toBeVisible();
  await fits(page);
  await search(page, 'mempool');
  await expect(page.getByLabel('Max Mempool Size', { exact: true })).toBeVisible();
  await page.getByLabel('Max Mempool Size', { exact: true }).fill('2.5');
  await expect(page.getByText('Max Mempool Size takes a whole number')).toBeVisible();
  await show(page, 'Diff');
  await expect(page.getByRole('region', { name: 'Diff' })).toContainText('+ maxmempool=2.5');
  await show(page, 'File');
  await page.getByRole('button', { name: 'Apply' }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'takes a whole number' }).first()).toBeVisible();
  await expect(page.getByText('Apply Changes')).toHaveCount(0);
  await page.getByRole('button', { name: 'Reset', exact: true }).click();
  await expect(saved(page)).toBeVisible();
  await fits(page);
});

test('an applied bitcoin.conf change restarts Bitcoin Core with the new value', async ({ page }) => {
  test.skip(phone(page), 'one restart run is enough; the phone runs check the layout');
  test.setTimeout(240_000);
  await signIn(page);
  await page.goto('/settings/conf?file=bitcoin');
  const before = mempoolBytes();
  await page.getByLabel('Max Mempool Size', { exact: true }).fill('250');
  await page.getByRole('button', { name: 'Apply' }).click();
  await expect(page.getByText('Apply Changes')).toBeVisible();
  await page.getByRole('button', { name: 'Restart Now' }).click();
  await expect(page.getByText('Restart Complete')).toBeVisible({ timeout: 60_000 });
  if (before !== null) {
    await expect.poll(() => {
      try {
        return mempoolBytes();
      } catch {
        return null;
      }
    }, { timeout: 180_000, intervals: [3000] }).toBe(250_000_000);
  }
  await page.getByRole('button', { name: 'Continue' }).click();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/maxmempool=250/);
  await expect(page.getByLabel('Max Mempool Size', { exact: true })).toHaveValue('250');
  await page.getByLabel('Max Mempool Size', { exact: true }).fill('');
  await page.getByRole('button', { name: 'Apply' }).click();
  await page.getByRole('button', { name: 'Restart Now' }).click();
  await expect(page.getByText('Restart Complete')).toBeVisible({ timeout: 60_000 });
  if (before !== null) {
    await expect.poll(() => {
      try {
        return mempoolBytes();
      } catch {
        return null;
      }
    }, { timeout: 180_000, intervals: [3000] }).toBe(before);
  }
});

test('the enforcer conf hides the RPC password and saves a setting', async ({ page }) => {
  await signIn(page);
  await openNetworkSettings(page);
  await page.getByRole('button', { name: 'Edit Enforcer conf' }).click();
  await expect(page.getByRole('heading', { name: 'Enforcer Conf Configurator' })).toBeVisible();
  await expect(page.getByText(/^bip300301-enforcer /)).toBeVisible();
  await expect(page.getByText(/--node-rpc-pass=(?!\*\*\*\*)/)).toHaveCount(0);
  await expect(page.getByLabel('RPC Password')).toHaveCount(0);
  await select(page, 'Log Rotation', 'daily');
  await page.getByRole('button', { name: 'Save' }).click();
  await expect(saved(page)).toBeVisible();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/log-rotation=daily/);
  await fits(page);
  await page.reload();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/log-rotation=daily/);
  await select(page, 'Log Rotation', 'never');
  await page.getByRole('button', { name: 'Save' }).click();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/log-rotation=never/);
});

test('a sidechain conf saves a setting', async ({ page }) => {
  await signIn(page);
  await page.goto('/settings/conf?file=thunder');
  await expect(page.getByRole('heading', { name: /Thunder Conf Configurator/i })).toBeVisible();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/rpc-addr=/);
  await expect(page.getByText('regtest', { exact: true })).toBeVisible();
  await select(page, 'Log Level', 'INFO');
  await page.getByRole('button', { name: 'Save' }).click();
  await expect(saved(page)).toBeVisible();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/log-level=INFO/);
  await expect(page.getByText(/^thunder --/)).toBeVisible();
  await fits(page);
  await select(page, 'Log Level', 'DEBUG');
  await page.getByRole('button', { name: 'Save' }).click();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/log-level=DEBUG/);
});
