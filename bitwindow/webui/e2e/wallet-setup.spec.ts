import { randomBytes } from 'node:crypto';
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

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

async function call<T>(page: Page, session: string, method: string, data: object, password?: string): Promise<T> {
  const headers: Record<string, string> = { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' };
  if (password) {
    headers['X-Wallet-Password'] = Buffer.from(password).toString('base64');
  }
  const res = await page.request.post(`/walletmanager.v1.WalletManagerService/${method}`, { headers, data });
  expect(res.status(), `${method}: ${await res.text()}`).toBe(200);
  return res.json();
}

async function pick(page: Page, item: string) {
  await page.getByRole('button', { name: 'Wallets' }).click();
  await page.getByRole('menuitem', { name: item }).click();
}

async function activeWallet(page: Page, session: string): Promise<string> {
  return (await call<{ activeWalletId: string }>(page, session, 'ListWallets', {})).activeWalletId;
}

async function createAndSwitchBack(page: Page, session: string, before: string) {
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Create Wallet' }).click();
  await expect(page).toHaveURL(/\/$/);
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  expect(await activeWallet(page, session)).not.toBe(before);
  await call(page, session, 'SwitchWallet', { walletId: before }, walletPassword());
}

test('the wallet password changes, locks and unlocks the wallet', async ({ page }) => {
  const session = await signIn(page);
  const next = `e2e-${randomBytes(4).toString('hex')}`;
  let current = walletPassword();
  let locked = false;
  try {
    await pick(page, 'Change Password');
    let dialog = page.getByRole('dialog', { name: 'Change Encryption Password' });
    await dialog.getByLabel('Current Encryption Password').fill('wrong password');
    await dialog.getByLabel('New Encryption Password', { exact: true }).fill(next);
    await dialog.getByLabel('Confirm New Encryption Password').fill(next);
    await dialog.getByRole('button', { name: 'Change Password' }).click();
    await expect(dialog.getByText('Incorrect current password')).toBeVisible();
    await dialog.getByLabel('Current Encryption Password').fill(current);
    await dialog.getByRole('button', { name: 'Change Password' }).click();
    await expect(dialog).toBeHidden();
    current = next;

    await pick(page, 'Lock Wallet');
    dialog = page.getByRole('dialog', { name: 'Lock Wallet' });
    await dialog.getByLabel('Wallet password').fill(current);
    await dialog.getByRole('button', { name: 'Lock' }).click();
    await expect(page.getByText('Decrypt Your Wallet')).toBeVisible();
    locked = true;

    await page.getByLabel('Password', { exact: true }).fill('wrong password');
    await page.getByRole('button', { name: 'Decrypt Wallet' }).click();
    await expect(page.getByText('Incorrect password. Please try again.')).toBeVisible();
    await page.getByLabel('Password', { exact: true }).fill(current);
    await page.getByRole('button', { name: 'Decrypt Wallet' }).click();
    await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
    locked = false;
  } finally {
    if (locked) {
      await call(page, session, 'UnlockWallet', { password: current }, current);
    }
    if (current !== walletPassword()) {
      await call(page, session, 'ChangePassword', { oldPassword: current, newPassword: walletPassword() }, current);
    }
  }
});

test('a pasted seed phrase makes a new wallet', async ({ page }) => {
  const session = await signIn(page);
  const before = await activeWallet(page, session);
  const { mnemonic } = await call<{ mnemonic: string }>(page, session, 'PreviewWalletFromEntropy', {
    entropy: randomBytes(16).toString('hex'),
  });

  await pick(page, 'Paste seed phrase');
  await page.getByLabel('Word 1', { exact: true }).fill(mnemonic);
  await expect(page.getByText('Valid checksum')).toBeVisible();
  await createAndSwitchBack(page, session, before);
});

test('a generated wallet asks for its words again', async ({ page }) => {
  const session = await signIn(page);
  const before = await activeWallet(page, session);

  await pick(page, 'Generate wallet');
  await page.getByRole('button', { name: 'Generate Random' }).click();
  await expect(page.getByText('Valid checksum')).toBeVisible();
  const words = await page.getByTestId('mnemonic-word').allTextContents();
  expect(words).toHaveLength(12);
  await page.getByRole('button', { name: 'Continue' }).click();

  await page.getByLabel('Word 1', { exact: true }).fill([...words.slice(0, 11), words[11] === 'zoo' ? 'zone' : 'zoo'].join(' '));
  await expect(page.getByRole('button', { name: 'Create Wallet' })).toBeDisabled();
  await page.getByLabel('Word 12', { exact: true }).fill(words[11]);
  await createAndSwitchBack(page, session, before);
});
