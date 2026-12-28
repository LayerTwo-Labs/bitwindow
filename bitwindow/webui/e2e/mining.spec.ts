import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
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

test('Find next block pays the receive address', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/mining');
  const before = await tipHeight(page, session);
  const payout = await receiveAddress(page, session);

  const find = page.getByRole('main').getByRole('button', { name: 'Find Next Block' });
  await expect(find).toBeEnabled({ timeout: 30_000 });
  const found = page.getByText('Blocks Found', { exact: true }).locator('xpath=..');
  const start = Number((await found.textContent())?.replace(/\D/g, '') ?? '0');
  await find.click();
  await expect(found).toHaveText(`${start + 1}Blocks Found`, { timeout: 30_000 });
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
  await expect.poll(() => tipHeight(page, session)).toBe(before + 1);
});

test('auto-mine finds a block on each tick until it stops', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/mining');
  await expect(page.getByRole('main').getByRole('button', { name: 'Find Next Block' })).toBeEnabled({
    timeout: 30_000,
  });
  await page.getByRole('main').getByRole('button', { name: /Find a Block Automatically/ }).click();
  const panel = page.getByRole('region', { name: 'Automatic Blocks' });
  await panel.getByLabel('Seconds Between Two Blocks').fill('2');
  await panel.getByLabel('Seconds Between Two Blocks').press('Enter');
  const box = panel.getByRole('switch', { name: 'Find a Block Automatically' });
  await box.click();
  await expect(box).toHaveAttribute('aria-checked', 'true');
  const start = await tipHeight(page, session);
  await expect.poll(() => tipHeight(page, session), { timeout: 20_000 }).toBeGreaterThanOrEqual(start + 2);

  await box.click();
  await expect(box).toHaveAttribute('aria-checked', 'false');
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
  const rows = page.getByRole('list', { name: 'Pools on the Network' }).getByRole('listitem');
  await expect(rows.first()).toBeVisible();
  const week = page.getByRole('tab', { name: '7 d' });
  await week.click();
  await expect(week).toHaveAttribute('aria-selected', 'true');
  await rows.first().getByRole('button').click();
  await expect(page.getByText('Empty Blocks', { exact: true })).toBeVisible();
  await noOverflow(page);
});
