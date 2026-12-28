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

const thunderSlot = 9;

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
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

/** Opens a row of Other Actions. */
async function openTool(page: Page, title: string) {
  await page.getByRole('button', { name: new RegExp(`^${title}`) }).filter({ visible: true }).click();
}

test('a sidechain proposal goes into a block', async ({ page }) => {
  test.setTimeout(120_000);
  const slot = 200 + (Date.now() % 50);
  await openSidechains(page);
  await openTool(page, 'Sidechain Activation');
  await expect(page).toHaveURL(/\/sidechains\?view=activation$/);
  await expect(page.getByRole('list', { name: 'Active Sidechains' })).toContainText('Thunder');
  await page.getByRole('button', { name: 'Propose New Sidechain' }).click();

  const propose = page.getByRole('region', { name: 'Propose New Sidechain' });
  await propose.getByLabel('Slot').fill(`${slot}`);
  await propose.getByLabel('Title').fill(`E2E ${slot}`);
  await propose.getByLabel('Description').fill('A proposal from the web e2e test');
  await noOverflow(page);
  await propose.getByRole('button', { name: 'Propose Sidechain', exact: true }).click();
  await expect(propose).toBeHidden();
  await expect(page.getByText(`Sidechain ${slot} proposal saved`)).toBeVisible();

  const lists = page.getByRole('list', { name: /^(Pending Sidechain Proposals|Active Sidechains)$/ });
  await expect(async () => {
    execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
    await expect(lists.getByRole('button', { name: new RegExp(`^E2E ${slot}`) })).toBeVisible({ timeout: 5_000 });
  }).toPass({ timeout: 90_000 });
});

test('the Withdrawal Explorer lists the bundles of Thunder', async ({ page }) => {
  await openSidechains(page);
  await openTool(page, 'Withdrawal Explorer');
  const panel = page.getByRole('region', { name: 'Withdrawal Explorer' });
  await panel.getByRole('button', { name: /Withdrawal bundles/ }).click();
  await page.getByRole('menuitem', { name: 'Thunder' }).click();
  await expect(panel.getByRole('list', { name: 'Withdrawal bundles' }).or(panel.getByText('No withdrawal bundles for Thunder yet.'))).toBeVisible();
  await noOverflow(page);
  const ack = panel.getByRole('button', { name: 'ACK Withdrawals' });
  test.skip((await ack.count()) === 0, 'Thunder has no withdrawal bundle on this kit');
  await ack.click();
  await expect(page).toHaveURL(new RegExp(`/sidechains/withdrawal-admin\\?slot=${thunderSlot}$`));
  await expect(page.getByRole('region', { name: 'Thunder' })).toBeVisible();
});

test('the M4 Explorer opens and shows the votes of a block', async ({ page }) => {
  await openSidechains(page);
  await openTool(page, 'M4 Explorer');
  await expect(page).toHaveURL(/\/sidechains\/withdrawal-admin$/);
  await expect(page.getByRole('heading', { name: 'Withdrawal Admin' })).toBeVisible();
  await noOverflow(page);

  await page.getByRole('list', { name: 'Active Sidechains' }).getByRole('button', { name: /^Thunder/ }).click();
  await expect(page).toHaveURL(new RegExp(`/sidechains/withdrawal-admin\\?slot=${thunderSlot}$`));
  const chain = page.getByRole('region', { name: 'Thunder' });
  await expect(chain.getByRole('heading', { name: 'Vote History' })).toBeVisible();
  const blocks = page.getByRole('list', { name: 'Vote History' }).getByRole('button', { name: /^Block [\d ]+/ });
  test.skip((await blocks.count()) === 0, 'no block has M4 votes on this kit');
  const block = blocks.first();
  const name = (await block.innerText()).split('\n')[0].trim();
  await block.click();
  const panel = page.getByRole('region', { name });
  await expect(panel.getByText(/^(Upvoted|Upvote|Alarm|Abstain|No withdrawal votes recorded in this block)$/).first()).toBeVisible();
  await noOverflow(page);
});

test('the default vote saves', async ({ page }) => {
  await signIn(page);
  await page.goto('/sidechains/withdrawal-admin');
  await page.getByRole('button', { name: 'Default Vote for All Sidechains' }).click();
  const panel = page.getByRole('region', { name: 'Default Vote' });
  const choices = panel.getByRole('listbox', { name: 'Default Vote' });
  const selected = choices.locator('[aria-selected="true"]');
  await expect(selected).toHaveCount(1);
  const before = (await selected.innerText()).trim();
  const next = before === 'Abstain' ? 'Upvote Bundles from This Node' : 'Abstain';
  await noOverflow(page);

  const change = async (to: string) => {
    await choices.getByRole('button', { name: to }).click();
    await expect(choices.locator('[aria-selected="true"]')).toHaveText(to);
  };
  await change(next);
  await change(before);
});

test('Your History lists the sidechain moves of the wallet', async ({ page }) => {
  await openSidechains(page);
  await openTool(page, 'Your History');
  const panel = page.getByRole('region', { name: 'Your History' });
  const deposit = panel.getByRole('button', { name: /^Deposit to / }).first();
  await expect(deposit).toBeVisible();
  await noOverflow(page);
  await deposit.click();
  await expect(page.getByRole('heading', { name: /^Deposit of .* to$/ })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'History' })).toBeVisible();
  await noOverflow(page);
});

test('a starter shows its words', async ({ page }) => {
  await signIn(page);
  await openTab(page, 'More');
  await openTool(page, 'Starters');
  await expect(page).toHaveURL(/\/sidechains\?view=starters$/);
  const thunder = page.getByRole('list', { name: 'Layer 2' }).getByRole('button', { name: /^Thunder/ });
  await expect(thunder).toContainText('••••');
  await noOverflow(page);
  await thunder.click();

  const panel = page.getByRole('region', { name: 'Reveal Thunder' });
  await expect(panel.getByRole('button', { name: 'Reveal', exact: true })).toBeDisabled();
  await panel.getByRole('switch', { name: 'I understand that anyone with this seed phrase can steal my funds' }).getByRole('button').click();
  await panel.getByRole('switch', { name: 'I have verified this is a secure, private environment' }).getByRole('button').click();
  await panel.getByRole('button', { name: 'Reveal', exact: true }).click();
  const words = page.getByRole('region', { name: 'Thunder' });
  await expect(words.getByRole('button', { name: 'Hide' })).toBeVisible();
  await expect(words).toContainText(/(\w+\s+){11}\w+/);
});
