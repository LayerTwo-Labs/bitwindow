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

/** Opens a settings section from the gear menu, through the section list on a phone. */
async function openSection(page: Page, label: string) {
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'Settings' }).click();
  await expect(page).toHaveURL(/\/settings/);
  const nav = page.getByRole('navigation', { name: 'Settings sections' });
  await nav.getByRole('button', { name: label, exact: true }).click();
  if (phone(page)) {
    await expect(page.getByRole('main').getByRole('button', { name: label, exact: true })).toBeVisible();
    return;
  }
  await expect(nav.getByRole('button', { name: label, exact: true })).toHaveAttribute('aria-current', 'page');
}

test('the node mode section shows full mode', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Node mode');
  await expect(page.getByRole('switch', { name: 'Full mode' })).toHaveAttribute('aria-checked', 'true');
});

test('a network switch needs the wallet password', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Network');
  const select = page.getByRole('combobox', { name: 'Network' });
  await expect(select).toHaveValue('regtest');
  await select.selectOption('signet');
  await expect(page.getByText('Switch Bitcoin Network')).toBeVisible();
  await page.getByLabel('Wallet password').fill('wrong password');
  await page.getByRole('button', { name: /^Switch to / }).click();
  await expect(page.getByText('Incorrect password')).toBeVisible();
  await page.getByRole('button', { name: 'Cancel' }).click();
  await expect(select).toHaveValue('regtest');
});

test('the theme changes and stays after a reload', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Appearance');
  await page.getByRole('button', { name: 'System theme' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await page.reload();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await page.getByRole('button', { name: 'Dark theme' }).click();
  await page.getByRole('button', { name: 'Light theme' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'system');
});

test('a wallet rename needs the wallet password', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Wallet');
  await page.getByRole('button', { name: 'Edit Regtest Wallet' }).click();
  const dialog = page.getByRole('dialog', { name: 'Edit wallet' });
  await dialog.getByLabel('Wallet name').fill('Web Wallet');
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog.getByText('Incorrect password')).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toBeHidden();
  await page.getByRole('button', { name: 'Edit Web Wallet' }).click();
  await dialog.getByLabel('Wallet name').fill('Regtest Wallet');
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(page.getByRole('button', { name: 'Edit Regtest Wallet' })).toBeVisible();
});

test('a reset lists the files and needs the wallet password', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Reset');
  await page.getByRole('checkbox', { name: 'Log files' }).click();
  await page.getByRole('button', { name: 'Reset Selected' }).click();
  await expect(page.getByText('Confirm Deletion')).toBeVisible();
  await expect(page.getByText(/^The following \d+ items will be deleted:$/)).toBeVisible();
  await page.getByLabel('Wallet password').fill('wrong password');
  await page.getByRole('button', { name: /^Delete \d+ items$/ }).click();
  await expect(page.getByText('Incorrect password')).toBeVisible();
  await page.getByRole('button', { name: 'Cancel' }).click();
  await expect(page.getByRole('button', { name: 'Reset Selected' })).toBeVisible();
});

test('the soft forks card opens the soft forks settings', async ({ page }) => {
  await signIn(page);
  await page.getByRole('link', { name: 'Overview' }).first().click();
  await page.getByRole('button', { name: 'Manage' }).click();
  await expect(page).toHaveURL(/\/settings\?section=soft-forks$/);
  await expect(page.getByText('BIP300301').first()).toBeVisible();
});

test('the homepage edit removes a widget and stays after a reload', async ({ page }) => {
  await signIn(page);
  await page.getByRole('link', { name: 'Overview' }).first().click();
  await expect(page.getByRole('heading', { name: 'Soft forks' })).toBeVisible();
  await page.getByRole('button', { name: 'Edit homepage' }).click();
  await page.getByRole('button', { name: 'Remove Soft forks' }).click();
  await page.getByRole('button', { name: 'Done' }).click();
  await expect(page.getByRole('heading', { name: 'Soft forks' })).toBeHidden();
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Latest Chain Activity' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Soft forks' })).toBeHidden();

  await page.getByRole('button', { name: 'Edit homepage' }).click();
  await page.getByRole('button', { name: 'Add Widget' }).click();
  await page.getByRole('dialog', { name: 'Add Widget' }).getByRole('button', { name: 'Soft forks' }).click();
  await page.getByRole('dialog', { name: 'Soft forks' }).getByRole('button', { name: 'Add' }).click();
  await page.getByRole('button', { name: 'Done' }).click();
  await expect(page.getByRole('heading', { name: 'Soft forks' })).toBeVisible();
});
