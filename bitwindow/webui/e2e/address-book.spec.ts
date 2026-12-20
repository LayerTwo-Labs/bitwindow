import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';
import { openMenuItem } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const walletPassword = () => env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet');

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

async function bitwindowd<T>(
  page: Page,
  session: Session,
  method: string,
  data: object,
  sensitive = false,
): Promise<T> {
  const headers: Record<string, string> = {
    Authorization: `Bearer ${session.bitwindowd}`,
    'Content-Type': 'application/json',
  };
  if (sensitive) {
    headers['X-Wallet-Password'] = Buffer.from(walletPassword()).toString('base64');
  }
  const res = await page.request.post(`${session.bitwindowdUrl}/bitwindowd.v1.BitwindowdService/${method}`, {
    headers,
    data,
  });
  expect(res.status(), `${method}: ${await res.text()}`).toBe(200);
  return res.json();
}

async function entries(page: Page, session: Session): Promise<Entry[]> {
  return (await bitwindowd<{ entries?: Entry[] }>(page, session, 'ListAddressBook', {})).entries ?? [];
}

async function deleteEntries(page: Page, session: Session, match: (e: Entry) => boolean) {
  for (const e of (await entries(page, session)).filter(match)) {
    await bitwindowd(page, session, 'DeleteAddressBookEntry', { id: e.id }, true);
  }
}

async function receiveAddress(page: Page, session: Session): Promise<string> {
  const res = await page.request.post('/walletmanager.v1.WalletManagerService/GetNewAddress', {
    headers: { Authorization: `Bearer ${session.drivechaind}`, 'Content-Type': 'application/json' },
    data: {},
  });
  expect(res.status(), await res.text()).toBe(200);
  return (await res.json()).address;
}

/** Sends the dialog with a wrong password, then with the right one. */
async function submitWithPassword(dialog: Locator, button: string, wrongText = 'wrong wallet password') {
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: button }).click();
  await expect(dialog.getByText(wrongText)).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: button }).click();
  await expect(dialog).toBeHidden();
}

