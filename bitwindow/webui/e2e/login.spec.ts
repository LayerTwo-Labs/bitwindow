import { readFileSync } from 'node:fs';
import { expect, test, type Page } from '@playwright/test';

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

async function signIn(page: Page): Promise<string> {
  await page.goto('/login');
  await page.getByLabel('Login token').fill(cookieToken());
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page).toHaveURL(/\/$/);
  const session = await page.evaluate(() => sessionStorage.getItem('bitwindow.session'));
  expect(session).toMatch(/^[0-9a-f]{64}$/);
  return session ?? '';
}

function rpc(page: Page, procedure: string, token: string, headers: Record<string, string> = {}) {
  return page.request.post(`/${procedure}`, {
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', ...headers },
    data: {},
  });
}

test('the page sends a strict CSP', async ({ request }) => {
  const res = await request.get('/login');
  expect(res.status()).toBe(200);
  const csp = res.headers()['content-security-policy'];
  expect(csp).toContain("script-src 'self' 'sha256-");
  expect(csp).toContain("connect-src 'self'");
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

test('the cookie token signs in and shows the balance', async ({ page }) => {
  const token = cookieToken();
  const console: string[] = [];
  page.on('console', (msg) => console.push(msg.text()));
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page).toHaveURL(/\/$/);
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

test('sign out ends the session on drivechaind', async ({ page }) => {
  const session = await signIn(page);
  expect((await rpc(page, 'walletmanager.v1.WalletManagerService/GetWalletStatus', session)).status()).toBe(200);
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByText('Sign out').click();
  await expect(page).toHaveURL(/\/login$/);
  expect(await page.evaluate(() => sessionStorage.length)).toBe(0);
  expect((await rpc(page, 'walletmanager.v1.WalletManagerService/GetWalletStatus', session)).status()).toBe(401);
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
