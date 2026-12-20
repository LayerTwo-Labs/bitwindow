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
const mine = () => execFileSync(env('WEBUI_MINE', 'a command that mines one block'));

type Session = { drivechaind: string; bitwindowd: string; bitwindowdUrl: string };
type Entry = { id: string; label?: string; address: string; direction: string };

async function signIn(page: Page): Promise<Session> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}'));
}

async function call<T>(page: Page, url: string, token: string, data: object, sensitive = false): Promise<T> {
  const headers: Record<string, string> = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
  if (sensitive) {
    headers['X-Wallet-Password'] = Buffer.from(walletPassword()).toString('base64');
  }
  const res = await page.request.post(url, { headers, data });
  expect(res.status(), `${url}: ${await res.text()}`).toBe(200);
  return res.json();
}

const book = (page: Page, s: Session, method: string, data: object = {}, sensitive = false) =>
  call<{ entries?: Entry[] }>(page, `${s.bitwindowdUrl}/bitwindowd.v1.BitwindowdService/${method}`, s.bitwindowd, data, sensitive);
const wallet = <T>(page: Page, s: Session, method: string, data: object = {}, sensitive = false) =>
  call<T>(page, `/walletmanager.v1.WalletManagerService/${method}`, s.drivechaind, data, sensitive);

async function entries(page: Page, s: Session): Promise<Entry[]> {
  return (await book(page, s, 'ListAddressBook')).entries ?? [];
}

async function deleteEntries(page: Page, s: Session, match: (e: Entry) => boolean) {
  for (const e of (await entries(page, s)).filter(match)) {
    await book(page, s, 'DeleteAddressBookEntry', { id: e.id }, true);
  }
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() =>
    Array.from(document.querySelectorAll('main *, [role=dialog] *'))
      .filter((el) => {
        const r = el.getBoundingClientRect();
        return r.width > 0 && r.right > window.innerWidth + 1 && !el.closest('[role=table]');
      })
      .map((el) => el.outerHTML.slice(0, 80)),
  );
  expect(wide).toEqual([]);
}

test('a payment request saves its label and the BIP47 entry, and the paid row shows the label', async ({
  page,
}, info) => {
  const session = await signIn(page);
  const wallets = await wallet<{ activeWalletId: string; wallets: { id: string; bip47PaymentCode?: string }[] }>(
    page,
    session,
    'ListWallets',
  );
  const payCode = wallets.wallets.find((w) => w.id === wallets.activeWalletId)?.bip47PaymentCode ?? '';
  const address = (await wallet<{ address: string }>(page, session, 'GetNewAddress')).address;
  const label = `Rent ${info.project.name} ${Date.now()}`;
  const message = 'Pay 50% & thanks';
  await deleteEntries(page, session, (e) => e.direction === 'DIRECTION_RECEIVE' && [address, payCode].includes(e.address));
  try {
    await page.goto('/receive');
    await expect(page.locator('main').getByText(address, { exact: true }).first()).toBeVisible();
    await page.getByLabel('Amount', { exact: true }).fill('0.0015');
    await page.getByLabel('Label', { exact: true }).fill(label);
    await page.getByLabel('Message', { exact: true }).fill(message);
    const uri = `bitcoin:${address}?amount=0.0015&label=${encodeURIComponent(label)}&message=Pay%2050%25%20%26%20thanks`;
    await expect(page.getByTestId('payment-request')).toHaveText(uri);
    await noOverflow(page);

    await page.getByLabel('Amount', { exact: true }).fill('0');
    await expect(page.getByText('Enter an amount above zero, or leave the field empty')).toBeVisible();
    await expect(page.getByTestId('payment-request')).toHaveCount(0);
    await page.getByLabel('Amount', { exact: true }).fill('0.0015');
    await expect(page.getByTestId('payment-request')).toHaveText(uri);

    await page.getByLabel('Label', { exact: true }).press('Enter');
    const dialog = page.getByRole('dialog', { name: 'Add Label' });
    await expect(dialog.getByLabel('Label', { exact: true })).toHaveValue(label);
    await dialog.getByLabel('Wallet password').fill('wrong password');
    await dialog.getByRole('button', { name: 'Save' }).click();
    await expect(dialog.getByText('wrong wallet password')).toBeVisible();
    await dialog.getByLabel('Wallet password').fill(walletPassword());
    await dialog.getByRole('button', { name: 'Save' }).click();
    await expect(dialog).toBeHidden();
    await expect(page.getByRole('button', { name: 'Save' })).toHaveCount(0);

    const saved = await entries(page, session);
    expect(saved.find((e) => e.address === address && e.direction === 'DIRECTION_RECEIVE')?.label).toBe(label);
    if (payCode) {
      expect(saved.find((e) => e.address === payCode && e.direction === 'DIRECTION_RECEIVE')?.label).toBe(
        'BIP47 Payment Code',
      );
    }

    await wallet(
      page,
      session,
      'SendTransaction',
      { destinations: { [address]: '150000' }, feeRateSatPerVbyte: '2' },
      true,
    );
    mine();
    await expect(
      page.getByRole('row').filter({ has: page.locator(`[title="${address}"]`) }),
    ).toContainText(label);
    await page.goto('/wallet');
    await expect(page.getByText(label).first()).toBeVisible();
  } finally {
    await deleteEntries(page, session, (e) => e.direction === 'DIRECTION_RECEIVE' && e.address === address);
  }
});