async function openBook(page: Page) {
  await openMenuItem(page, 'Address Book');
  await expect(page).toHaveURL(/\/address-book$/);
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

test('the address book adds, finds, edits and deletes an entry', async ({ page }, info) => {
  const phone = info.project.name !== 'desktop';
  const session = await signIn(page);
  const tag = `${info.project.name.replace(/\s/g, '')}${Date.now()}`;
  const label = `E2E ${tag} with a label that is long enough to need a cut on a phone screen`;
  const address = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';
  await deleteEntries(page, session, (e) => e.address === address);
  try {
    await openBook(page);
    await page.getByRole('button', { name: 'Add Address' }).click();
    const create = page.getByRole('dialog', { name: 'New Sending Address' });
    await create.getByLabel('Address', { exact: true }).fill(address);
    await create.getByLabel('Label', { exact: true }).fill(label);
    await submitWithPassword(create, 'Create');

    const row = page.getByRole(phone ? 'listitem' : 'row').filter({ hasText: label });
    await expect(row).toBeVisible();
    expect((await entries(page, session)).find((e) => e.address === address)?.label).toBe(label);
    await noOverflow(page);

    await page.getByLabel('Search addresses').fill(tag.toUpperCase());
    await expect(page.getByRole(phone ? 'listitem' : 'row').filter({ hasText: 'E2E' })).toHaveCount(1);
    await page.getByLabel('Search addresses').fill('no-entry-has-this-text');
    await expect(page.getByText('No address matches')).toBeVisible();
    await page.getByLabel('Search addresses').fill(address.slice(-12));
    await expect(row).toBeVisible();

    await row.getByRole('button', { name: 'Row menu' }).click();
    await page.getByRole('menuitem', { name: 'Edit Label' }).click();
    const edit = page.getByRole('dialog', { name: 'Edit Label' });
    await edit.getByLabel('Label', { exact: true }).fill(`${label} 2`);
    await submitWithPassword(edit, 'Update');
    await expect(page.getByRole(phone ? 'listitem' : 'row').filter({ hasText: `${label} 2` })).toBeVisible();
    expect((await entries(page, session)).find((e) => e.address === address)?.label).toBe(`${label} 2`);

    await row.getByRole('button', { name: 'Row menu' }).click();
    await page.getByRole('menuitem', { name: 'Delete' }).click();
    const remove = page.getByRole('dialog', { name: 'Delete Address' });
    await expect(remove.getByText(`Are you sure you want to delete "${label} 2"?`)).toBeVisible();
    await noOverflow(page);
    await submitWithPassword(remove, 'Delete');
    await expect(row).toHaveCount(0);
    expect((await entries(page, session)).some((e) => e.address === address)).toBe(false);
  } finally {
    await deleteEntries(page, session, (e) => e.address === address);
  }
});

test('Send saves an address to the book, picks it and pays it', async ({ page }, info) => {
  const session = await signIn(page);
  const address = await receiveAddress(page, session);
  const label = `Pay ${info.project.name} ${Date.now()}`;
  await deleteEntries(page, session, (e) => e.address === address && e.direction === 'DIRECTION_SEND');
  try {
    await page.getByRole('link', { name: 'Send/Receive' }).click();
    await expect(page).toHaveURL(/\/wallet$/);
    await page.getByRole('link', { name: 'Send', exact: true }).click();
    await expect(page).toHaveURL(/\/send$/);
    await page.getByLabel('Address 1').fill(address);
    await page.getByRole('button', { name: 'Address book' }).click();
    await page.getByRole('menuitem', { name: 'Save to address book' }).click();
    const save = page.getByRole('dialog', { name: 'Save to Address Book' });
    await expect(save.getByLabel('Address', { exact: true })).toHaveValue(address);
    await save.getByLabel('Label', { exact: true }).fill(label);
    await submitWithPassword(save, 'Save', 'Failed to save address: wrong wallet password');
    await expect
      .poll(
        async () =>
          (await entries(page, session)).find((e) => e.address === address && e.direction === 'DIRECTION_SEND')?.label,
      )
      .toBe(label);

    await page.getByRole('button', { name: 'Address book' }).click();
    await expect(page.getByRole('menuitem', { name: 'Save to address book' })).toBeDisabled();
    await page.keyboard.press('Escape');
    await expect(page.getByRole('menu')).toHaveCount(0);
    await page.getByLabel('Address 1').fill('');
    await page.getByRole('button', { name: 'Address book' }).click();
    await page.getByRole('menuitem', { name: 'Pick from address book' }).click();
    await page.getByRole('menu', { name: 'Address Book' }).getByRole('menuitem', { name: label }).click();
    await expect(page.getByLabel('Address 1')).toHaveValue(address);

    await page.getByLabel('Amount 1').fill('0.001');
    await page.getByLabel('Wallet password').fill(walletPassword());
    const createTx = page.getByRole('button', { name: 'Create Transaction' });
    await expect(createTx).toBeEnabled();
    await createTx.click();
    await expect(page.getByText(/^Sent\. TXID/)).toBeVisible();
  } finally {
    await deleteEntries(page, session, (e) => e.address === address && e.direction === 'DIRECTION_SEND');
  }
});

test('Receive gives a wallet address a label in the book', async ({ page }, info) => {
  const session = await signIn(page);
  const address = await receiveAddress(page, session);
  const label = `Rent ${info.project.name} ${Date.now()}`;
  await deleteEntries(page, session, (e) => e.address === address && e.direction === 'DIRECTION_RECEIVE');
  try {
    await page.goto('/receive');
    const row = page.getByRole('row').filter({ has: page.locator(`[title="${address}"]`) });
    await row.getByRole('button', { name: 'Address menu' }).click();
    await page.getByRole('menuitem', { name: /^(Add|Update) Label$/ }).click();
    const dialog = page.getByRole('dialog', { name: /^(Add|Edit) Label$/ });
    await dialog.getByLabel('Label', { exact: true }).fill(label);
    await submitWithPassword(dialog, 'Save');
    await expect(row).toContainText(label);
    expect(
      (await entries(page, session)).find((e) => e.address === address && e.direction === 'DIRECTION_RECEIVE')?.label,
    ).toBe(label);

    await openBook(page);
    await page.getByRole('tab', { name: 'Receive' }).click();
    await expect(page.getByText(label)).toBeVisible();
  } finally {
    await deleteEntries(page, session, (e) => e.address === address && e.direction === 'DIRECTION_RECEIVE');
  }
});
