import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

// A UTXO of one coin or more pays for every hop of the tests.
const wholeCoins = /(^|\D)[1-9]\d*\.\d{4},\d{4}/;

const walletPassword = () => env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet');

type Denial = {
  id?: string;
  numHops?: number;
  hopsCompleted?: number;
  cancelTime?: string;
  nextExecutionTime?: string;
};
type Utxo = { output: string; valueSats?: string; denialInfo?: Denial };

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
}

async function openDeniability(page: Page) {
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'Deniability' }).click();
  await expect(page).toHaveURL(/\/deniability$/);
  await expect(page.getByText('Your UTXOs with denial info')).toBeVisible();
}

/** The UTXOs with their denials, as bitwindowd lists them to the web session. */
async function denialUtxos(page: Page): Promise<Utxo[]> {
  const session = await page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}'));
  const auth = { Authorization: `Bearer ${session.drivechaind}`, 'Content-Type': 'application/json' };
  const wallets = await page.request.post('/walletmanager.v1.WalletManagerService/ListWallets', {
    headers: auth,
    data: {},
  });
  expect(wallets.status()).toBe(200);
  const walletId = (await wallets.json()).activeWalletId;
  const res = await page.request.post(`${session.bitwindowdUrl}/wallet.v1.WalletService/ListUnspent`, {
    headers: { Authorization: `Bearer ${session.bitwindowd}`, 'Content-Type': 'application/json' },
    data: { walletId },
  });
  expect(res.status(), await res.text()).toBe(200);
  return (await res.json()).utxos ?? [];
}

const running = (u: Utxo) => !!u.denialInfo?.nextExecutionTime && !u.denialInfo.cancelTime;

const runningOutputs = (utxos: Utxo[]) => new Set(utxos.filter(running).map((u) => u.output));

/** The ID of the denial that the page started. A restart of a stopped denial keeps its ID, so find it by its coin. */
async function newDenial(page: Page, before: Set<string>): Promise<{ id: string; output: string }> {
  let found: Utxo | undefined;
  await expect
    .poll(async () => {
      found = (await denialUtxos(page)).find((u) => running(u) && !before.has(u.output));
      return found?.denialInfo?.id ?? '';
    })
    .not.toBe('');
  return { id: found?.denialInfo?.id ?? '', output: found?.output ?? '' };
}

async function fillDenial(dialog: Locator, fields: { hops: string; minutes: string; days: string }) {
  await dialog.getByLabel('Hops', { exact: true }).fill(fields.hops);
  await dialog.getByLabel('Minutes').fill(fields.minutes);
  await dialog.getByLabel('Hours').fill('0');
  await dialog.getByLabel('Days').fill(fields.days);
}

