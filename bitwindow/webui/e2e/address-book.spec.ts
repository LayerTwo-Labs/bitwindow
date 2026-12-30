import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';
import { openMenuItem, openTab } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

type Session = { drivechaind: string; bitwindowd: string; bitwindowdUrl: string };
type Entry = { id: string; label?: string; address: string; direction: string };

async function signIn(page: Page): Promise<Session> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}'));
}

async function bitwindowd<T>(
  page: Page,
  session: Session,
  method: string,
  data: object,
): Promise<T> {
  const headers: Record<string, string> = {
    Authorization: `Bearer ${session.bitwindowd}`,
    'Content-Type': 'application/json',
  };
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
    await bitwindowd(page, session, 'DeleteAddressBookEntry', { id: e.id });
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

/** Sends the panel and waits for it to close. */
async function submit(dialog: Locator, button: string) {
  await dialog.getByRole('button', { name: button }).click();
  await expect(dialog).toBeHidden();
}

async function openBook(page: Page) {
  await openMenuItem(page, 'Address Book');
  await expect(page).toHaveURL(/\/address-book$/);
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() =>
    Array.from(document.querySelectorAll('main *'))
      .filter((el) => {
        const r = el.getBoundingClientRect();
        return r.width > 0 && r.right > window.innerWidth + 1 && !el.closest('[role=table]');
      })
      .map((el) => el.outerHTML.slice(0, 80)),
  );
  expect(wide).toEqual([]);
}

test('the address book adds, edits and deletes an entry', async ({ page }, info) => {
  const session = await signIn(page);
  const tag = `${info.project.name.replace(/\s/g, '')}${Date.now()}`;
  const label = `E2E ${tag} with a label that is long enough to need a cut on a phone screen`;
  const address = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';
  await deleteEntries(page, session, (e) => e.address === address);
  try {
    await openBook(page);
    await page.getByRole('button', { name: 'Add Address' }).click();
    const create = page.getByRole('region', { name: 'New Sending Address' });
    await create.getByLabel('Address', { exact: true }).fill(address);
    await create.getByLabel('Label', { exact: true }).fill(label);
    await submit(create, 'Create');

    const row = page.getByRole('listitem').filter({ hasText: label });
    await expect(row).toBeVisible();
    expect((await entries(page, session)).find((e) => e.address === address)?.label).toBe(label);
    await noOverflow(page);

    await row.click();
    await page.getByRole('region', { name: label }).getByRole('button', { name: 'Edit Label' }).click();
    const edit = page.getByRole('region', { name: 'Edit Label' });
    await edit.getByLabel('Label', { exact: true }).fill(`${label} 2`);
    await submit(edit, 'Update');
    await expect(page.getByRole('listitem').filter({ hasText: `${label} 2` })).toBeVisible();
    expect((await entries(page, session)).find((e) => e.address === address)?.label).toBe(`${label} 2`);

    await page.getByRole('listitem').filter({ hasText: `${label} 2` }).click();
    await page.getByRole('region', { name: `${label} 2` }).getByRole('button', { name: 'Delete' }).click();
    const remove = page.getByRole('region', { name: 'Delete Address' });
    await expect(remove.getByText(`Are you sure you want to delete "${label} 2"?`)).toBeVisible();
    await noOverflow(page);
    await submit(remove, 'Delete');
    await expect(page.getByRole('listitem').filter({ hasText: label })).toHaveCount(0);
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
    await openTab(page, 'Home');
    await page.getByRole('main').getByRole('button', { name: 'Send', exact: true }).click();
    await expect(page).toHaveURL(/\/send$/);
    const send = page.getByRole('region', { name: 'Send' });
    await send.getByLabel('To', { exact: true }).fill(address);
    await send.getByLabel('Amount', { exact: true }).click();
    await send.getByRole('button', { name: /^To/ }).click();
    const recipient = page.getByRole('region', { name: 'Recipient' });
    await recipient.getByRole('button', { name: 'Save to Address Book' }).click();
    const save = page.getByRole('region', { name: 'Save to Address Book' });
    await expect(save.getByText(address)).toBeVisible();
    await save.getByLabel('Label', { exact: true }).fill(label);
    await submit(save, 'Save');
    await expect
      .poll(
        async () =>
          (await entries(page, session)).find((e) => e.address === address && e.direction === 'DIRECTION_SEND')?.label,
      )
      .toBe(label);

    await expect(recipient.getByRole('button', { name: 'Save to Address Book' })).toHaveCount(0);
    await recipient.getByLabel('To', { exact: true }).fill('');
    await recipient.getByRole('button', { name: 'Pick from Address Book' }).click();
    await page.getByRole('region', { name: 'Address Book' }).getByRole('button').filter({ hasText: label }).click();
    await expect(recipient.getByLabel('To', { exact: true })).toHaveValue(address);
    await recipient.getByRole('button', { name: 'Done' }).click();

    await send.getByLabel('Amount', { exact: true }).fill('0.001');
    const sendButton = send.getByRole('button', { name: 'Send', exact: true });
    await expect(sendButton).toBeEnabled();
    await sendButton.click();
    await expect(page.getByText(/^Sent .+ to/)).toBeVisible();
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
    await page.getByRole('region', { name: 'Receive' }).getByRole('button', { name: /^Addresses/ }).click();
    await page.getByRole('main').getByRole('button', { name: 'Search', exact: true }).click();
    await page.getByPlaceholder('Search address or label').fill(address);
    await page.getByRole('list', { name: 'Addresses' }).getByRole('listitem').first().click();
    const panel = page.getByRole('region', { name: 'Receive Address' });
    await panel.getByLabel('Label', { exact: true }).fill(label);
    await panel.getByRole('button', { name: 'Save' }).click();
    await expect(page.getByRole('list', { name: 'Addresses' })).toContainText(label);
    await expect
      .poll(async () => (await entries(page, session)).find((e) => e.address === address && e.direction === 'DIRECTION_RECEIVE')?.label)
      .toBe(label);

    await openBook(page);
    await page.getByRole('tab', { name: 'Receive' }).click();
    await expect(page.getByText(label)).toBeVisible();
  } finally {
    await deleteEntries(page, session, (e) => e.address === address && e.direction === 'DIRECTION_RECEIVE');
  }
});
