import { readFileSync } from 'node:fs';
import { type APIRequestContext, expect, type Page, test } from '@playwright/test';
import { openMenuItem } from './shell';

function cookieToken(): string {
  const path = process.env.WEBUI_COOKIE;
  if (!path) {
    throw new Error('Set WEBUI_COOKIE to the .auth.cookie file of drivechaind');
  }
  return readFileSync(path, 'utf8').trim();
}

function walletPassword(): string {
  const password = process.env.WEBUI_WALLET_PASSWORD;
  if (!password) {
    throw new Error('Set WEBUI_WALLET_PASSWORD to the password of the drivechaind wallet');
  }
  return password;
}

type Session = { drivechaind: string; bitwindowd: string; bitwindowdUrl: string };

async function signInBoth(page: Page): Promise<Session> {
  await page.goto('/login');
  await page.getByLabel('Login token').fill(cookieToken());
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page).toHaveURL(/\/$/);
  const session: Session = await page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}'));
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
  expect(csp).toContain("script-src 'self' 'sha256-");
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
  await page.getByRole('link', { name: 'Send/Receive' }).click();
  await expect(page).toHaveURL(/\/wallet$/);
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  await expect(page.getByText(/^\d+\.\d{4},\d{4} (ECX|BTC)$/).first()).toBeVisible();
  expect(await page.content()).not.toContain(token);
  expect(await page.evaluate(() => localStorage.length)).toBe(0);
  expect(console.join('\n')).not.toContain(token);
});

test('the browser keeps only the session token', async ({ page }) => {
  const session = await signIn(page);
  const stored = await page.evaluate(() => JSON.stringify({ ...sessionStorage }));
  expect(stored).not.toContain(cookieToken());
  expect(session).not.toBe(cookieToken());
});

test('a send needs the wallet password', async ({ page }) => {
  const session = await signIn(page);
  const { address } = await (await rpc(page, 'walletmanager.v1.WalletManagerService/GetNewAddress', session)).json();
  await page.goto('/send');
  await page.getByLabel('Address 1').fill(address);
  await page.getByLabel('Amount 1').fill('0.001');
  const create = page.getByRole('button', { name: 'Create Transaction' });
  await expect(create).toBeEnabled();
  await create.click();
  await expect(page.getByText('enter the wallet password')).toBeVisible();

  await page.getByLabel('Wallet password').fill('wrong password');
  await create.click();
  await expect(page.getByText('wrong wallet password')).toBeVisible();
  await expect(page.getByLabel('Wallet password')).toHaveValue('');

  await page.getByLabel('Wallet password').fill(walletPassword());
  await create.click();
  await expect(page.getByText(/^Sent\. TXID/)).toBeVisible();
  await expect(page.getByLabel('Wallet password')).toHaveValue('');
});

test('a seed and a raw Core call need the wallet password', async ({ page }) => {
  const session = await signIn(page);
  const res = await rpc(page, 'walletmanager.v1.WalletManagerService/GetWalletSeed', session, {
    'X-Wallet-Password': Buffer.from('wrong password').toString('base64'),
  });
  expect(res.status()).toBe(403);
  const core = await rpc(page, 'bitcoin.bitcoind.v1alpha.BitcoinService/GetBlockchainInfo', session);
  expect(core.status()).toBe(403);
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
  expect(await page.evaluate(() => sessionStorage.length)).toBe(0);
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

test('a wallet switch needs the wallet password', async ({ page }) => {
  const session = await signIn(page);
  const res = await page.request.post('/walletmanager.v1.WalletManagerService/SwitchWallet', {
    headers: { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' },
    data: { walletId: 'x', dataDir: '/tmp/x\nblocknotify=touch /tmp/x' },
  });
  expect(res.status()).toBe(403);
});

test('the wallet menu switches after the password', async ({ page }) => {
  const session = await signIn(page);
  const listed = await (await rpc(page, 'walletmanager.v1.WalletManagerService/ListWallets', session)).json();
  const wallets: { id: string; name: string }[] = listed.wallets;
  test.skip(wallets.length < 2, 'The drivechaind wallet file holds one wallet');
  const active = wallets.find((w) => w.id === listed.activeWalletId);
  const other = wallets.find((w) => w.id !== listed.activeWalletId);
  if (!active || !other) {
    throw new Error('no active wallet');
  }

  await page.getByRole('button', { name: 'Wallets' }).click();
  await page.getByRole('menuitem', { name: other.name, exact: true }).click();
  const dialog = page.getByRole('dialog', { name: 'Switch wallet' });
  await expect(dialog).toContainText(`BitWindow uses the wallet ${other.name}`);
  await expect(dialog.getByLabel('Wallet password')).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();

  await page.getByRole('button', { name: 'Wallets' }).click();
  await page.getByRole('menuitem', { name: other.name, exact: true }).click();
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Switch wallet' }).click();
  await expect(dialog.getByText('wrong wallet password')).toBeVisible();

  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Switch wallet' }).click();
  await expect(dialog).toBeHidden();
  const after = await (await rpc(page, 'walletmanager.v1.WalletManagerService/ListWallets', session)).json();
  expect(after.activeWalletId).toBe(other.id);

  const back = await page.request.post('/walletmanager.v1.WalletManagerService/SwitchWallet', {
    headers: {
      Authorization: `Bearer ${session}`,
      'Content-Type': 'application/json',
      'X-Wallet-Password': Buffer.from(walletPassword()).toString('base64'),
    },
    data: { walletId: active.id },
  });
  expect(back.status()).toBe(200);
});
