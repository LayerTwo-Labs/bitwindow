import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';
import { withChecksum } from '../src/lib/descriptor';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const walletPassword = () => env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet');
const mine = () => execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
const pay = (address: string) => execFileSync(env('WEBUI_PAY_WALLET', 'a command that pays 0.1 to $1'), [address]);

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

async function call<T>(page: Page, session: string, method: string, data: object, password?: string): Promise<T> {
  const headers: Record<string, string> = { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' };
  if (password) {
    headers['X-Wallet-Password'] = Buffer.from(password).toString('base64');
  }
  const res = await page.request.post(`/walletmanager.v1.WalletManagerService/${method}`, { headers, data });
  expect(res.status(), `${method}: ${await res.text()}`).toBe(200);
  return res.json();
}

type Wallets = { activeWalletId: string; wallets: { id: string; name: string }[] };

async function pick(page: Page, item: string) {
  await page.getByRole('button', { name: 'Wallets' }).click();
  await page.getByRole('menuitem', { name: item }).click();
}

async function newMnemonic(page: Page, session: string): Promise<string> {
  return (
    await call<{ mnemonic: string }>(page, session, 'PreviewWalletFromEntropy', {
      entropy: randomBytes(16).toString('hex'),
    })
  ).mnemonic;
}

async function balanceSats(page: Page, session: string): Promise<number> {
  return (await call<{ confirmedSats?: number }>(page, session, 'GetBalance', {})).confirmedSats ?? 0;
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => {
    const scrolls = (el: Element | null): boolean => el !== null && (['auto', 'scroll'].includes(getComputedStyle(el).overflowX) || scrolls(el.parentElement));
    return Array.from(document.querySelectorAll('main *, [role=dialog] *'))
      .filter((el) => {
        const r = el.getBoundingClientRect();
        return r.width > 0 && r.right > window.innerWidth + 1 && !scrolls(el.parentElement);
      })
      .map((el) => el.outerHTML.slice(0, 80));
  });
  expect(wide).toEqual([]);
  expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
}

async function inView(page: Page, control: Locator) {
  const box = await control.boundingBox();
  const width = page.viewportSize()?.width ?? 0;
  expect(box && box.x >= 0 && box.x + box.width <= width + 1).toBe(true);
}

async function pasteSeed(page: Page, mnemonic: string, wrongPassword = false) {
  await page.getByRole('button', { name: 'Paste seed phrase' }).click();
  await page.getByLabel('Word 1', { exact: true }).fill(mnemonic);
  await expect(page.getByText('Valid checksum')).toBeVisible();
  if (wrongPassword) {
    await page.getByLabel('Wallet password').fill('wrong password');
    await page.getByRole('button', { name: 'Create Wallet' }).click();
    await expect(page.getByText(/wrong wallet password/)).toBeVisible();
  }
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Create Wallet' }).click();
  await expect(page.getByRole('heading', { name: 'Set up your wallet' })).toBeVisible();
}

