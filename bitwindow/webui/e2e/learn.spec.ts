import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';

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

/** No sideways scroll, and each control is inside the viewport. */
async function fits(page: Page, scope: string) {
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
  const outside = await page.evaluate(
    (s) =>
      Array.from(document.querySelectorAll(`${s} button, ${s} a`))
        .map((e) => e.getBoundingClientRect())
        .filter((r) => r.width > 0 && r.top < window.innerHeight && (r.left < -0.5 || r.right > window.innerWidth + 0.5))
        .length,
    scope,
  );
  expect(outside).toBe(0);
}

test('the learn page shows the articles and opens one', async ({ page, isMobile }) => {
  await signIn(page);
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'Learn' }).click();
  await expect(page).toHaveURL(/\/learn$/);
  await expect(page.getByRole('heading', { name: 'Getting Started' })).toBeVisible();
  const list = page.getByRole('list', { name: 'Getting Started' });
  await expect(list.getByRole('button')).toHaveCount(10);
  await expect(list.getByText(/^Read time: \d+m$/)).toHaveCount(10);
  const pictures = await page.locator('main img').evaluateAll((imgs) =>
    imgs.map((i) => (i as HTMLImageElement).complete && (i as HTMLImageElement).naturalWidth > 0),
  );
  expect(pictures.length).toBeGreaterThan(0);
  if (isMobile) {
    expect(pictures.every(Boolean)).toBe(true);
    await fits(page, 'main');
  } else {
    await expect(page.getByRole('button', { name: 'Scroll left' })).toHaveCount(0);
    await page.getByRole('button', { name: 'Scroll right' }).click();
    await expect(page.getByRole('button', { name: 'Scroll left' })).toBeVisible();
  }

  await list.getByRole('button', { name: /Creating a Sidechain/ }).click();
  const dialog = page.getByRole('dialog', { name: 'Getting Started' });
  await expect(dialog.getByRole('heading', { name: 'Creating a Sidechain', level: 1 })).toBeVisible();
  await expect(dialog.getByText('Paul Sztorc')).toBeVisible();
  const link = dialog.getByRole('link').first();
  await expect(link).toHaveAttribute('href', /^https?:\/\//);
  await expect(link).toHaveAttribute('target', '_blank');
  await fits(page, '[role=dialog]');
  await page.keyboard.press('Escape');
  await expect(dialog).toHaveCount(0);

  await list.getByRole('button', { name: /Test Your Knowledge/ }).click();
  await expect(dialog.locator('ol ol > li')).toHaveCount(3);
  await dialog.getByRole('button', { name: 'Close' }).click();
  await expect(dialog).toHaveCount(0);
});
