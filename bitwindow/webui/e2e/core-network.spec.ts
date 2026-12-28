import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

const conf = (method: string) => `orchestrator.v1.BitcoinConfService/${method}`;

async function post(page: Page, session: string, path: string) {
  return page.request.post(`/${path}`, {
    headers: { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' },
    data: {},
  });
}

type NetworkInfo = { network?: string; hasPrivateConf?: boolean; signetChallenge?: string; addnodes?: string[]; connectPeers?: string[] };

async function networkInfo(page: Page, session: string): Promise<NetworkInfo> {
  const res = await post(page, session, conf('GetBitcoinNetworkInfo'));
  expect(res.status(), await res.text()).toBe(200);
  return res.json();
}

async function noOverflow(page: Page) {
  const scroll = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(scroll).toBe(0);
}

test('the Core network read holds no secret', async ({ page }) => {
  const session = await signIn(page);
  const res = await post(page, session, conf('GetBitcoinNetworkInfo'));
  expect(res.status()).toBe(200);
  const text = await res.text();
  const body = JSON.parse(text) as Record<string, unknown>;
  for (const key of Object.keys(body)) {
    expect(['network', 'hasPrivateConf', 'signetChallenge', 'addnodes', 'connectPeers']).toContain(key);
  }
  expect(text).not.toMatch(/rpcuser|rpcpassword|rpcauth|datadir|cookie/i);

  const full = await post(page, session, conf('GetBitcoinConfig'));
  expect(full.status()).toBe(200);
});

test('a send links the transaction to the explorer', async ({ page }) => {
  const session = await signIn(page);
  const address = (
    (await (
      await page.request.post('/walletmanager.v1.WalletManagerService/GetNewAddress', {
        headers: { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' },
        data: {},
      })
    ).json()) as { address: string }
  ).address;
  await page.goto('/send');
  await page.getByRole('region', { name: 'Send' }).getByLabel('To', { exact: true }).fill(address);
  await page.getByRole('region', { name: 'Send' }).getByLabel('Amount', { exact: true }).fill('0.0001');
  const create = page.getByRole('region', { name: 'Send' }).getByRole('button', { name: 'Send', exact: true });
  await expect(create).toBeEnabled({ timeout: 30_000 });
  await create.click();
  const link = page
    .getByRole('status')
    .filter({ hasText: /Transaction sent/ })
    .getByRole('link', { name: 'View transaction' });
  await expect(link).toBeVisible({ timeout: 30_000 });
  expect(await link.getAttribute('href')).toMatch(/^https:\/\/[a-z0-9.-]+\/tx\/[0-9a-f]{64}$/);
  expect(await link.getAttribute('target')).toBe('_blank');
  await noOverflow(page);
});

test('a receive address opens in the explorer', async ({ page }) => {
  await signIn(page);
  await page.goto('/receive?view=addresses');
  await page.getByRole('list', { name: 'Addresses' }).getByRole('listitem').first().click();
  const popup = page.waitForEvent('popup');
  await page.getByRole('button', { name: 'View on mempool.space' }).click();
  const opened = await popup;
  expect(opened.url()).toMatch(/^https:\/\/[a-z0-9.-]+\/address\/[a-z0-9]+$/);
  await opened.close();
});

test('the Mining tab of signet names the signing server', async ({ page }) => {
  const session = await signIn(page);
  const info = await networkInfo(page, session);
  test.skip(info.network !== 'signet', 'needs a signet node');
  await page.goto('/mining');
  await expect(page.getByRole('heading', { name: 'Signet' })).toBeVisible();
  const server = info.addnodes?.at(-1) ?? 'an unknown server';
  await expect(page.getByText(`Mining is done by a server located at ${server}`)).toBeVisible();
  await expect(page).toHaveURL(/\/mining$/);
  await noOverflow(page);
});
