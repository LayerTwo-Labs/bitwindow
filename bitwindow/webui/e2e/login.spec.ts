import { readFileSync } from 'node:fs';
import { expect, test } from '@playwright/test';

function cookieToken(): string {
  const path = process.env.WEBUI_COOKIE;
  if (!path) {
    throw new Error('Set WEBUI_COOKIE to the .auth.cookie file of drivechaind');
  }
  return readFileSync(path, 'utf8').trim();
}

test('the page sends a strict CSP', async ({ request }) => {
  const res = await request.get('/login');
  expect(res.status()).toBe(200);
  const csp = res.headers()['content-security-policy'];
  expect(csp).toContain("script-src 'self' 'sha256-");
  expect(csp).toContain("connect-src 'self'");
  expect(csp).not.toContain('unsafe-inline');
  expect(res.headers()['access-control-allow-origin']).toBeUndefined();
});

test('a page without a token goes to the login', async ({ page }) => {
  await page.goto('/');
  await expect(page).toHaveURL(/\/login$/);
});

test('drivechaind refuses a wrong token', async ({ page }) => {
  await page.goto('/login');
  await page.getByLabel('Login token').fill('0'.repeat(64));
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('drivechaind refused the token.')).toBeVisible();
  await expect(page).toHaveURL(/\/login$/);
  expect(await page.evaluate(() => sessionStorage.length + localStorage.length)).toBe(0);
});

test('the cookie token signs in and shows the balance', async ({ page }) => {
  const token = cookieToken();
  const console: string[] = [];
  page.on('console', (msg) => console.push(msg.text()));
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page).toHaveURL(/\/$/);
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  await expect(page.getByText(/^\d+\.\d{4},\d{4} (ECX|BTC)$/).first()).toBeVisible();
  expect(await page.content()).not.toContain(token);
  expect(await page.evaluate(() => localStorage.length)).toBe(0);
  expect(console.join('\n')).not.toContain(token);
});
