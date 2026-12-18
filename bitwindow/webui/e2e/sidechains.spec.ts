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

/** Mines blocks with a pause after each, so that each sidechain can bid for the next one. */
async function mineBlocks(page: Page, count: number) {
  for (let i = 0; i < count; i++) {
    execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
    await page.waitForTimeout(3_000);
  }
}

const phone = (page: Page) => (page.viewportSize()?.width ?? 1280) < 640;

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
}

async function openSidechains(page: Page) {
  await signIn(page);
  await page.getByRole('link', { name: 'Sidechains' }).click();
  await expect(page).toHaveURL(/\/sidechains$/);
}

function slotRow(page: Page, slot: number) {
  return page
    .getByRole('table', { name: 'Sidechain slots' })
    .getByRole('row')
    .filter({ hasText: new RegExp(`^\\s*${slot}:`) });
}

async function stat(page: Page, label: string): Promise<number> {
  const amount = page.getByText(label, { exact: true }).locator('xpath=following-sibling::div[1]');
  await expect(amount).toHaveText(/\d/);
  return Number((await amount.innerText()).replace(/[^\d.]/g, ''));
}

const chainBalance = (page: Page, title: string) => stat(page, `In ${title}`);

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

const chains = [
  { name: 'bitnames', slot: 2, title: 'Bitnames', blocks: 12, matureBlocks: 60, creditsAtOnce: true },
  { name: 'zside', slot: 98, title: 'zSide', blocks: 70, matureBlocks: 0, creditsAtOnce: false },
  { name: 'truthcoin', slot: 13, title: 'Truthcoin', blocks: 12, matureBlocks: 60, creditsAtOnce: true },
];

test('the slot list shows the active sidechains', async ({ page }) => {
  await openSidechains(page);
  for (const chain of [...chains, { slot: 9 }]) {
    await expect(slotRow(page, chain.slot)).not.toContainText('Inactive');
  }
  if (phone(page)) {
    await expect(page.getByText('Inactive')).toHaveCount(0);
  } else {
    await expect(slotRow(page, 0)).toContainText('Inactive');
  }
  await noOverflow(page);
});

for (const chain of chains) {
  test(`a deposit to ${chain.name} needs the wallet password`, async ({ page }) => {
    await openSidechains(page);
    await slotRow(page, chain.slot).click();
    const form = phone(page) ? page.getByRole('dialog') : page.getByRole('main');
    await form.getByLabel(/^Deposit Amount/).fill('0.01');
    await expect(form.getByLabel(/^Fee \(/)).not.toHaveValue('');
    await form.getByLabel('Wallet password').fill('wrong password');
    await form.getByRole('button', { name: 'Deposit', exact: true }).click();
    await expect(form.getByText(/wrong wallet password/)).toBeVisible();
    await form.getByLabel('Wallet password').fill(walletPassword());
    await form.getByRole('button', { name: 'Deposit', exact: true }).click();
    await expect(form.getByText('Deposited in txid:')).toBeVisible({ timeout: 30_000 });
    await expect(form.getByLabel(/^An address you own/)).toHaveValue(new RegExp(`^s${chain.slot}_\\w+_[0-9a-f]{6}$`));
    await noOverflow(page);
  });

  test(`a withdraw from ${chain.name} needs the wallet password`, async ({ page }) => {
    test.setTimeout((chain.blocks + chain.matureBlocks + 10) * 8_000);
    await signIn(page);
    await page.goto(`/chain?name=${chain.name}`);
    const before = await chainBalance(page, chain.title);
    let balance = before;
    for (let i = 0; i < chain.blocks && (balance < 0.005 || (chain.creditsAtOnce && balance <= before)); i++) {
      await mineBlocks(page, 1);
      balance = await chainBalance(page, chain.title);
    }
    expect(balance).toBeGreaterThanOrEqual(0.005);
    if (chain.creditsAtOnce) {
      expect(balance, 'the deposit of the test before is in the balance').toBeGreaterThan(before);
    }

    await page.getByRole('button', { name: 'Withdraw', exact: true }).click();
    const panel = page.getByRole('heading', { name: 'Withdraw to L1' }).locator('xpath=../..');
    await panel.getByRole('button', { name: 'Use an address of this wallet' }).click();
    await expect(panel.getByLabel('L1 address')).not.toHaveValue('');
    await panel.getByLabel(/^Amount/).fill('0.002');
    await panel.getByLabel('Wallet password').fill('wrong password');
    await panel.getByRole('button', { name: 'Withdraw', exact: true }).click();
    await expect(panel.getByText(/wrong wallet password/)).toBeVisible();
    for (let i = 0; ; i++) {
      balance = await chainBalance(page, chain.title);
      await panel.getByLabel(/^Amount/).fill('0.002');
      await panel.getByLabel('Wallet password').fill(walletPassword());
      await panel.getByRole('button', { name: 'Withdraw', exact: true }).click();
      const sent = panel.getByText('Withdrawal sent.');
      const immature = panel.getByText(/not enough funds/);
      await expect(sent.or(immature)).toBeVisible({ timeout: 30_000 });
      if (await sent.isVisible()) {
        break;
      }
      expect(i, 'the deposit never matured').toBeLessThan(chain.matureBlocks / 5);
      await mineBlocks(page, 5);
    }
    await noOverflow(page);

    await panel.getByRole('button', { name: 'Close' }).click();
    let after = await chainBalance(page, chain.title);
    for (let i = 0; i < 8 && after >= balance - 0.0019; i++) {
      await mineBlocks(page, 1);
      after = await chainBalance(page, chain.title);
    }
    expect(after).toBeLessThan(balance - 0.0019);
  });
}
