import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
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

type Session = { drivechaind: string; bitwindowd: string; bitwindowdUrl: string };

async function signIn(page: Page): Promise<Session> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}'));
}

async function pickFile(page: Page, button: Locator, name: string, content: Buffer) {
  const chooser = page.waitForEvent('filechooser');
  await button.click();
  await (await chooser).setFiles({ name, mimeType: 'text/plain', buffer: content });
}

const sha256 = (content: Buffer) => createHash('sha256').update(content).digest('hex');

async function openTimestamps(page: Page) {
  await page.goto('/timestamps');
  await expect(page.getByRole('heading', { name: 'File Timestamps' })).toBeVisible();
}

test('a file gets a timestamp, confirms, and verifies', async ({ page }, info) => {
  test.setTimeout(120_000);
  const phone = info.project.name !== 'desktop';
  await signIn(page);
  await openTimestamps(page);

  const name = `stamp-${info.project.name.replace(/\W/g, '')}-${Date.now()}.txt`;
  const content = Buffer.from(`BitWindow timestamp ${name}\n`);
  const hash = sha256(content);

  await page.getByRole('button', { name: /^Timestamp (New|Your First) File$/ }).click();
  const create = page.getByRole('dialog', { name: 'Timestamp a File' });
  await expect(create.getByText('No file selected')).toBeVisible();
  await expect(create.getByRole('button', { name: 'Timestamp File' })).toBeDisabled();

  await pickFile(page, create.getByRole('button', { name: 'Choose File' }), 'big.bin', Buffer.alloc(1024 * 1024 + 1));
  await expect(create.getByText('File too large. Maximum size: 1MB')).toBeVisible();
  await expect(create.getByText('No file selected')).toBeVisible();

  await pickFile(page, create.getByRole('button', { name: 'Choose File' }), name, content);
  await expect(create.getByText(name)).toBeVisible();
  await expect(create.getByText(`Size: ${(content.length / 1024).toFixed(1)} KB`)).toBeVisible();

  await create.getByLabel('Wallet password').fill(`${walletPassword()}-wrong`);
  await create.getByRole('button', { name: 'Timestamp File' }).click();
  await expect(create.getByRole('alert')).toContainText('wrong wallet password');

  await create.getByLabel('Wallet password').fill(walletPassword());
  await create.getByRole('button', { name: 'Timestamp File' }).click();
  await expect(create).toBeHidden();

  const panel = page.getByRole('heading', { name: 'Timestamp Details' }).locator('xpath=../..');
  await expect(panel.getByText(name, { exact: true })).toBeVisible();
  await expect(panel.getByText(hash, { exact: true })).toBeVisible();
  await expect(panel.getByText('CONFIRMING', { exact: true })).toBeVisible();

  mineBlock();
  await expect(panel.getByText('CONFIRMED', { exact: true })).toBeVisible({ timeout: 30_000 });
  await expect(panel.getByText('Block Height', { exact: true })).toBeVisible();
  await panel.getByRole('button', { name: 'Close' }).click();

  if (phone) {
    await expect(page.getByRole('list', { name: 'File Timestamps' }).getByText(name, { exact: true })).toBeVisible();
  } else {
    const row = page.getByRole('table', { name: 'File Timestamps' }).getByRole('row').filter({ hasText: name });
    await expect(row).toContainText(`${hash.slice(0, 10)}...${hash.slice(-10)}`);
    await expect(row).toContainText(/Confirmed \(1\)/);
  }

  await page.getByRole('button', { name: 'Verify File' }).click();
  const verify = page.getByRole('dialog', { name: 'Verify a Timestamp' });
  await pickFile(page, verify.getByRole('button', { name: 'Choose File' }), name, content);
  await expect(verify.getByText(new RegExp(`^${name.replace(/\./g, '\\.')} was timestamped at `))).toBeVisible();
  await expect(verify.getByText('Block:', { exact: true })).toBeVisible();

  const changed = Buffer.concat([content, Buffer.from('changed\n')]);
  await pickFile(page, verify.getByRole('button', { name: 'Choose File' }), name, changed);
  await expect(verify.getByRole('alert')).toContainText('no timestamp found for this file');
  await expect(verify.getByText('Block:', { exact: true })).toBeHidden();
  await verify.getByRole('button', { name: 'Close' }).click();
  await expect(verify).toBeHidden();
});

test('a timestamp from the API shows in the list', async ({ page }) => {
  const session = await signIn(page);
  const name = `api-${Date.now()}.txt`;
  const content = Buffer.from(`made through the API ${name}\n`);
  const res = await page.request.post(`${session.bitwindowdUrl}/misc.v1.MiscService/TimestampFile`, {
    headers: {
      Authorization: `Bearer ${session.bitwindowd}`,
      'Content-Type': 'application/json',
      'X-Wallet-Password': Buffer.from(walletPassword()).toString('base64'),
    },
    data: { filename: name, fileData: content.toString('base64') },
  });
  expect(res.status(), await res.text()).toBe(200);
  expect((await res.json()).fileHash).toBe(sha256(content));

  await openTimestamps(page);
  await expect(page.getByText(name, { exact: true })).toBeVisible();
});

test('the gear menu opens a new timestamp', async ({ page }) => {
  await signIn(page);
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'Timestamp File(s)' }).click();
  await expect(page).toHaveURL(/\/timestamps$/);
  await expect(page.getByRole('dialog', { name: 'Timestamp a File' })).toBeVisible();
});
