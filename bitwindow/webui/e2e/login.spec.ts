import { readFileSync } from 'node:fs';
import { type APIRequestContext, expect, type Page, test } from '@playwright/test';
import { isPhone, openMenuItem, openTab, openWalletItem } from './shell';

function cookieToken(): string {
  const path = process.env.WEBUI_COOKIE;
  if (!path) {
    throw new Error('Set WEBUI_COOKIE to the .auth.cookie file of drivechaind');
  }
  return readFileSync(path, 'utf8').trim();
}

type Session = { drivechaind: string; bitwindowd: string; bitwindowdUrl: string };

async function signInBoth(page: Page): Promise<Session> {
  await page.goto('/login');
  await page.getByLabel('Login token').fill(cookieToken());
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page).toHaveURL(/\/$/);
  const session: Session = await page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}'));
  expect(session.drivechaind).toMatch(/^[0-9a-f]{64}$/);
  expect(session.bitwindowd).toMatch(/^[0-9a-f]{64}$/);
  expect(session.bitwindowd).not.toBe(session.drivechaind);
  return session;
}

async function signIn(page: Page): Promise<string> {
  return (await signInBoth(page)).drivechaind;
}

function rpc(page: Page, procedure: string, token: string, headers: Record<string, string> = {}, base = '') {
  return page.request.post(`${base}/${procedure}`, {
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', ...headers },
    data: {},
  });
}

async function bitwindowdUrl(request: APIRequestContext): Promise<string> {
  return (await (await request.get('/webui-config.json')).json()).bitwindowdUrl;
}

test('the page sends a strict CSP', async ({ request }) => {
  const res = await request.get('/login');
  expect(res.status()).toBe(200);
  const csp = res.headers()['content-security-policy'];
  expect(csp).toContain("script-src 'self' 'wasm-unsafe-eval';");
  expect(csp).toContain(`connect-src 'self' ${await bitwindowdUrl(request)};`);
  expect(csp).not.toContain('unsafe-inline');
  expect(res.headers()['access-control-allow-origin']).toBeUndefined();
});

test('a page without a token goes to the login', async ({ page }) => {
  await page.goto('/');
  await expect(page).toHaveURL(/\/login$/);
});

test('drivechaind refuses a wrong token', async ({ page }) => {
  await page.goto('/login');
  await page.getByLabel('Login token').fill('0'.repeat(64));
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('drivechaind refused the token.')).toBeVisible();
  await expect(page).toHaveURL(/\/login$/);
  expect(await page.evaluate(() => sessionStorage.length + localStorage.length)).toBe(0);
});

test('the cookie token signs in to the news and the wallet shows the balance', async ({ page }) => {
  const token = cookieToken();
  const console: string[] = [];
  page.on('console', (msg) => console.push(msg.text()));
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page).toHaveURL(/\/$/);
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  if (isPhone(page)) {
    await expect(page.getByRole('main').getByText(/^\d+\.\d{4},\d{4} \w+$/).first()).toBeVisible();
  } else {
    await openTab(page, 'Activity');
    await expect(page).toHaveURL(/\/wallet$/);
    const balance = page.getByText('Balance', { exact: true });
    await expect(balance).toBeVisible();
    await expect(balance.locator('xpath=following-sibling::*[1]')).toHaveText(/^\d+\.\d{4},\d{4} \w+$/);
  }
  expect(await page.content()).not.toContain(token);
  expect(await page.evaluate(() => JSON.stringify({ ...localStorage, ...sessionStorage }))).not.toContain(token);
  expect(console.join('\n')).not.toContain(token);
});

test('the browser keeps only the session token', async ({ page }) => {
  const session = await signIn(page);
  const stored = await page.evaluate(() => JSON.stringify({ ...localStorage, ...sessionStorage }));
  expect(stored).not.toContain(cookieToken());
  expect(session).not.toBe(cookieToken());
});

test('a send runs with only the session token', async ({ page }) => {
  const session = await signIn(page);
  const { address } = await (await rpc(page, 'walletmanager.v1.WalletManagerService/GetNewAddress', session)).json();
  await page.goto('/send');
  await page.getByRole('region', { name: 'Send' }).getByLabel('To', { exact: true }).fill(address);
  await page.getByRole('region', { name: 'Send' }).getByLabel('Amount', { exact: true }).fill('0.001');
  const create = page.getByRole('region', { name: 'Send' }).getByRole('button', { name: 'Send', exact: true });
  await expect(create).toBeEnabled();
  await create.click();
  await expect(page.getByText(/^Sent .+ to/)).toBeVisible();
});

