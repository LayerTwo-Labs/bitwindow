import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const walletPassword = () => env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet');

function mineBlock() {
  execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
}

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
}

async function openBitDrive(page: Page) {
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'BitDrive' }).click();
  await expect(page).toHaveURL(/\/bitdrive$/);
  await expect(page.getByRole('heading', { name: /^Store Data on .* Forever$/ })).toBeVisible();
}

async function pickFile(page: Page, name: string, content: Buffer) {
  const chooser = page.waitForEvent('filechooser');
  await page.getByRole('button', { name: 'Choose File' }).click();
  await (await chooser).setFiles({ name, mimeType: 'application/octet-stream', buffer: content });
}

async function store(page: Page) {
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: /^Store on / }).click();
  const status = page.getByRole('status').filter({ hasText: 'Transaction ID:' });
  await expect(status).toBeVisible({ timeout: 30_000 });
  return ((await status.textContent()) ?? '').replace(/^.*Transaction ID: /, '');
}

async function downloadAll(page: Page, phone: boolean) {
  if (phone) {
    await page.getByRole('button', { name: 'Download all' }).click();
  } else {
    await page.getByRole('button', { name: 'More actions' }).click();
    await page.getByRole('menuitem', { name: 'Download all' }).click();
  }
  const dialog = page.getByRole('dialog', { name: 'Download all' });
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Download all' }).click();
  await expect(dialog).toBeHidden({ timeout: 30_000 });
}

async function saveFile(page: Page, row: Locator): Promise<Buffer> {
  await row.click();
  const dialog = page.getByRole('dialog', { name: 'Save File' });
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  const download = page.waitForEvent('download');
  await dialog.getByRole('button', { name: 'Save File' }).click();
  const path = await (await download).path();
  await expect(dialog).toBeHidden();
  return readFileSync(path);
}

async function noSidewaysScroll(page: Page) {
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
}

test('text and a binary file go on chain and come back byte for byte', async ({ page }, info) => {
  test.setTimeout(180_000);
  const phone = info.project.name !== 'desktop';
  const tag = `${info.project.name.replace(/\W/g, '')}-${Date.now()}`;
  const text = `BitDrive text ${tag}`;
  const binary = Buffer.from([0, 255, 1, 254, ...Buffer.from(tag), 10, 13, 0]);

  await signIn(page);
  await openBitDrive(page);
  await noSidewaysScroll(page);
  await expect(page.getByRole('button', { name: /^Store on / })).toBeDisabled();

  await page.getByLabel('Text to store').fill(text);
  await page.getByLabel('Wallet password').fill(`${walletPassword()}-wrong`);
  await page.getByRole('button', { name: /^Store on / }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'wrong wallet password' })).toBeVisible();
  const textTxid = await store(page);
  await expect(page.getByLabel('Text to store')).toHaveValue('');

  await pickFile(page, 'big.bin', Buffer.alloc(1024 * 1024 + 1));
  await expect(page.getByText('File size must be less than 1MB')).toBeVisible();
  await pickFile(page, `${tag}.bin`, binary);
  await expect(page.getByText(`${tag}.bin`)).toBeVisible();
  await page.getByRole('button', { name: 'Advanced settings' }).click();
  await page.getByRole('button', { name: 'Raise fee rate' }).click();
  await expect(page.getByLabel('Fee rate (sat/vB)')).toHaveValue('2');
  await noSidewaysScroll(page);
  const fileTxid = await store(page);

  mineBlock();
  await page.getByRole('tab', { name: 'My Files' }).click();
  await page.getByRole('button', { name: 'Scan for new' }).click();
  await expect(page.getByText(/files downloaded, [1-9]\d* pending/)).toBeVisible({ timeout: 30_000 });
  await downloadAll(page, phone);
  await expect(page.getByText(/files downloaded$/)).toBeVisible();
  await noSidewaysScroll(page);

  const files = phone ? page.getByRole('list', { name: 'BitDrive files' }) : page.getByRole('table', { name: 'BitDrive files' });
  const row = (txid: string) => (phone ? files.getByRole('button') : files.getByRole('row')).filter({ hasText: txid });
  await expect(row(textTxid)).toContainText(`${textTxid}.txt`);
  await expect(row(fileTxid)).toBeVisible();

  expect((await saveFile(page, row(textTxid))).toString()).toBe(text);
  expect((await saveFile(page, row(fileTxid))).equals(binary)).toBe(true);
});
