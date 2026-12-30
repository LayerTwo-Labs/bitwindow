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

// A UTXO of one coin or more pays for every hop of the tests.
const wholeCoins = /(^|\D)[1-9]\d*\.\d{4},\d{4}/;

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
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
}

async function openDeniability(page: Page) {
  await openMenuItem(page, 'Deniability');
  await expect(page).toHaveURL(/\/deniability$/);
  await expect(page.getByRole('heading', { name: 'Your UTXOs' })).toBeVisible();
}

/** The UTXOs with their denials, as bitwindowd lists them to the web session. */
async function denialUtxos(page: Page): Promise<Utxo[]> {
  const session = await page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}'));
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

/** Opens the Deny panel of a whole-coin UTXO that has no running denial. */
async function denyPanel(page: Page): Promise<Locator> {
  await page
    .getByRole('list', { name: 'Your UTXOs' })
    .getByRole('button')
    .filter({ hasText: wholeCoins })
    .filter({ hasText: 'Deny' })
    .first()
    .click();
  return page.getByRole('region', { name: 'Deny', exact: true });
}

async function fillDenial(page: Page, panel: Locator, fields: { hops: string; minutes: string; days: string }) {
  await panel.getByRole('button', { name: /^Stop After/ }).click();
  const hops = page.getByRole('region', { name: 'Stop After' });
  await hops.getByLabel('Hops', { exact: true }).fill(fields.hops);
  await hops.getByRole('button', { name: 'Done' }).click();
  await panel.getByRole('button', { name: /^Random Delay Up To/ }).click();
  const delay = page.getByRole('region', { name: 'Random Delay Up To' });
  await delay.getByLabel('Minutes').fill(fields.minutes);
  await delay.getByLabel('Hours').fill('0');
  await delay.getByLabel('Days').fill(fields.days);
  await delay.getByRole('button', { name: 'Done' }).click();
}

/** Shows only the UTXOs that match the query: a denial ID or an output. */
async function findDenial(page: Page, query: string): Promise<Locator> {
  const field = page.getByPlaceholder('Search output, status, denial ID');
  if (!(await field.isVisible())) {
    await page.getByRole('main').getByRole('button', { name: 'Search', exact: true }).click();
  }
  await field.fill(query);
  return page.getByRole('main').getByRole('listitem').getByRole('button');
}

test('a denial cancels', async ({ page }) => {
  await signIn(page);
  await openDeniability(page);
  const before = runningOutputs(await denialUtxos(page));

  const deny = await denyPanel(page);
  await fillDenial(page, deny, { hops: '3', minutes: '0', days: '1' });
  await deny.getByRole('button', { name: 'Start' }).click();
  await expect(deny).toBeHidden();
  const { output } = await newDenial(page, before);

  const row = await findDenial(page, output);
  await expect(row).toContainText('0 of 3 hops');
  await expect(row).toContainText('Active');
  await row.click();
  const panel = page.getByRole('region', { name: 'Deniability', exact: true });
  await expect(panel.getByRole('button', { name: 'Pause' })).toBeVisible();
  await panel.getByRole('button', { name: 'Cancel' }).click();
  await expect(row).toContainText('Cancelled');
  const cancelled = (await denialUtxos(page)).find((u) => u.output === output);
  expect(cancelled?.denialInfo?.cancelTime).toBeTruthy();
});

test('a denial runs each hop and shows the hop transactions', async ({ page }) => {
  test.setTimeout(6 * 60_000);
  await signIn(page);
  await openDeniability(page);
  const before = runningOutputs(await denialUtxos(page));

  const deny = await denyPanel(page);
  await fillDenial(page, deny, { hops: '2', minutes: '1', days: '0' });
  await deny.getByRole('button', { name: 'Start' }).click();
  await expect(deny).toBeHidden();
  const { id } = await newDenial(page, before);

  const row = (await findDenial(page, id)).filter({ hasText: 'Completed' }).filter({ hasText: '2 hops' }).first();
  await expect(row).toBeVisible({ timeout: 240_000 });
  await row.click();
  const panel = page.getByRole('region', { name: 'Deniability', exact: true });
  await expect(panel.getByText('Completed Hops')).toBeVisible();
  await expect(panel.getByText('Deniability Transactions')).toBeVisible();
  const hops = panel.getByRole('button', { name: /^[0-9a-f]{64}$/ });
  await expect(hops).toHaveCount(2);
  const txid = (await hops.first().getAttribute('aria-label')) ?? '';
  await hops.first().click();
  await expect(page).toHaveURL(new RegExp(`/wallet\\?tx=${txid}$`));
});
