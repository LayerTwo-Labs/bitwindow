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

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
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

async function tipHeight(page: Page): Promise<number> {
  const text = await page.getByText(/^# Blocks: \d+$/).textContent();
  return Number(text?.replace('# Blocks: ', ''));
}

async function search(page: Page, query: string) {
  await page.getByLabel('Block height or hash').fill(query);
  await page.getByRole('button', { name: 'Search', exact: true }).click();
}

const panel = (page: Page) => page.locator('section').filter({ has: page.getByRole('heading', { name: 'Block Details' }) });

test('a block opens with its transactions and Merkle tree', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/explorer');
  await expect(page.getByText(/^# Blocks: \d+$/)).toBeVisible();
  const tip = await nodeBlock(page, session, await tipHeight(page));

  const phone = (page.viewportSize()?.width ?? 1280) < 640;
  if (phone) {
    await page.getByRole('button', { name: `Block ${tip.height}` }).click();
  } else {
    await page.getByRole('table', { name: 'Blocks' }).getByRole('row').nth(1).click();
  }
  await expect(panel(page).getByText(tip.hash)).toBeVisible();
  await expect(panel(page).getByText(tip.merkleRoot)).toBeVisible();

  const txRows = panel(page).getByRole('table', { name: 'Block transactions' }).getByRole('row');
  await expect(txRows).toHaveCount(tip.txids.length + 1);
  await txRows.nth(1).click();
  const tx = page.getByRole('dialog', { name: 'Transaction' });
  await expect(tx.getByText(tip.txids[0], { exact: true }).first()).toBeVisible();
  await expect(tx.getByText('Transaction (by id)')).toBeVisible();
  await tx.getByRole('tab', { name: 'Bytes' }).click();
  await expect(tx.getByText('Byte-level view')).toBeVisible();
  await tx.getByRole('button', { name: 'Close' }).click();

  await panel(page).getByRole('button', { name: 'View Merkle Tree' }).click();
  const merkle = page.getByRole('dialog', { name: 'Merkle Tree' });
  await expect(merkle.getByText('Merkle root matches block header ✓')).toBeVisible();
  await merkle.getByRole('button', { name: 'Close' }).click();
  await expect(merkle).toBeHidden();
});

test('the search finds a block by height and by hash', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/explorer');
  await expect(page.getByText(/^# Blocks: \d+$/)).toBeVisible();
  const first = await nodeBlock(page, session, 1);

  await search(page, '1');
  await expect(panel(page).getByText(first.hash)).toBeVisible();
  await panel(page).getByRole('button', { name: 'Close' }).click();

  await search(page, first.hash);
  await expect(panel(page).getByText(first.hash)).toBeVisible();
  await panel(page).getByRole('button', { name: 'Close' }).click();

  await search(page, '99999999');
  await expect(page.getByText('No block at height 99999999.')).toBeVisible();
});

test('a txid loads in the transaction dialog', async ({ page }) => {
  const session = await signIn(page);
  await page.goto('/explorer');
  await expect(page.getByText(/^# Blocks: \d+$/)).toBeVisible();
  const tip = await nodeBlock(page, session, await tipHeight(page));

  if ((page.viewportSize()?.width ?? 1280) < 640) {
    await page.getByRole('button', { name: 'Load transaction' }).click();
  } else {
    await page.getByRole('button', { name: 'Explorer menu' }).click();
    await page.getByRole('menuitem', { name: 'Load transaction' }).click();
  }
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
  await page.goto('/overview');
  await expect(page.getByRole('heading', { name: 'Mempool' })).toBeVisible();
  await expect(page.getByText('Fee Estimates')).toBeVisible();
  const latest = page.getByRole('table', { name: 'Latest Blocks' });
  await expect(latest.getByRole('row').nth(1)).toBeVisible();

  await page.goto('/explorer');
  const before = await tipHeight(page);
  mineBlock();
  await expect(page.getByText(`# Blocks: ${before + 1}`)).toBeVisible({ timeout: 30_000 });

  await page.goto('/overview');
  await latest.getByRole('row').nth(1).click();
  await expect(page).toHaveURL(/\/explorer\?block=[0-9a-f]{64}$/);
  await expect(panel(page).getByText(`${before + 1}`, { exact: true }).first()).toBeVisible();
});

test('the censorship watcher stops and starts with the wallet password', async ({ page }) => {
  await signIn(page);
  await page.goto('/censorship');
  await expect(page.getByRole('heading', { name: 'Transaction Censorship' })).toBeVisible();
  await expect(page.getByText(/^(Watching at height \d+|Not watching)/)).toBeVisible();
  const toggle = page.getByRole('button', { name: /^(Start|Stop) watching$/ }).first();
  const startLabel = (await toggle.textContent()) ?? '';
  const flip = async (label: string, password: string) => {
    await page.getByRole('button', { name: label }).first().click();
    const dialog = page.getByRole('dialog', { name: label });
    await dialog.getByLabel('Wallet password').fill(password);
    await dialog.getByRole('button', { name: label }).click();
    return dialog;
  };
  const other = startLabel === 'Start watching' ? 'Stop watching' : 'Start watching';

  const wrong = await flip(startLabel, 'wrong password');
  await expect(wrong.getByText(/wrong wallet password/)).toBeVisible();
  await wrong.getByRole('button', { name: 'Close' }).click();

  await expect(await flip(startLabel, walletPassword())).toBeHidden();
  await expect(page.getByRole('button', { name: other }).first()).toBeVisible();
  await expect(await flip(other, walletPassword())).toBeHidden();
  await expect(page.getByRole('button', { name: startLabel }).first()).toBeVisible();
});
