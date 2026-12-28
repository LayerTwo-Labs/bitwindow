import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { openTab } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

/** Mines blocks with a pause after each, so that each sidechain can bid for the next one. */
async function mineBlocks(page: Page, count: number) {
  for (let i = 0; i < count; i++) {
    execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
    await page.waitForTimeout(3_000);
  }
}

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
}

async function openSidechains(page: Page) {
  await signIn(page);
  await openTab(page, 'Drivechain');
  await expect(page).toHaveURL(/\/sidechains$/);
  await expect(page.getByRole('heading', { name: 'Drivechain', exact: true })).toBeVisible();
}

/** Opens All Sidechains from Other Actions. */
async function openSidechainList(page: Page) {
  await page.getByRole('button', { name: /^All Sidechains/ }).filter({ visible: true }).click();
  return page.getByRole('region', { name: 'All Sidechains' });
}

function sidechainRow(page: Page, slot: number) {
  return page
    .getByRole('list', { name: 'All Sidechains' })
    .getByRole('button', { name: new RegExp(`Slot ${slot}\\b`) });
}

/** Opens the panel of the sidechain in slot. */
async function openSidechain(page: Page, slot: number, title: string) {
  await openSidechainList(page);
  await sidechainRow(page, slot).click();
  const panel = page.getByRole('region', { name: title });
  await expect(panel).toBeVisible();
  return panel;
}

