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

async function noPageOverflow(page: Page) {
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(overflow).toBeLessThanOrEqual(0);
}

const output = (page: Page) => page.getByRole('log', { name: 'Console output' });

async function run(page: Page, line: string) {
  const field = page.getByRole('textbox', { name: 'Command' });
  await field.fill(line);
  await field.press('Enter');
  await expect(field).toHaveValue('');
}

test('the console runs Core commands behind the wallet password', async ({ page }) => {
  await signIn(page);
  await page.goto('/console');
  const password = page.getByLabel('Wallet password');

  await password.fill('wrong-password');
  await run(page, 'getblockchaininfo');
  await expect(output(page).getByText('Error: wrong wallet password')).toBeVisible();

  await password.fill(walletPassword());
  await run(page, 'getblockchaininfo');
  await expect(output(page).getByText(/"chain": "regtest"/)).toBeVisible();

  await run(page, '-rpcwallet=miner getnewaddress "" bech32');
  await expect(output(page).getByText(/^bcrt1q[0-9a-z]+$/)).toBeVisible();

  await run(page, 'getblockhash 1');
  await expect(output(page).getByText(/^[0-9a-f]{64}$/)).toBeVisible();

  await run(page, 'notacommand');
  await expect(output(page).getByText(/^Error: .*Method not found/)).toBeVisible();

  const field = page.getByRole('textbox', { name: 'Command' });
  await field.press('ArrowUp');
  await expect(field).toHaveValue('notacommand');
  await field.press('ArrowUp');
  await expect(field).toHaveValue('getblockhash 1');
  await field.fill('');

  await field.fill('getblockch');
  const suggestions = page.getByRole('listbox', { name: 'Command suggestions' });
  await expect(suggestions.getByRole('option', { name: /getblockchaininfo/ })).toBeVisible();
  await suggestions.getByRole('option', { name: /getblockchaininfo/ }).click();
  await expect(field).toHaveValue('getblockchaininfo ');

  await expect(field).toBeInViewport();
  await noPageOverflow(page);
});

test('each log streams new lines live', async ({ page }) => {
  await signIn(page);
  await page.goto('/logs');
  await page.getByLabel('Wallet password').fill('wrong-password');
  await page.getByRole('button', { name: 'Show logs' }).click();
  await expect(page.getByText('wrong wallet password')).toBeVisible();
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Show logs' }).click();

  const bitwindowFile = page.getByRole('log', { name: 'Bitwindow Logs file' });
  await expect(bitwindowFile.getByText(/\S/).first()).toBeVisible();

  await page.getByLabel('Log', { exact: true }).selectOption('bitcoind');
  const coreFile = page.getByRole('log', { name: /Logs file$/ });
  await expect(coreFile.getByText(/UpdateTip/).first()).toBeVisible();
  const rows = await coreFile.locator(':scope > div').count();
  expect(rows).toBeLessThanOrEqual(1000);
  const before = await coreFile.getByText(/UpdateTip/).count();
  mineBlock();
  await expect.poll(() => coreFile.getByText(/UpdateTip/).count(), { timeout: 15_000 }).not.toBe(before);
  await noPageOverflow(page);

  const started = Date.now();
  await page.getByRole('tab', { name: 'Process Output' }).click();
  const coreProcess = page.getByRole('log', { name: /process output$/ });
  await expect(coreProcess.locator(':scope > div').first()).toBeVisible();
  expect(Date.now() - started).toBeLessThan(5_000);
  await noPageOverflow(page);

  await page.getByLabel('Log', { exact: true }).selectOption('enforcer');
  await page.getByRole('tab', { name: 'File Logs' }).click();
  await expect(page.getByRole('log', { name: /Logs file$/ }).locator(':scope > div').first()).toBeVisible();

  await page.getByLabel('Log', { exact: true }).selectOption('thunder');
  await expect(page.getByRole('heading', { name: 'Thunder Logs' })).toBeVisible();
  await expect(page.getByRole('log', { name: 'Thunder Logs file' })).toBeVisible();
  await page.getByRole('tab', { name: 'Process Output' }).click();
  await expect(page.getByRole('log', { name: 'Thunder Logs process output' }).locator(':scope > div').first()).toBeVisible();
  await noPageOverflow(page);
});
