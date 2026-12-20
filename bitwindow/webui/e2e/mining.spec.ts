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

async function call<T>(page: Page, session: string, path: string, data: object): Promise<T> {
  const res = await page.request.post(`/${path}`, {
    headers: { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' },
    data,
  });
  expect(res.status(), `${path}: ${await res.text()}`).toBe(200);
  return res.json();
}

const wallet = (method: string) => `walletmanager.v1.WalletManagerService/${method}`;

async function tipHeight(page: Page, session: string): Promise<number> {
  const sync = await call<{ mainchain?: { blocks?: number } }>(
    page,
    session,
    'orchestrator.v1.OrchestratorService/GetSyncStatus',
    {},
  );
  return sync.mainchain?.blocks ?? 0;
}

/** The address of the Receive page. */
async function receiveAddress(page: Page, session: string): Promise<string> {
  const list = await call<{ activeWalletId: string; wallets: { id: string; receiveAddressTypes?: string[] }[] }>(
    page,
    session,
    wallet('ListWallets'),
    {},
  );
  const type = list.wallets.find((w) => w.id === list.activeWalletId)?.receiveAddressTypes?.[0];
  return (await call<{ address: string }>(page, session, wallet('GetNewAddress'), type ? { addressType: type } : {}))
    .address;
}

/** The addresses that the coinbase of a block pays. */
async function coinbaseAddresses(page: Page, session: string, height: number): Promise<string[]> {
  const block = await call<{ hash: string; txids: string[] }>(
    page,
    session,
    'bitcoin.bitcoind.v1alpha.BitcoinService/GetBlock',
    { height },
  );
  const tx = await call<{ outputs: { address?: string }[] }>(page, session, wallet('DecodeTransaction'), {
    input: block.txids[0],
    blockHash: block.hash,
  });
  return tx.outputs.flatMap((o) => (o.address ? [o.address] : []));
}

async function noOverflow(page: Page) {
  const scroll = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(scroll).toBe(0);
}

test('Find next block needs the wallet password and pays the receive address', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/mining');
  const before = await tipHeight(page, session);
  const payout = await receiveAddress(page, session);

  const find = page.getByRole('main').getByRole('button', { name: 'Find next block' });
  await expect(find).toBeEnabled({ timeout: 30_000 });
  await find.click();
  const dialog = page.getByRole('dialog', { name: 'Find next block' });
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Find next block' }).click();
  await expect(dialog.getByText('Could not mine a block: wrong wallet password')).toBeVisible();
  expect(await tipHeight(page, session)).toBe(before);

  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Find next block' }).click();
  await expect(dialog).toBeHidden({ timeout: 30_000 });
  await expect(page.getByText('Blocks found').locator('xpath=../..')).toHaveText('Blocks found1');
  await expect.poll(() => tipHeight(page, session)).toBe(before + 1);
  expect(await coinbaseAddresses(page, session, before + 1)).toContain(payout);
  await noOverflow(page);
});

test('New Block in the status bar mines one block', async ({ page }) => {
  const session = await signIn(page);
  const before = await tipHeight(page, session);
  const button = page.getByRole('contentinfo').getByRole('button', { name: 'New Block' });
  await expect(button).toBeEnabled({ timeout: 30_000 });
  await button.click();
  const dialog = page.getByRole('dialog', { name: 'Find next block' });
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Find next block' }).click();
  await expect(dialog).toBeHidden({ timeout: 30_000 });
  await expect.poll(() => tipHeight(page, session)).toBe(before + 1);
});

test('auto-mine finds a block on each tick until it stops', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/mining');
  await expect(page.getByRole('main').getByRole('button', { name: 'Find next block' })).toBeEnabled({
    timeout: 30_000,
  });
  await page.getByLabel('Seconds between blocks').fill('2');
  await page.getByLabel('Seconds between blocks').press('Enter');
  const box = page.getByRole('checkbox', { name: 'Automatically find a new block every' });
  await box.click();

  const dialog = page.getByRole('dialog', { name: 'Automatically find a new block every 2 seconds' });
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Start' }).click();
  await expect(dialog.getByText('Could not start mining: wrong wallet password')).toBeVisible();
  await expect(box).not.toBeChecked();

  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Start' }).click();
  await expect(dialog).toBeHidden();
  await expect(box).toBeChecked();
  const start = await tipHeight(page, session);
  await expect.poll(() => tipHeight(page, session), { timeout: 20_000 }).toBeGreaterThanOrEqual(start + 2);

  await box.click();
  await expect(box).not.toBeChecked();
  await page.waitForTimeout(3000);
  const stopped = await tipHeight(page, session);
  await page.waitForTimeout(5000);
  expect(await tipHeight(page, session)).toBe(stopped);
});

test('the Pools tab lists who mined the recent blocks', async ({ page }) => {
  await signIn(page);
  await page.goto('/pools');
  await expect(page.getByText(/^Who mined the last \d+ blocks?, read from each coinbase\./)).toBeVisible({
    timeout: 30_000,
  });
  await expect(page.getByText('Network hashrate')).toBeVisible();
  const rows = page.getByRole('table', { name: 'Pools' }).getByRole('row');
  await expect(rows.nth(1)).toBeVisible();
  await page.getByRole('radio', { name: '7 d' }).click();
  await expect(page.getByRole('radio', { name: '7 d' })).toHaveAttribute('aria-checked', 'true');
  await rows.nth(1).click();
  await expect(page.getByText('Details', { exact: true })).toBeVisible();
  await noOverflow(page);
});
