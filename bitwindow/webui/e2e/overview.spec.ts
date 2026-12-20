import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { isPhone, openTab } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const walletPassword = () => env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet');

/** Mines one block on the kit chain. */
function mineBlock() {
  execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
}

async function openOverview(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page).toHaveURL(/\/$/);
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
}

test('the overview shows the stats, the news and the chain', async ({ page }) => {
  await openOverview(page);
  await expect(page.getByText('ECX Price')).toBeVisible();
  await expect(page.getByText(/^(Last updated .+ ago|Could not read.*|Never updated)$/)).toBeVisible();
  await expect(page.getByText('New transactions')).toBeVisible();
  await expect(page.getByText('Number of blocks')).toBeVisible();
  await expect(page.getByText(/^\d+$/).first()).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Your Topics' })).toHaveText(/\d+ topics?/);
  await expect(page.getByRole('heading', { name: 'Drivechain Activity' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Latest Chain Activity' })).toBeVisible();
  await expect(page.getByRole('table', { name: 'Latest Chain Activity' }).getByText(/^Block \d+$/).first()).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Soft forks' })).toBeVisible();
  await expect(page.getByText('BIP300301', { exact: true })).toBeVisible();
});

const menuOrder = [
  'Address Book',
  'Deniability',
  'Multisig Lounge',
  'Transaction Censorship',
  'Write a Check',
  'Consolidate',
  'PSBT Signer',
  'M4 Explorer',
  'Timestamp File(s)',
  'OP_RETURN Graffiti',
  'BitDrive',
  'Sign / Verify Message',
  'Chain Merchants',
  'Hash Calculator',
  'Converter',
  'Learn',
  'HD Wallet Explorer',
  'Debug Window',
  'Settings',
  'Sign out',
];

test('the news is the L1 home and the wallet tab has the balance', async ({ page }) => {
  await openOverview(page);
  if (isPhone(page)) {
    const tabs = page.getByRole('navigation', { name: 'Tabs' });
    await expect(tabs.getByRole('link', { name: 'Overview', exact: true })).toHaveAttribute('aria-current', 'page');
  } else {
    await expect(page.getByRole('navigation', { name: 'Chains' }).getByRole('link', { name: 'Overview' })).toHaveCount(0);
  }
  await openTab(page, 'Wallet');
  await expect(page).toHaveURL(/\/wallet$/);
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toHaveCount(0);
  await page.getByRole('link', { name: 'Send', exact: true }).click();
  await expect(page).toHaveURL(/\/send$/);
  await page.goBack();
  await page.getByRole('link', { name: 'Receive', exact: true }).click();
  await expect(page).toHaveURL(/\/receive$/);
  await openTab(page, 'Overview');
  await expect(page).toHaveURL(/\/$/);
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  await page.goto('/overview');
  await expect(page.getByRole('heading', { name: 'Coin News' })).toHaveCount(0);
});

test('the top nav and the menu are in the order of BitWindow', async ({ page }) => {
  await openOverview(page);
  await openTab(page, 'Wallet');
  await expect(page).toHaveURL(/\/wallet$/);
  const tabs = await page.locator('header a').allTextContents();
  const order = ['Overview', 'Send/Receive', 'UTXOs', 'Sidechains', 'Network', 'Block Explorer', 'Mining', 'Pools', 'Logs', 'Console'];
  expect(tabs.filter((t) => order.includes(t))).toEqual(order.filter((t) => tabs.includes(t)));
  expect(tabs.indexOf('Logs')).toBeLessThan(tabs.indexOf('Console'));

  if (isPhone(page)) {
    await openTab(page, 'More');
    const rows = await page.getByRole('main').locator('section a, section button').allTextContents();
    expect([...rows].sort()).toEqual([...menuOrder, 'Telegram'].sort());
    return;
  }
  await page.getByRole('button', { name: 'Settings' }).click();
  await expect(page.getByRole('menuitem').first()).toBeVisible();
  expect(await page.getByRole('menuitem').allTextContents()).toEqual(menuOrder);
});

test('a story and a comment need the wallet password', async ({ page }) => {
  test.setTimeout(90_000);
  await openOverview(page);
  const headline = `Web story ${Date.now()}`;
  await page.getByRole('button', { name: 'Broadcast News' }).click();
  const dialog = page.getByRole('dialog', { name: 'Broadcast News' });
  await expect(dialog.getByLabel('Topic')).not.toHaveValue('');
  await dialog.getByLabel('Message (highlighted = headline)').fill(`${headline}\nThe body of the story.`);
  await expect(dialog.getByText(/^Network fee: ≈ /)).toBeVisible();
  await dialog.getByRole('button', { name: 'Broadcast', exact: true }).click();
  await expect(dialog.getByText('enter the wallet password')).toBeVisible();

  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Broadcast', exact: true }).click();
  await expect(dialog.getByText('wrong wallet password')).toBeVisible();
  await expect(dialog.getByLabel('Wallet password')).toHaveValue('');

  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Broadcast', exact: true }).click();
  await expect(dialog).toBeHidden();
  mineBlock();

  const story = page.getByText(headline, { exact: true }).first();
  await expect(story).toBeVisible({ timeout: 30_000 });
  await story.click();
  const storyDialog = page.getByRole('dialog', { name: 'Coin News' });
  await expect(storyDialog.getByText('The body of the story.')).toBeVisible();
  await expect(storyDialog.getByText('Comments (0)')).toBeVisible();
  await expect(storyDialog.getByLabel('Comment')).toBeVisible({ timeout: 30_000 });
  await storyDialog.getByLabel('Comment').fill('A web comment');
  await storyDialog.getByLabel('Wallet password').fill(walletPassword());
  await storyDialog.getByRole('button', { name: 'Comment', exact: true }).click();
  await expect(storyDialog.getByText('Comments (1)')).toBeVisible({ timeout: 30_000 });
  await expect(storyDialog.getByLabel('Comment')).toHaveValue('');
  await expect(storyDialog.getByText('A web comment')).toBeVisible();
});

test('manage topics lists the topics on the chain', async ({ page }) => {
  await openOverview(page);
  await page.getByRole('button', { name: 'Coin News menu' }).click();
  await page.getByRole('menuitem', { name: 'Manage Topics' }).click();
  const dialog = page.getByRole('dialog', { name: 'Manage News Subscriptions' });
  await expect(dialog.getByRole('table', { name: 'Your Topics' }).getByText('US Weekly')).toBeVisible();
  await dialog.getByRole('tab', { name: 'Subscribe' }).click();
  await dialog.getByLabel('Add news topic by URL:').fill('7{a1a1a1a1}US Weekly');
  await expect(dialog.getByText('US Weekly (a1a1a1a1) is already in Your Topics. It costs nothing.')).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Add' })).toBeDisabled();
  await dialog.getByRole('tab', { name: 'Create Topic' }).click();
  await dialog.getByLabel('Header Bytes (8 hex chars to identify this news type)').fill('zz');
  await expect(dialog.getByText('Identifier must be exactly 8 hex characters')).toBeVisible();
});

test('a session that bitwindowd ends ends on drivechaind too', async ({ page }) => {
  await openOverview(page);
  const session = await page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}'));
  const post = (url: string, token: string) =>
    page.request.post(url, { headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, data: {} });
  await post(`${session.bitwindowdUrl}/localauth.v1.AuthService/Logout`, session.bitwindowd);
  await page.reload();
  await expect(page).toHaveURL(/\/login$/);
  await expect
    .poll(async () => (await post('/walletmanager.v1.WalletManagerService/GetWalletStatus', session.drivechaind)).status())
    .toBe(401);
});
