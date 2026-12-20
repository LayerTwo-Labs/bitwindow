import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { isPhone, noOverflow } from './shell';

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

test('the More network row opens a sheet that starts the network switch', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  await page.goto('/more');
  await page.getByRole('button', { name: /^Network/ }).click();
  const sheet = page.getByRole('dialog', { name: 'Network' });
  await expect(sheet.locator('button[aria-current=true]')).toHaveCount(1);
  await expect(sheet.locator('button[aria-current=true]')).toContainText('Regtest');
  await noOverflow(page);

  await sheet.locator('button[aria-current=true]').click();
  await expect(sheet).toHaveCount(0);
  await expect(page).toHaveURL(/\/more$/);

  await page.getByRole('button', { name: /^Network/ }).click();
  const other = sheet.locator('button:not([aria-current])').filter({ hasText: 'Signet' }).first();
  await other.click();
  await expect(sheet).toHaveCount(0);
  await expect(page).toHaveURL(/page=network&to=/);
  await expect(page.getByRole('heading', { name: 'Switch Bitcoin Network' })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Switch to / })).toBeEnabled();
  await expect(page.locator('input[type=password]')).toHaveCount(0);
  await noOverflow(page);
  await page.getByRole('button', { name: 'Cancel' }).click();
  await expect(page.getByRole('heading', { name: 'Switch Bitcoin Network' })).toHaveCount(0);
});
