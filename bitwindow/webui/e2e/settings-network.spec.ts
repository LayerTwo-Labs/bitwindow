import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { noOverflow, openMenuItem } from './shell';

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

test('the Settings network section marks the network and starts a switch that cancels', async ({ page }) => {
  await signIn(page);
  await openMenuItem(page, 'Settings');
  await page.getByRole('navigation', { name: 'Settings sections' }).getByRole('button', { name: 'Network', exact: true }).click();
  const section = page.getByRole('region', { name: 'Bitcoin Network' });
  const select = section.getByRole('button', { name: 'Network' });
  await expect(select).toHaveText('Regtest');
  await select.click();
  await expect(page.getByRole('menuitem', { name: 'Regtest' }).locator('span.rounded-full')).toHaveCount(1);
  await expect(page.getByRole('menuitem', { name: 'Signet' }).locator('span.rounded-full')).toHaveCount(0);
  await noOverflow(page);

  await page.getByRole('menuitem', { name: 'Signet' }).click();
  await expect(page.getByRole('heading', { name: 'Switch Bitcoin Network' })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Switch to / })).toBeEnabled();
  await expect(page.locator('input[type=password]')).toHaveCount(0);
  await noOverflow(page);
  await page.getByRole('button', { name: 'Cancel' }).click();
  await expect(page.getByRole('heading', { name: 'Switch Bitcoin Network' })).toHaveCount(0);
  await expect(select).toHaveText('Regtest');
});