/** The balance of the chain page, from the other unit under it. */
async function chainBalance(page: Page): Promise<number> {
  const other = page.getByText(/^[\d ]+ s?z?ats$/).first();
  await expect(other).toBeVisible();
  return Number((await other.innerText()).replace(/\D/g, '')) / 100_000_000;
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

const chains = [
  { name: 'bitnames', slot: 2, title: 'Bitnames', blocks: 12, matureBlocks: 60, creditsAtOnce: true },
  { name: 'zside', slot: 98, title: 'zSide', blocks: 70, matureBlocks: 0, creditsAtOnce: false },
  { name: 'truthcoin', slot: 13, title: 'Truthcoin', blocks: 12, matureBlocks: 60, creditsAtOnce: true },
];

test('All Sidechains lists the active sidechains', async ({ page }) => {
  await openSidechains(page);
  await openSidechainList(page);
  for (const chain of [...chains, { slot: 9 }]) {
    await expect(sidechainRow(page, chain.slot)).toBeVisible();
  }
  await noOverflow(page);
});

for (const chain of chains) {
  test(`a deposit to ${chain.name} goes out`, async ({ page }) => {
    await openSidechains(page);
    const sidechain = await openSidechain(page, chain.slot, chain.title);
    await sidechain.getByRole('button', { name: 'Deposit', exact: true }).click();
    const move = page.getByRole('region', { name: 'Move' });
    await move.getByLabel('Amount').fill('0.01');
    await expect(move.getByRole('button', { name: 'Edit Mainchain Fee' })).toBeVisible();
    await move.getByRole('button', { name: /^To Address/ }).click();
    await expect(move.getByLabel('To Address')).toHaveValue(new RegExp(`^s${chain.slot}_\\w+_[0-9a-f]{6}$`));
    await move.getByRole('button', { name: 'Move', exact: true }).click();
    await expect(page.getByText(/is on the way to/)).toBeVisible({ timeout: 30_000 });
    await expect(page.getByText('TXID')).toBeVisible();
    await noOverflow(page);
  });

  test(`a withdraw from ${chain.name} goes out`, async ({ page }) => {
    test.setTimeout((chain.blocks + chain.matureBlocks + 10) * 8_000);
    await signIn(page);
    await page.goto(`/chain?name=${chain.name}`);
    const before = await chainBalance(page);
    let balance = before;
    for (let i = 0; i < chain.blocks && (balance < 0.005 || (chain.creditsAtOnce && balance <= before)); i++) {
      await mineBlocks(page, 1);
      balance = await chainBalance(page);
    }
    expect(balance).toBeGreaterThanOrEqual(0.005);
    if (chain.creditsAtOnce) {
      expect(balance, 'the deposit of the test before is in the balance').toBeGreaterThan(before);
    }

    await page.getByRole('button', { name: 'Move', exact: true }).click();
    const move = page.getByRole('region', { name: 'Move' });
    await expect(move.getByText('You cannot cancel a slow withdrawal.')).toBeVisible();
    await expect(move.getByRole('button', { name: /^To Address/ })).toBeVisible();
    for (let i = 0; ; i++) {
      balance = await chainBalance(page);
      await move.getByLabel('Amount').fill('0.002');
      await move.getByRole('button', { name: 'Move', exact: true }).click();
      const sent = page.getByText(/is on the way to/);
      const immature = move.getByRole('alert').filter({ hasText: /not enough funds/i });
      await expect(sent.or(immature)).toBeVisible({ timeout: 30_000 });
      if (await sent.isVisible()) {
        break;
      }
      expect(i, 'the deposit never matured').toBeLessThan(chain.matureBlocks / 5);
      await mineBlocks(page, 5);
    }
    await noOverflow(page);

    await page.getByRole('button', { name: 'Done', exact: true }).click();
    let after = await chainBalance(page);
    for (let i = 0; i < 8 && after >= balance - 0.0019; i++) {
      await mineBlocks(page, 1);
      after = await chainBalance(page);
    }
    expect(after).toBeLessThan(balance - 0.0019);
  });
}

test('Node Settings shows the Thunder binary', async ({ page }) => {
  await openSidechains(page);
  const sidechain = await openSidechain(page, 9, 'Thunder');
  await sidechain.getByRole('button', { name: 'More actions' }).click();
  await page.getByRole('menuitem', { name: 'Node Settings' }).click();
  const settings = page.getByRole('region', { name: 'Thunder' });
  await expect(settings.getByText(/^Layer 2 · 127\.0\.0\.1:\d+$/)).toBeVisible();
  await expect(settings.getByRole('heading', { name: 'Hash Verification' })).toBeVisible();
  await expect(settings.getByText('Binary Asset Path')).toBeVisible();
  await noOverflow(page);
  await settings.getByRole('button', { name: 'Back' }).click();
  await expect(page.getByRole('region', { name: 'Thunder' }).getByText('Coins on eCash')).toBeVisible();
});

test('the chaintip transaction of Thunder opens from the menu', async ({ page }) => {
  await openSidechains(page);
  const sidechain = await openSidechain(page, 9, 'Thunder');
  await sidechain.getByRole('button', { name: 'More actions' }).click();
  await page.getByRole('menuitem', { name: 'Show Chaintip Transaction' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog.getByText('Transaction Info')).toBeVisible();
  await noOverflow(page);
});

test('a download of a sidechain from another publisher shows the risk first', async ({ page }) => {
  await openSidechains(page);
  await openSidechainList(page);
  const row = page.getByRole('list', { name: 'All Sidechains' }).getByRole('button', { name: /^Sidepot/ });
  test.skip((await row.count()) === 0, 'Sidepot is not active on this kit');
  await row.click();
  const sidechain = page.getByRole('region', { name: 'Sidepot' });
  await sidechain.getByRole('button', { name: 'More actions' }).click();
  await expect(page.getByRole('menuitem').first()).toBeVisible();
  const download = page.getByRole('menuitem', { name: 'Download Sidepot' });
  test.skip((await download.count()) === 0, 'Sidepot is already downloaded');
  await download.click();
  const panel = page.getByRole('region', { name: 'Download Sidepot?' });
  await expect(panel.getByText(/was not developed by Layer Two Labs/)).toBeVisible();
  await expect(panel.getByRole('button', { name: 'Download Anyway' })).toBeVisible();
  await noOverflow(page);
  await panel.getByRole('button', { name: 'Back' }).click();
  await expect(panel).toHaveCount(0);
});