test('the wizard makes a 2-of-3 wallet that receives and spends', async ({ page }) => {
  test.setTimeout(180_000);
  const session = await signIn(page);
  const before = (await call<Wallets>(page, session, 'ListWallets', {})).activeWalletId;
  const [seed1, seed2, seed3] = [await newMnemonic(page, session), await newMnemonic(page, session), await newMnemonic(page, session)];
  const third = await call<{ xpub: string; fingerprint: string; originPath: string }>(
    page,
    session,
    'DeriveKeystore',
    { mnemonic: seed3, scriptType: 'wsh', multisig: true },
    walletPassword(),
  );

  try {
    await pick(page, 'Create new wallet');
    await expect(page.getByRole('heading', { name: 'Set up your wallet' })).toBeVisible();
    await page.getByRole('button', { name: 'Add a key' }).click();
    await page.getByRole('button', { name: 'Add a key' }).click();
    await expect(page.getByText('Require 2 signatures to move funds, out of 3 keys total')).toBeVisible();
    await noOverflow(page);

    await page.getByRole('tab', { name: 'Key 1' }).click();
    await pasteSeed(page, seed1, true);
    await expect(page.getByText('On disk (can sign)')).toBeVisible();
    await page.getByRole('tab', { name: 'Key 2' }).click();
    await pasteSeed(page, seed2);
    await page.getByRole('tab', { name: 'Key 3' }).click();
    await page.getByRole('button', { name: 'xPub/ Watch Only' }).click();
    let dialog = page.getByRole('dialog', { name: 'Paste extended public key' });
    await dialog.getByLabel('Extended public key').fill(`[${third.fingerprint}/${third.originPath}]${third.xpub}`);
    await dialog.getByRole('button', { name: 'Add' }).click();
    await expect(dialog).toBeHidden();
    await expect(page.getByText('Watch-only')).toBeVisible();

    await page.getByRole('button', { name: 'View Descriptor / Open Wallet Settings' }).click();
    await expect(page.getByLabel('Descriptor')).toHaveValue(/^wsh\(sortedmulti\(2,/);
    await noOverflow(page);
    await page.getByLabel('Wallet password').fill('wrong password');
    await page.getByRole('button', { name: 'Next' }).click();
    await expect(page.getByText(/wrong wallet password/)).toBeVisible();
    await page.getByLabel('Wallet password').fill(walletPassword());
    await page.getByRole('button', { name: 'Next' }).click();

    dialog = page.getByRole('dialog', { name: 'Multisig wallet created' });
    await expect(dialog.getByText(/^wsh\(sortedmulti\(2,.*#[a-z0-9]{8}$/).first()).toBeVisible({ timeout: 30_000 });
    await noOverflow(page);
    await dialog.getByRole('button', { name: 'Done' }).click();
    await expect(page).toHaveURL(/\/$/);
    const made = (await call<Wallets>(page, session, 'ListWallets', {})).activeWalletId;
    expect(made).not.toBe(before);

    const { address } = await call<{ address: string }>(page, session, 'GetNewAddress', {});
    pay(address);
    mine();
    await expect.poll(() => balanceSats(page, session), { timeout: 60_000 }).toBe(10_000_000);

    const back = (await call<{ address: string }>(page, session, 'GetNewAddress', { walletId: before })).address;
    await page.goto('/send');
    await page.getByLabel('Address 1').fill(back);
    await page.getByLabel('Amount 1').fill('0.05');
    await page.getByLabel('Wallet password').fill(walletPassword());
    await page.getByRole('button', { name: 'Create Transaction' }).click();
    await expect(page.getByText(/^Sent\. TXID/)).toBeVisible({ timeout: 30_000 });
    mine();
    await expect.poll(() => balanceSats(page, session), { timeout: 60_000 }).toBeLessThan(5_000_000);
  } finally {
    await call(page, session, 'SwitchWallet', { walletId: before }, walletPassword());
  }
});

test('a public descriptor imports as a watch-only wallet with its balance', async ({ page }) => {
  test.setTimeout(120_000);
  const session = await signIn(page);
  const before = (await call<Wallets>(page, session, 'ListWallets', {})).activeWalletId;
  const key = await call<{ xpub: string; fingerprint: string; originPath: string }>(
    page,
    session,
    'DeriveKeystore',
    { mnemonic: await newMnemonic(page, session), scriptType: 'native-segwit' },
    walletPassword(),
  );
  const descriptor = withChecksum(`wpkh([${key.fingerprint}/${key.originPath}]${key.xpub}/0/*)`);
  const typo = descriptor.replace(/#(.)/, (_, c: string) => `#${c === 'q' ? 'p' : 'q'}`);

  try {
    await pick(page, 'Import descriptor');
    const dialog = page.getByRole('dialog', { name: 'Import descriptor' });
    await dialog.getByLabel('Descriptor').fill(typo);
    await dialog.getByLabel('Wallet password').fill(walletPassword());
    await dialog.getByRole('button', { name: 'Import', exact: true }).click();
    await expect(dialog.getByText('The descriptor checksum is wrong. Check the descriptor for a typo.')).toBeVisible();
    await noOverflow(page);
    await inView(page, dialog.getByRole('button', { name: 'Import file' }));

    await dialog.getByLabel('Descriptor').fill(descriptor);
    await dialog.getByLabel('Wallet password').fill('wrong password');
    await dialog.getByRole('button', { name: 'Import', exact: true }).click();
    await expect(dialog.getByText(/wrong wallet password/)).toBeVisible();
    await dialog.getByLabel('Wallet password').fill(walletPassword());
    await dialog.getByRole('button', { name: 'Import', exact: true }).click();
    await expect(dialog).toBeHidden({ timeout: 30_000 });

    const wallets = await call<Wallets>(page, session, 'ListWallets', {});
    expect(wallets.activeWalletId).not.toBe(before);
    expect(wallets.wallets.map((w) => w.id)).toContain(before);
    const { address } = await call<{ address: string }>(page, session, 'GetNewAddress', {});
    pay(address);
    mine();
    await expect.poll(() => balanceSats(page, session), { timeout: 60_000 }).toBe(10_000_000);
    await expect(page.getByText('0.1000,0000').first()).toBeVisible({ timeout: 30_000 });
  } finally {
    await call(page, session, 'SwitchWallet', { walletId: before }, walletPassword());
  }
});

test('the wizard fits the screen and every control is in view', async ({ page }) => {
  await signIn(page);
  await page.goto('/wallet/create');
  await expect(page.getByRole('heading', { name: 'Set up your wallet' })).toBeVisible();
  await page.getByRole('button', { name: 'Add a key' }).click();
  await page.getByRole('button', { name: 'View Descriptor / Open Wallet Settings' }).click();
  await noOverflow(page);
  for (const name of ['Generate new seed', 'Paste seed phrase', 'xPub/ Watch Only', 'Scan QR', 'Restore backup', 'Next']) {
    await inView(page, page.getByRole('button', { name }));
  }
  await page.getByRole('button', { name: 'Key menu' }).click();
  await page.getByRole('menuitem', { name: 'Delete key' }).click();
  await expect(page.getByRole('tab')).toHaveCount(1);
  await expect(page.getByText(/out of \d+ keys? total/)).toBeHidden();
});
