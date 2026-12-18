import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const walletPassword = () => env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet');
const thunderSlot = 9;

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

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

/** Submits [dialog] with a wrong password, then with the right one. */
async function wrongThenRight(dialog: Locator, button: string, error: RegExp) {
  await dialog.getByLabel('Wallet password').fill('not the password');
  await dialog.getByRole('button', { name: button, exact: true }).click();
  await expect(dialog.getByText(error)).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: button, exact: true }).click();
}

test('a sidechain proposal needs the wallet password and goes into a block', async ({ page }) => {
  test.setTimeout(120_000);
  const slot = 200 + (Date.now() % 50);
  await openSidechains(page);
  await page.getByRole('button', { name: 'Add / Remove' }).click();
  const activation = page.getByRole('dialog', { name: 'Sidechain Activation' });
  await expect(activation.getByRole('table', { name: 'Active sidechains' })).toContainText('Thunder');
  await activation.getByRole('button', { name: 'Propose New Sidechain' }).click();

  const propose = page.getByRole('dialog', { name: 'Propose Sidechain' });
  await propose.getByLabel('Slot #').fill(`${slot}`);
  await propose.getByLabel('Title').fill(`E2E ${slot}`);
  await propose.getByLabel('Description').fill('A proposal from the web e2e test');
  await noOverflow(page);
  await wrongThenRight(propose, 'Propose Sidechain', /Failed to propose sidechain: wrong wallet password/);
  await expect(propose).toBeHidden();
  await expect(activation.getByText(`Sidechain ${slot} proposal saved`)).toBeVisible();

  const tables = activation.getByRole('table', { name: /^(Pending sidechain proposals|Active sidechains)$/ });
  await expect(async () => {
    execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
    await expect(tables.getByRole('row').filter({ hasText: `E2E ${slot}` })).toBeVisible({ timeout: 5_000 });
  }).toPass({ timeout: 90_000 });
});

test('See Withdrawals lists the bundles of Thunder', async ({ page }) => {
  await openSidechains(page);
  await page.getByRole('tab', { name: 'See Withdrawals' }).click();
  await page
    .getByRole('table', { name: 'Sidechain slots' })
    .getByRole('row')
    .filter({ hasText: new RegExp(`^\\s*${thunderSlot}:`) })
    .click();
  const scope = (page.viewportSize()?.width ?? 1280) < 640 ? page.getByRole('dialog') : page.getByRole('main');
  await expect(scope.getByText('Double-click for details')).toBeVisible();
  await expect(scope.getByRole('table', { name: /withdraw/i })).toBeVisible();
  await noOverflow(page);
  await scope.getByRole('button', { name: 'ACK Withdrawals' }).click();
  await expect(page).toHaveURL(new RegExp(`/sidechains/withdrawal-admin\\?slot=${thunderSlot}$`));
  await expect(page.getByRole('heading', { name: 'Pending Withdrawals' })).toBeVisible();
});

test('the M4 Explorer opens from the menu and shows the votes of a block', async ({ page }) => {
  await signIn(page);
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'M4 Explorer' }).click();
  await expect(page).toHaveURL(/\/sidechains\/withdrawal-admin$/);
  await expect(page.getByText('Select a sidechain from the list')).toBeVisible();
  await noOverflow(page);

  await page.getByRole('table', { name: 'Active sidechains' }).getByRole('row', { name: /Thunder/ }).click();
  await expect(page).toHaveURL(new RegExp(`/sidechains/withdrawal-admin\\?slot=${thunderSlot}$`));
  await expect(page.getByRole('heading', { name: 'Pending Withdrawals' })).toBeVisible();
  const block = page.getByRole('button', { name: /^Block #\d+/ }).first();
  await expect(block).toContainText(/vote\(s\)|No votes for this sidechain/);
  await block.click();
  await expect(block).toHaveAttribute('aria-expanded', 'true');
  await expect(
    block.locator('xpath=..').getByText(/^(Upvote|Alarm|Abstain|No withdrawal votes recorded in this block)$/).first(),
  ).toBeVisible();
  await noOverflow(page);
});

test('the default vote needs the wallet password', async ({ page }) => {
  await signIn(page);
  await page.goto(`/sidechains/withdrawal-admin?slot=${thunderSlot}`);
  const vote = page.getByRole('button', { name: 'Default vote' });
  await expect(vote).not.toHaveText('…');
  const before = (await vote.innerText()).trim();
  const next = before === 'Abstain' ? 'Upvote bundles from this node' : 'Abstain';
  await expect(page.getByRole('heading', { name: 'Vote History' })).toBeVisible();
  await noOverflow(page);

  const change = async (to: string) => {
    await vote.click();
    await page.getByRole('menuitem', { name: to }).click();
    const dialog = page.getByRole('dialog', { name: `Default vote: ${to}` });
    await wrongThenRight(dialog, 'Set', /Could not set the default vote: wrong wallet password/);
    await expect(dialog).toBeHidden();
    await expect(vote).toHaveText(to);
  };
  await change(next);
  await change(before);
});

test('Activity lists the sidechain moves of the wallet', async ({ page }) => {
  await openSidechains(page);
  await page.getByRole('tab', { name: 'Activity' }).click();
  const table = page.getByRole('table', { name: 'Sidechain activity' });
  const deposit = table.getByRole('row').filter({ hasText: /Deposit to / }).first();
  await expect(deposit).toBeVisible();
  await noOverflow(page);
  await deposit.click();
  await expect(page.getByText('Progress', { exact: true })).toBeVisible();
  await expect(page.getByText('You cannot cancel a deposit.')).toBeVisible();
  await noOverflow(page);
});

test('a starter shows its words only with the wallet password', async ({ page }) => {
  await openSidechains(page);
  await page.getByRole('tab', { name: 'Starters' }).click();
  const table = page.getByRole('table', { name: 'Starters' });
  const thunder = table.getByRole('row').filter({ hasText: /^\s*Thunder/ });
  await expect(thunder).toContainText('••••');
  await noOverflow(page);
  await thunder.getByRole('button', { name: 'Thunder menu' }).click();
  await page.getByRole('menuitem', { name: 'Reveal' }).click();

  const dialog = page.getByRole('dialog', { name: 'Reveal Seed Phrase' });
  await expect(dialog.getByRole('button', { name: 'Reveal Seed Phrase' })).toBeDisabled();
  await dialog.getByLabel('I understand that anyone with this seed phrase can steal my funds').check();
  await dialog.getByLabel('I have verified this is a secure, private environment').check();
  await wrongThenRight(dialog, 'Reveal Seed Phrase', /wrong wallet password/);
  await expect(dialog).toBeHidden();
  await expect(thunder).not.toContainText('••••');
  await expect(thunder).toContainText(/^\s*Thunder\s*(\w+\s+){11}\w+/);
});
