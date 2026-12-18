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
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'Settings' }).click();
  await page.getByRole('navigation', { name: 'Settings sections' }).getByRole('button', { name: 'Network', exact: true }).click();
}

async function unlock(page: Page, password = walletPassword()) {
  await page.getByLabel('Wallet password').fill(password);
  await page.getByRole('button', { name: 'Continue' }).click();
}

/** Shows a panel: on a phone through its tab, on a desktop all panels show at once. */
async function panel(page: Page, tab: 'Changes' | 'Diff' | 'Options') {
  if (phone(page)) {
    await page.getByRole('tab', { name: tab }).click();
  }
}

function mempoolBytes(): number | null {
  const bcli = process.env.WEBUI_BCLI;
  if (!bcli) {
    return null;
  }
  return JSON.parse(execFileSync(bcli, ['getmempoolinfo'], { encoding: 'utf8' })).maxmempool;
}

test('bitcoin.conf opens from the settings only with the wallet password', async ({ page }) => {
  await signIn(page);
  await openNetworkSettings(page);
  await page.getByRole('button', { name: 'Edit bitcoin.conf' }).click();
  await expect(page).toHaveURL(/\/settings\/conf\?file=bitcoin$/);
  await expect(page.getByRole('heading', { name: 'Conf File Configurator' })).toBeVisible();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveCount(0);
  await unlock(page, 'wrong password');
  await expect(page.getByText('Incorrect password')).toBeVisible();
  await unlock(page);
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/chain=regtest/);
  await expect(page.getByText('• Saved')).toBeVisible();
  await fits(page);
  await panel(page, 'Options');
  await page.getByLabel('Search config options').fill('mempool');
  await expect(page.getByLabel('Max Mempool Size')).toBeVisible();
  await page.getByLabel('Max Mempool Size').fill('2.5');
  await expect(page.getByText('Max Mempool Size takes a whole number')).toBeVisible();
  await panel(page, 'Diff');
  await expect(page.getByRole('region', { name: 'Diff' })).toContainText('+ maxmempool=2.5');
  await page.getByRole('button', { name: 'Apply' }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'takes a whole number' }).first()).toBeVisible();
  await expect(page.getByText('Apply Changes')).toHaveCount(0);
  await page.getByRole('button', { name: 'Reset' }).click();
  await panel(page, 'Changes');
  await expect(page.getByText('• Saved')).toBeVisible();
  await fits(page);
});

test('an applied bitcoin.conf change restarts Bitcoin Core with the new value', async ({ page }) => {
  test.skip(phone(page), 'one restart run is enough; the phone runs check the layout');
  test.setTimeout(240_000);
  await signIn(page);
  await page.goto('/settings/conf?file=bitcoin');
  await unlock(page);
  const before = mempoolBytes();
  await page.getByLabel('Max Mempool Size').fill('250');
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
  await expect(page.getByLabel('Max Mempool Size')).toHaveValue('250');
  await page.getByLabel('Max Mempool Size').fill('');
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
  await unlock(page);
  await expect(page.getByRole('heading', { name: 'Enforcer Conf Configurator' })).toBeVisible();
  await expect(page.getByText(/^bip300301-enforcer /)).toBeVisible();
  await expect(page.getByText(/--node-rpc-pass=(?!\*\*\*\*)/)).toHaveCount(0);
  await panel(page, 'Options');
  await expect(page.getByLabel('RPC Password')).toHaveCount(0);
  await page.getByLabel('Log Rotation').selectOption('daily');
  await page.getByRole('button', { name: 'Save' }).click();
  await panel(page, 'Changes');
  await expect(page.getByText('• Saved')).toBeVisible();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/log-rotation=daily/);
  await fits(page);
  await page.reload();
  await unlock(page);
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/log-rotation=daily/);
  await panel(page, 'Options');
  await page.getByLabel('Log Rotation').selectOption('never');
  await page.getByRole('button', { name: 'Save' }).click();
  await panel(page, 'Changes');
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/log-rotation=never/);
});

test('a sidechain conf saves a setting', async ({ page }) => {
  await signIn(page);
  await page.goto('/settings/conf?file=thunder');
  await expect(page.getByRole('heading', { name: /Thunder Conf Configurator/i })).toBeVisible();
  await unlock(page);
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/rpc-addr=/);
  await panel(page, 'Options');
  await expect(page.getByText('regtest', { exact: true })).toBeVisible();
  await page.getByLabel('Log Level', { exact: true }).selectOption('INFO');
  await page.getByRole('button', { name: 'Save' }).click();
  await panel(page, 'Changes');
  await expect(page.getByText('• Saved')).toBeVisible();
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/log-level=INFO/);
  await expect(page.getByText(/^thunder --/)).toBeVisible();
  await fits(page);
  await panel(page, 'Options');
  await page.getByLabel('Log Level', { exact: true }).selectOption('DEBUG');
  await page.getByRole('button', { name: 'Save' }).click();
  await panel(page, 'Changes');
  await expect(page.getByLabel('Configuration', { exact: true })).toHaveValue(/log-level=DEBUG/);
});