test('a denial cancels with the wallet password', async ({ page }) => {
  await signIn(page);
  await openDeniability(page);
  const before = runningOutputs(await denialUtxos(page));
  const phone = test.info().project.name !== 'desktop';

  if (phone) {
    const list = page.getByRole('list', { name: 'UTXOs with denial info' });
    await list
      .getByRole('listitem')
      .filter({ hasText: wholeCoins })
      .filter({ has: page.getByRole('button', { name: 'Deny' }) })
      .first()
      .getByRole('button', { name: 'Deny' })
      .click();
  } else {
    const table = page.getByRole('table', { name: 'UTXOs with denial info' });
    const row = table
      .getByRole('row')
      .filter({ hasText: wholeCoins })
      .filter({ hasNotText: 'Ongoing' })
      .filter({ hasNotText: 'Paused' })
      .first();
    await row.getByRole('button', { name: 'Row menu' }).click();
    await page.getByRole('menuitem', { name: 'Deny' }).click();
  }
  const dialog = page.getByRole('dialog', { name: 'Start Automatic Denial' });
  await fillDenial(dialog, { hops: '3', minutes: '0', days: '1' });
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Start' }).click();
  await expect(dialog.getByText('Failed: wrong wallet password')).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Start' }).click();
  await expect(dialog).toBeHidden();
  const { id, output } = await newDenial(page, before);
  const idRows = page.getByRole('row').filter({ has: page.getByRole('cell', { name: id, exact: true }) });
  const runningItems = page
    .getByRole('listitem')
    .filter({ hasText: new RegExp(`Denial ID ${id}(\\D|$)`) })
    .filter({ has: page.getByRole('button', { name: 'Cancel' }) });

  if (phone) {
    await expect(runningItems.getByRole('button', { name: 'Pause' })).toBeVisible();
    await runningItems.getByRole('button', { name: 'Cancel' }).click();
  } else {
    const row = idRows.filter({ hasText: 'Ongoing' });
    await expect(row).toContainText('0/3');
    await row.click();
    const panel = page.locator('section').filter({ has: page.getByRole('heading', { name: 'UTXO Details' }) });
    await expect(panel.getByText('Ongoing (0/3 hops)').first()).toBeVisible();
    await panel.getByRole('button', { name: 'Denial menu' }).click();
    await page.getByRole('menuitem', { name: 'Cancel' }).click();
  }
  const cancel = page.getByRole('dialog', { name: 'Cancel Denial' });
  await cancel.getByLabel('Wallet password').fill('wrong password');
  await cancel.getByRole('button', { name: 'Cancel Denial' }).click();
  await expect(cancel.getByText('BitWindow could not cancel the denial: wrong wallet password')).toBeVisible();
  await cancel.getByLabel('Wallet password').fill(walletPassword());
  await cancel.getByRole('button', { name: 'Cancel Denial' }).click();
  await expect(cancel).toBeHidden();

  if (phone) {
    await expect(runningItems).toHaveCount(0);
  } else {
    await expect(idRows.filter({ hasText: 'Cancelled' })).toBeVisible();
  }
  const cancelled = (await denialUtxos(page)).find((u) => u.output === output);
  expect(cancelled?.denialInfo?.cancelTime).toBeTruthy();
});

test('a denial runs each hop and shows the hop transactions', async ({ page }) => {
  test.skip(test.info().project.name !== 'desktop', 'the phone list shows no hops');
  test.setTimeout(6 * 60_000);
  await signIn(page);
  await openDeniability(page);
  const before = runningOutputs(await denialUtxos(page));

  const table = page.getByRole('table', { name: 'UTXOs with denial info' });
  const row = table
    .getByRole('row')
    .filter({ hasText: wholeCoins })
    .filter({ hasNotText: 'Ongoing' })
    .filter({ hasNotText: 'Paused' })
    .first();
  await row.getByRole('button', { name: 'Row menu' }).click();
  await page.getByRole('menuitem', { name: 'Deny' }).click();
  const dialog = page.getByRole('dialog', { name: 'Start Automatic Denial' });
  await fillDenial(dialog, { hops: '2', minutes: '1', days: '0' });
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Start' }).click();
  await expect(dialog).toBeHidden();
  const { id } = await newDenial(page, before);

  const hopRow = (hops: string) =>
    table
      .getByRole('row')
      .filter({ has: page.getByRole('cell', { name: id, exact: true }) })
      .filter({ hasText: hops });
  const done = hopRow('2/2').filter({ hasText: 'Completed' }).first();
  await expect(done).toBeVisible({ timeout: 240_000 });
  await done.click();
  const panel = page.locator('section').filter({ has: page.getByRole('heading', { name: 'UTXO Details' }) });
  await expect(panel.getByText('Completed Hops')).toBeVisible();
  await expect(panel.getByText('Deniability Transactions:')).toBeVisible();
  const hops = panel.getByRole('button', { name: /^[0-9a-f]{8}…[0-9a-f]{8}$/ });
  await expect(hops).toHaveCount(2);
  const txid = (await hops.first().getAttribute('title')) ?? '';
  await hops.first().click();
  await expect(page).toHaveURL(new RegExp(`/\\?tx=${txid}$`));
});
