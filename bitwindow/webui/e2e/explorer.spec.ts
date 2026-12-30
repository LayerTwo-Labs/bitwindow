import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { groupThousands } from '../src/lib/format';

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

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

type NodeBlock = { hash: string; height: number; txids: string[]; merkleRoot: string };

async function nodeBlock(page: Page, session: string, height: number): Promise<NodeBlock> {
  const res = await page.request.post('/bitcoin.bitcoind.v1alpha.BitcoinService/GetBlock', {
    headers: { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' },
    data: { height },
  });
  expect(res.status(), await res.text()).toBe(200);
  return res.json();
}

const blockRows = (page: Page) => page.getByRole('list', { name: 'Blocks' }).getByRole('listitem');

async function tipHeight(page: Page): Promise<number> {
  await expect(blockRows(page).first()).toBeVisible();
  const name = await blockRows(page).first().getByRole('button').getAttribute('aria-label');
  return Number(name?.replace('Block ', ''));
}

async function search(page: Page, query: string) {
  const field = page.getByPlaceholder('Enter a block height or hash');
  if (!(await field.isVisible())) {
    await page.getByRole('main').getByRole('button', { name: 'Search', exact: true }).click();
  }
  await field.fill(query);
  await field.press('Enter');
}

const panel = (page: Page, height: number) => page.getByRole('region', { name: `Block ${groupThousands(height)}` });

test('a block opens with its transactions and Merkle tree', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/explorer');
  const tip = await nodeBlock(page, session, await tipHeight(page));

  await blockRows(page).first().getByRole('button').click();
  await expect(panel(page, tip.height).getByTitle(tip.hash, { exact: true })).toBeVisible();
  await expect(panel(page, tip.height).getByTitle(tip.merkleRoot, { exact: true })).toBeVisible();

  await panel(page, tip.height).getByRole('button', { name: new RegExp(tip.txids[0].slice(0, 4)) }).first().click();
  const tx = page.getByRole('dialog', { name: 'Transaction' });
  await expect(tx.getByText(tip.txids[0], { exact: true }).first()).toBeVisible();
  await expect(tx.getByText('Transaction (by id)')).toBeVisible();
  await tx.getByRole('tab', { name: 'Bytes' }).click();
  await expect(tx.getByText('Byte-level view')).toBeVisible();
  await tx.getByRole('button', { name: 'Close' }).click();

  await panel(page, tip.height).getByRole('button', { name: /View Merkle Tree/ }).click();
  const merkle = page.getByRole('heading', { name: 'Merkle Tree', level: 1 });
  await expect(merkle).toBeVisible();
  await expect(page.getByText('Merkle root matches block header', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Back' }).click();
  await expect(merkle).toBeHidden();
  await expect(panel(page, tip.height)).toBeVisible();
});

test('the search finds a block by height and by hash', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/explorer');
  await tipHeight(page);
  const first = await nodeBlock(page, session, 1);

  await search(page, '1');
  await expect(panel(page, 1).getByTitle(first.hash, { exact: true })).toBeVisible();
  await panel(page, 1).getByRole('button', { name: 'Close' }).click();

  await search(page, first.hash);
  await expect(panel(page, 1).getByTitle(first.hash, { exact: true })).toBeVisible();
  await panel(page, 1).getByRole('button', { name: 'Close' }).click();

  await search(page, '99999999');
  await expect(page.getByText('No block at height 99999999.')).toBeVisible();
});

test('a txid loads in the transaction dialog', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/explorer');
  const tip = await nodeBlock(page, session, await tipHeight(page));

  await page.getByRole('button', { name: 'Filter' }).click();
  await page.getByRole('menuitem', { name: 'Load Transaction' }).click();
  const dialog = page.getByRole('dialog', { name: 'Load Transaction' });
  await dialog.getByLabel('txid / transaction hex / base64 PSBT').fill(tip.txids[0]);
  await dialog.getByRole('button', { name: 'Decode' }).click();
  await expect(dialog.getByText('Transaction (by id)')).toBeVisible();
  await expect(dialog.getByText(tip.txids[0]).first()).toBeVisible();
});

test('a new block reaches the explorer and the homepage widgets', async ({ page }) => {
  await signIn(page);
  await page.evaluate(() =>
    localStorage.setItem(
      'bitwindow.homepage',
      JSON.stringify({
        widgets: [{ widgetId: 'mempool' }, { widgetId: 'latest_blocks', size: 'half' }, { widgetId: 'latest_transactions', size: 'half' }],
        lastModified: new Date().toISOString(),
      }),
    ),
  );
  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Mempool' })).toBeVisible();
  await expect(page.getByText('Fee Estimates')).toBeVisible();
  const latest = page.getByRole('table', { name: 'Latest Blocks' });
  await expect(latest.getByRole('row').nth(1)).toBeVisible();

  await page.goto('/explorer');
  const before = await tipHeight(page);
  mineBlock();
  await expect.poll(() => tipHeight(page), { timeout: 30_000 }).toBe(before + 1);

  await page.goto('/');
  await latest.getByRole('row').nth(1).click();
  await expect(page).toHaveURL(/\/explorer\?block=[0-9a-f]{64}$/);
  await expect(panel(page, before + 1)).toBeVisible();
});

test('the censorship watcher stops and starts at once', async ({ page }) => {
  await signIn(page);
  await page.goto('/censorship');
  await expect(page.getByRole('heading', { name: 'Transaction Censorship' })).toBeVisible();
  await expect(page.getByText(/^(Watching at height \d+|Not watching)/)).toBeVisible();
  const toggle = page.getByRole('main').getByRole('button', { name: /^(Start|Stop)( Watching)?$/ });
  const startLabel = (await toggle.textContent()) ?? '';
  const other = startLabel.startsWith('Start') ? startLabel.replace('Start', 'Stop') : startLabel.replace('Stop', 'Start');
  const button = (name: string) => page.getByRole('main').getByRole('button', { name, exact: true });

  await button(startLabel).click();
  await expect(button(other)).toBeVisible();
  await button(other).click();
  await expect(button(startLabel)).toBeVisible();
  await expect(page.getByRole('dialog')).toHaveCount(0);
});
