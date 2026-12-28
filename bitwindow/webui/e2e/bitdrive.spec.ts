import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';
import { openMenuItem } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

function mineBlock() {
  execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
}

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
}

async function openBitDrive(page: Page) {
  await openMenuItem(page, 'BitDrive');
  await expect(page).toHaveURL(/\/bitdrive$/);
  await expect(page.getByRole('heading', { name: 'BitDrive', level: 1 })).toBeVisible();
  await expect(page.getByText('Loading files')).toHaveCount(0);
}

async function pickFile(page: Page, panel: Locator, name: string, content: Buffer) {
  const chooser = page.waitForEvent('filechooser');
  await panel.getByRole('button', { name: /^Choose File/ }).click();
  await (await chooser).setFiles({ name, mimeType: 'application/octet-stream', buffer: content });
}

async function store(panel: Locator) {
  await panel.getByRole('button', { name: /^Store on / }).click();
  await expect(panel.getByText(/^Content stored on .*!$/)).toBeVisible({ timeout: 30_000 });
}

async function saveFile(page: Page, row: Locator): Promise<Buffer> {
  const name = (await row.locator('button > div.text-left > div:first-child').textContent()) ?? '';
  await row.getByRole('button').click();
  const panel = page.getByRole('region', { name, exact: true });
  const download = page.waitForEvent('download');
  await panel.getByRole('button', { name: 'Save File' }).click();
  const path = await (await download).path();
  await panel.getByRole('button', { name: 'Close' }).click();
  return readFileSync(path);
}

async function noSidewaysScroll(page: Page) {
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
}

test('text and a binary file go on chain and come back byte for byte', async ({ page }, info) => {
  test.setTimeout(180_000);
  const tag = `${info.project.name.replace(/\W/g, '')}-${Date.now()}`;
  const text = `BitDrive text ${tag}`;
  const binary = Buffer.from([0, 255, 1, 254, ...Buffer.from(tag), 10, 13, 0]);

  await signIn(page);
  await openBitDrive(page);
  await noSidewaysScroll(page);
  const files = page.getByRole('list', { name: 'My Files' });
  const before = await files.getByRole('listitem').allTextContents();

  await page.getByRole('button', { name: 'Store', exact: true }).click();
  const panel = page.getByRole('region', { name: 'Store' });
  await expect(panel.getByRole('button', { name: /^Store on / })).toBeDisabled();

  await panel.getByPlaceholder('Write anything here...').fill(text);
  await store(panel);
  await expect(panel.getByPlaceholder('Write anything here...')).toHaveValue('');

  await panel.getByRole('tab', { name: 'File' }).click();
  await pickFile(page, panel, 'big.bin', Buffer.alloc(1024 * 1024 + 1));
  await expect(panel.getByText('File size must be less than 1MB')).toBeVisible();
  await pickFile(page, panel, `${tag}.bin`, binary);
  await expect(panel.getByText(`${tag}.bin`)).toBeVisible();
  await panel.getByRole('button', { name: 'Raise the Fee Rate' }).click();
  await expect(panel.getByLabel(/^Fee Rate \(/)).toHaveValue('2');
  await noSidewaysScroll(page);
  await store(panel);
  await panel.getByRole('button', { name: 'Close' }).click();

  mineBlock();
  await page.getByRole('button', { name: 'Scan', exact: true }).click();
  await expect(files.getByText(/^Not downloaded/).first()).toBeVisible({ timeout: 30_000 });
  await page.getByRole('button', { name: 'Download All', exact: true }).click();
  await expect(files.getByText(/^Not downloaded/)).toHaveCount(0, { timeout: 30_000 });
  await noSidewaysScroll(page);

  const rows = files.getByRole('listitem');
  await expect(rows).toHaveCount(before.length + 2);
  const added = [];
  for (const row of await rows.all()) {
    if (!before.includes((await row.textContent()) ?? '')) {
      added.push(await saveFile(page, row));
    }
  }
  expect(added).toHaveLength(2);
  expect(added.some((b) => b.toString() === text)).toBe(true);
  expect(added.some((b) => b.equals(binary))).toBe(true);
});
