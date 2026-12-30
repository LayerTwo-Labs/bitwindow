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

test('Home shows the balance, the news and the chain', async ({ page }) => {
  await openOverview(page);
  await expect(page.getByRole('button', { name: 'Send', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Receive', exact: true })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Drivechain Activity' })).toBeVisible();
  for (const card of ['Latest Block', 'Mempool', 'Deniability', 'Soft Forks']) {
    await expect(page.getByRole('button', { name: new RegExp(`^${card}`) })).toBeVisible();
  }
  await page.getByRole('button', { name: /^Latest Block/ }).click();
  const blocks = page.getByRole('region', { name: 'Latest Blocks' });
  await expect(blocks.getByRole('button', { name: /^\d[\d ]*/ }).first()).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Other Actions' })).toBeVisible();
});

const moreOrder = [
  'UTXOs',
  'Address Book',
  'Checks',
  'Deniability',
  'Consolidate',
  'Multisig Lounge',
  'PSBT Signer',
  'Transaction Censorship',
  'Chain Merchants',
  'Starters',
  'Timestamps',
  'BitDrive',
  'OP_RETURN Graffiti',
  'Sign / Verify Message',
  'Block Explorer',
  'Console',
  'HD Wallet Explorer',
  'Hash Calculator',
  'Merkle Tree',
  'Converter',
  'Mining',
  'Mining Pools',
  'Debug Window',
  'View Logs',
  'Sidechain Activation',
  'Learn',
  'Documentation',
  'Report Issue',
  'Telegram',
  'Settings',
  'Sign out',
];

test('the news is the L1 home and the Activity tab opens from the nav', async ({ page }) => {
  await openOverview(page);
  if (isPhone(page)) {
    const tabs = page.getByRole('navigation', { name: 'Tabs' });
    await expect(tabs.getByRole('link', { name: 'Home', exact: true })).toHaveAttribute('aria-current', 'page');
  } else {
    const nav = page.getByRole('navigation', { name: 'Chains' });
    await expect(nav.getByRole('link', { name: 'Home', exact: true })).toHaveAttribute('aria-current', 'page');
  }
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(page).toHaveURL(/\/send$/);
  await page.goBack();
  await page.getByRole('button', { name: 'Receive', exact: true }).click();
  await expect(page).toHaveURL(/\/receive$/);
  await page.goBack();
  await openTab(page, 'Activity');
  await expect(page).toHaveURL(/\/wallet$/);
  await expect(page.getByRole('heading', { name: 'Activity', exact: true })).toBeVisible();
  if (!isPhone(page)) {
    await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  }
  await expect(page.getByRole('heading', { name: 'Coin News' })).toHaveCount(0);
  await openTab(page, 'Home');
  await expect(page).toHaveURL(/\/$/);
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  await page.goto('/overview');
  await expect(page.getByRole('heading', { name: 'Coin News' })).toHaveCount(0);
});

test('the side nav and the More page are in the order of BitWindow', async ({ page }) => {
  await openOverview(page);
  if (!isPhone(page)) {
    const nav = page.getByRole('navigation', { name: 'Chains' });
    const links = await nav.getByRole('link').allTextContents();
    expect(links.slice(1, 4)).toEqual(['Home', 'Activity', 'More']);
  }
  await openTab(page, 'More');
  await expect(page.getByRole('main').getByRole('button', { name: 'Mining', exact: true })).toBeVisible();
  const rows = await page.getByRole('main').locator('section a, section button').allTextContents();
  expect(rows.filter((r) => !r.startsWith('Network'))).toEqual(moreOrder);
});

test('a story and a comment go out', async ({ page }) => {
  test.setTimeout(90_000);
  await openOverview(page);
  const headline = `Web story ${Date.now()}`;
  await page.getByRole('button', { name: 'Broadcast News' }).click();
  const panel = page.getByRole('region', { name: 'Broadcast News' });
  await expect(panel.getByText('Select a Topic')).toHaveCount(0);
  await panel.getByLabel('Message').fill(`${headline}\nThe body of the story.`);
  await expect(panel.getByPlaceholder(/^≈ /)).toBeVisible();

  await panel.getByRole('button', { name: 'Broadcast', exact: true }).click();
  await expect(panel).toBeHidden();
  mineBlock();
  await page.getByRole('region', { name: 'Coin News' }).getByRole('button', { name: /^See All/ }).click();

  const story = page.getByRole('list', { name: 'All Stories' }).getByText(headline, { exact: true });
  await expect(story).toBeVisible({ timeout: 30_000 });
  await story.click();
  const storyPanel = page.getByRole('region', { name: 'Story' });
  await expect(storyPanel.getByText('The body of the story.')).toBeVisible();
  await expect(storyPanel.getByText('Comments (0)')).toBeVisible();
  const comment = storyPanel.getByPlaceholder('Comment');
  await expect(comment).toBeVisible({ timeout: 30_000 });
  await comment.fill('A web comment');
  await storyPanel.getByRole('button', { name: 'Comment', exact: true }).click();
  await expect(storyPanel.getByText('Comments (1)')).toBeVisible({ timeout: 30_000 });
  await expect(comment).toHaveValue('', { timeout: 30_000 });
  await expect(storyPanel.getByText('A web comment')).toBeVisible();
});

test('manage topics lists the topics on the chain', async ({ page }) => {
  await openOverview(page);
  await page.getByRole('region', { name: 'Coin News' }).getByRole('button', { name: 'See All ›' }).click();
  await expect(page).toHaveURL(/\?view=news$/);
  await page.getByRole('button', { name: 'Filter' }).click();
  await page.getByRole('menuitem', { name: 'Manage Topics' }).click();
  const topics = page.getByRole('region', { name: 'Topics' });
  await expect(topics.getByRole('button', { name: /US Weekly/ })).toBeVisible();
  await topics.getByRole('button', { name: 'Add by URL' }).click();
  const add = page.getByRole('region', { name: 'Add by URL' });
  await add.getByLabel('Topic URL').fill('7{a1a1a1a1}US Weekly');
  await expect(add.getByText('US Weekly (a1a1a1a1) is already in Your Topics. It costs nothing.')).toBeVisible();
  await expect(add.getByRole('button', { name: 'Add', exact: true })).toBeDisabled();
  await add.getByRole('button', { name: 'Back' }).click();
  await page.getByRole('region', { name: 'Topics' }).getByRole('button', { name: 'Create Topic' }).click();
  const create = page.getByRole('region', { name: 'Create Topic' });
  await create.getByLabel('Header Bytes (8 Hex Characters)').fill('zz');
  await expect(create.getByText('Identifier must be exactly 8 hex characters')).toBeVisible();
});

test('a session that bitwindowd ends ends on drivechaind too', async ({ page }) => {
  await openOverview(page);
  const session = await page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}'));
  const post = (url: string, token: string) =>
    page.request.post(url, { headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, data: {} });
  await post(`${session.bitwindowdUrl}/localauth.v1.AuthService/Logout`, session.bitwindowd);
  await page.reload();
  await expect(page).toHaveURL(/\/login$/);
  await expect
    .poll(async () => (await post('/walletmanager.v1.WalletManagerService/GetWalletStatus', session.drivechaind)).status())
    .toBe(401);
});
