import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

async function openTruthcoin(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  await page.goto('/chain?name=truthcoin');
}

/** Opens a Truthcoin page from the More page of the chain. */
async function openPage(page: Page, name: string) {
  await page.goto('/chain?name=truthcoin&tab=more');
  await page.getByRole('region', { name: 'Truthcoin' }).getByRole('button', { name, exact: true }).click();
  await expect(page.getByRole('heading', { name, exact: true })).toBeVisible();
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

test('a ballot seals after the confirm', async ({ page, isMobile }, info) => {
  test.setTimeout(120_000);
  await openTruthcoin(page);
  await openPage(page, 'Voting');
  await expect(page).toHaveURL(/tab=voting/);
  const ballot = page.getByRole('region', { name: 'Your Ballot' });
  if (isMobile) {
    await page.getByRole('button', { name: /^Your Ballot/ }).click();
  }
  await expect(ballot).toBeVisible();
  const voter = ballot.getByRole('button', { name: /^Vote as / });
  if (await voter.isVisible()) {
    await voter.click();
    const items = page.getByRole('menuitem');
    await items.nth((info.project.name.length + Date.now()) % (await items.count())).click();
  }
  await page.getByRole('button', { name: /Waits for your answer/ }).first().click();
  const answer = page.getByRole('region', { name: 'Your Answer' });
  await answer.getByRole('option').first().getByRole('button').click();
  await answer.getByRole('button', { name: 'Back' }).click();
  await ballot.getByRole('button', { name: 'Rest Inconclusive' }).click();
  await noOverflow(page);
  await ballot.getByRole('button', { name: 'Submit Ballot' }).click();
  await page.getByRole('region', { name: 'Submit Ballot' }).getByRole('button', { name: 'Confirm Submit' }).click();
  await expect(page.getByText(/Ballot sealed|already sealed a ballot/).first()).toBeVisible();
});

test('a private key import checks the key before it asks the node', async ({ page }) => {
  await openTruthcoin(page);
  await openPage(page, 'Portfolio');
  await page.getByRole('button', { name: /^Import Private Key/ }).click();
  const dialog = page.getByRole('region', { name: 'Import Private Key' });
  await dialog.getByLabel('Private Key').fill('ab');
  await expect(dialog.getByText('A key is 64 characters long. This one is 2.')).toBeVisible();
  await noOverflow(page);
});

test('the create and channel tabs open', async ({ page }) => {
  await openTruthcoin(page);
  await openPage(page, 'Markets');
  await page.getByRole('button', { name: 'Create market' }).first().click();
  await expect(page).toHaveURL(/tab=create/);
  await expect(page.getByLabel('Title', { exact: true })).toBeVisible();
  await noOverflow(page);
  await openPage(page, 'Channels');
  await noOverflow(page);
});