test('a seed and a raw Core call need only the session token', async ({ page }) => {
  const session = await signIn(page);
  const { activeWalletId } = await (await rpc(page, 'walletmanager.v1.WalletManagerService/ListWallets', session)).json();
  const seed = await page.request.post('/walletmanager.v1.WalletManagerService/GetWalletSeed', {
    headers: { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' },
    data: { walletId: activeWalletId },
  });
  expect(seed.status(), await seed.text()).toBe(200);
  const core = await rpc(page, 'bitcoin.bitcoind.v1alpha.BitcoinService/GetBlockchainInfo', session);
  expect(core.status()).toBe(200);
});

test('a call with no token fails', async ({ page }) => {
  await page.goto('/login');
  const res = await page.request.post('/walletmanager.v1.WalletManagerService/GetWalletSeed', {
    headers: { 'Content-Type': 'application/json' },
    data: {},
  });
  expect(res.status()).toBe(401);
});

const drivechaindCall = 'walletmanager.v1.WalletManagerService/GetWalletStatus';
const bitwindowdCall = 'bitwindowd.v1.BitwindowdService/GetSyncInfo';

test('sign out ends the session on both daemons', async ({ page }) => {
  const session = await signInBoth(page);
  const base = session.bitwindowdUrl;
  expect((await rpc(page, drivechaindCall, session.drivechaind)).status()).toBe(200);
  expect((await rpc(page, bitwindowdCall, session.bitwindowd, {}, base)).status()).toBe(200);
  await openMenuItem(page, 'Sign out');
  await expect(page).toHaveURL(/\/login$/);
  expect(await page.evaluate(() => localStorage.getItem('bitwindow.session'))).toBeNull();
  expect((await rpc(page, drivechaindCall, session.drivechaind)).status()).toBe(401);
  expect((await rpc(page, bitwindowdCall, session.bitwindowd, {}, base)).status()).toBe(401);
});

test('bitwindowd grants CORS only to the page origin', async ({ page, baseURL }) => {
  const session = await signInBoth(page);
  const base = session.bitwindowdUrl;
  const origin = new URL(baseURL ?? '').origin;
  const own = await rpc(page, bitwindowdCall, session.bitwindowd, { Origin: origin }, base);
  expect(own.status()).toBe(200);
  expect(own.headers()['access-control-allow-origin']).toBe(origin);
  const foreign = await rpc(page, bitwindowdCall, session.bitwindowd, { Origin: 'https://evil.example' }, base);
  expect(foreign.status()).toBe(403);
  expect(foreign.headers()['access-control-allow-origin']).toBeUndefined();
  const preflight = await page.request.fetch(`${base}/${bitwindowdCall}`, {
    method: 'OPTIONS',
    headers: { Origin: 'https://evil.example', 'Access-Control-Request-Method': 'POST' },
  });
  expect(preflight.headers()['access-control-allow-origin']).toBeUndefined();
});

test('bitwindowd refuses a foreign Host', async ({ page }) => {
  const session = await signInBoth(page);
  const res = await rpc(page, bitwindowdCall, session.bitwindowd, { Host: 'evil.example' }, session.bitwindowdUrl);
  expect(res.status()).toBe(403);
});

test('bitwindowd keeps cusf services from web sessions', async ({ page }) => {
  const session = await signInBoth(page);
  const res = await rpc(page, 'cusf.mainchain.v1.ValidatorService/GetChainInfo', session.bitwindowd, {}, session.bitwindowdUrl);
  expect(res.status()).toBe(403);
});

test('the wallet menu switches after the confirm', async ({ page }) => {
  const session = await signIn(page);
  const listed = await (await rpc(page, 'walletmanager.v1.WalletManagerService/ListWallets', session)).json();
  const wallets: { id: string; name: string }[] = listed.wallets;
  test.skip(wallets.length < 2, 'The drivechaind wallet file holds one wallet');
  const active = wallets.find((w) => w.id === listed.activeWalletId);
  const other = wallets.find((w) => w.id !== listed.activeWalletId);
  if (!active || !other) {
    throw new Error('no active wallet');
  }

  await openWalletItem(page, other.name);
  const dialog = page.getByRole('dialog', { name: 'Switch wallet' });
  await expect(dialog).toContainText(`BitWindow uses the wallet ${other.name}`);
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();

  await openWalletItem(page, other.name);
  await dialog.getByRole('button', { name: 'Switch wallet' }).click();
  await expect(dialog).toBeHidden();
  const after = await (await rpc(page, 'walletmanager.v1.WalletManagerService/ListWallets', session)).json();
  expect(after.activeWalletId).toBe(other.id);

  const back = await page.request.post('/walletmanager.v1.WalletManagerService/SwitchWallet', {
    headers: {
      Authorization: `Bearer ${session}`,
      'Content-Type': 'application/json',
    },
    data: { walletId: active.id },
  });
  expect(back.status()).toBe(200);
});

test('a new tab stays signed in', async ({ page, context }) => {
  const session = await signInBoth(page);
  await page.close();
  const next = await context.newPage();
  await next.goto('/');
  await expect(next.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  await expect(next).not.toHaveURL(/\/login$/);
  expect(await next.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}'))).toEqual(session);
});

test('a session removed in one tab signs out the other', async ({ page, context }) => {
  await signInBoth(page);
  const other = await context.newPage();
  await other.goto('/');
  await expect(other.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  await page.evaluate(() => localStorage.removeItem('bitwindow.session'));
  await expect(other).toHaveURL(/\/login$/);
});
