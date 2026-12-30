import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';
import { withChecksum } from '../src/lib/descriptor';
import { openWalletItem } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const mine = () => execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
const pay = (address: string) => execFileSync(env('WEBUI_PAY_WALLET', 'a command that pays 0.1 to $1'), [address]);

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

async function call<T>(page: Page, session: string, method: string, data: object): Promise<T> {
  const headers: Record<string, string> = { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' };
  const res = await page.request.post(`/walletmanager.v1.WalletManagerService/${method}`, { headers, data });
  expect(res.status(), `${method}: ${await res.text()}`).toBe(200);
  return res.json();
}

type Wallets = { activeWalletId: string; wallets: { id: string; name: string }[] };

async function pick(page: Page, item: string) {
  await openWalletItem(page, item);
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

async function pasteSeed(page: Page, key: string, mnemonic: string) {
  await page.getByRole('button', { name: `${key} No key yet` }).click();
  await page.getByRole('button', { name: 'Paste Seed Phrase', exact: true }).click();
  await page.getByLabel('Word 1', { exact: true }).fill(mnemonic);
  await expect(page.getByText('Valid checksum')).toBeVisible();
  await page.getByRole('button', { name: 'Continue', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'Multisig', exact: true })).toBeVisible();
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
  );

  try {
    await pick(page, 'Create new wallet');
    await expect(page.getByRole('heading', { name: 'Add a Wallet' })).toBeVisible();
    await page.getByRole('button', { name: 'Multisig Several keys control the coins' }).click();
    await page.getByRole('button', { name: 'Add a Key' }).click();
    await expect(page.getByRole('button', { name: 'Signatures to Move Funds' })).toHaveText('2 of 3');
    await noOverflow(page);

    await pasteSeed(page, 'Key 1', seed1);
    await expect(page.getByRole('button', { name: 'Key 1 On disk (can sign)' })).toBeVisible();
    await pasteSeed(page, 'Key 2', seed2);
    await page.getByRole('button', { name: 'Key 3 No key yet' }).click();
    await page.getByRole('button', { name: 'xPub / Watch-Only Paste an extended public key' }).click();
    await page.getByLabel('Extended Public Key', { exact: true }).fill(`[${third.fingerprint}/${third.originPath}]${third.xpub}`);
    await page.getByRole('button', { name: 'Add', exact: true }).click();
    await expect(page.getByRole('button', { name: 'Key 3 Watch-only' })).toBeVisible();

    await page.getByRole('button', { name: 'Wallet Settings Descriptor, address type and provider' }).click();
    await expect(page.getByLabel('Descriptor')).toHaveValue(/^wsh\(sortedmulti\(2,/);
    await noOverflow(page);
    await page.getByRole('button', { name: 'Back' }).click();
    await page.getByRole('button', { name: 'Create Wallet' }).click();

    const done = page.getByRole('region', { name: 'Multisig Wallet Created' });
    await expect(done.getByText(/^wsh\(sortedmulti\(2,.*#[a-z0-9]{8}$/).first()).toBeVisible({ timeout: 30_000 });
    await noOverflow(page);
    await done.getByRole('button', { name: 'Done' }).click();
    await expect(page).toHaveURL(/\/$/);
    const made = (await call<Wallets>(page, session, 'ListWallets', {})).activeWalletId;
    expect(made).not.toBe(before);

    const { address } = await call<{ address: string }>(page, session, 'GetNewAddress', {});
    pay(address);
    mine();
    await expect.poll(() => balanceSats(page, session), { timeout: 60_000 }).toBe(10_000_000);

    const back = (await call<{ address: string }>(page, session, 'GetNewAddress', { walletId: before })).address;
    await page.goto('/send');
    await page.getByRole('region', { name: 'Send' }).getByLabel('To', { exact: true }).fill(back);
    await page.getByRole('region', { name: 'Send' }).getByLabel('Amount', { exact: true }).fill('0.05');
    await page.getByRole('region', { name: 'Send' }).getByRole('button', { name: 'Send', exact: true }).click();
    await expect(page.getByText(/^Sent .+ to/)).toBeVisible({ timeout: 30_000 });
    mine();
    await expect.poll(() => balanceSats(page, session), { timeout: 60_000 }).toBeLessThan(5_000_000);
  } finally {
    await call(page, session, 'SwitchWallet', { walletId: before });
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
  );
  const descriptor = withChecksum(`wpkh([${key.fingerprint}/${key.originPath}]${key.xpub}/0/*)`);
  const typo = descriptor.replace(/#(.)/, (_, c: string) => `#${c === 'q' ? 'p' : 'q'}`);

  try {
    await pick(page, 'Import descriptor');
    const dialog = page.getByRole('region', { name: 'Import Descriptor' });
    await dialog.getByLabel('Descriptor').fill(typo);
    await dialog.getByRole('button', { name: 'Import', exact: true }).click();
    await expect(dialog.getByText('The descriptor checksum is wrong. Check the descriptor for a typo.')).toBeVisible();
    await noOverflow(page);
    await inView(page, dialog.getByRole('button', { name: /^Import File/ }));

    await dialog.getByLabel('Descriptor').fill(descriptor);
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
    await call(page, session, 'SwitchWallet', { walletId: before });
  }
});

test('the wizard fits the screen and every control is in view', async ({ page }) => {
  await signIn(page);
  await page.goto('/wallet/create');
  await expect(page.getByRole('heading', { name: 'Add a Wallet' })).toBeVisible();
  await page.getByRole('button', { name: 'Multisig Several keys control the coins' }).click();
  await noOverflow(page);
  await inView(page, page.getByRole('button', { name: 'Create Wallet' }));
  await page.getByRole('button', { name: 'Key 2 No key yet' }).click();
  await noOverflow(page);
  for (const name of ['Generate New Seed', 'Paste Seed Phrase', 'Delete Key']) {
    await inView(page, page.getByRole('button', { name, exact: true }));
  }
  await page.getByRole('button', { name: 'Delete Key', exact: true }).click();
  await expect(page.getByRole('button', { name: /^Key 2 / })).toHaveCount(0);
});
