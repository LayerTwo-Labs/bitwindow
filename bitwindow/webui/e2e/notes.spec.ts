import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Locator, type Page, test } from '@playwright/test';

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
type Coin = { txid: string; vout?: number; amountSats: string; address: string; confirmations?: number };

async function signIn(page: Page): Promise<Session> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}'));
}

async function call<T>(page: Page, url: string, token: string, data: object, sensitive: boolean): Promise<T> {
  const headers: Record<string, string> = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
  if (sensitive) {
    headers['X-Wallet-Password'] = Buffer.from(walletPassword()).toString('base64');
  }
  const res = await page.request.post(url, { headers, data });
  expect(res.status(), `${url}: ${await res.text()}`).toBe(200);
  return res.json();
}

const bitwindowd = <T>(page: Page, s: Session, method: string, data: object = {}, sensitive = false) =>
  call<T>(page, `${s.bitwindowdUrl}/${method}`, s.bitwindowd, data, sensitive);
const drivechaind = <T>(page: Page, s: Session, method: string, data: object = {}, sensitive = false) =>
  call<T>(page, `/walletmanager.v1.WalletManagerService/${method}`, s.drivechaind, data, sensitive);

const outpoint = (c: Coin) => `${c.txid}:${c.vout ?? 0}`;
const shortTxid = (txid: string) => `${txid.slice(0, 4)}…${txid.slice(-4)}`;

async function notes(page: Page, s: Session): Promise<Map<string, string>> {
  const res = await bitwindowd<{ notes?: { txid: string; note: string }[] }>(
    page,
    s,
    'bitwindowd.v1.BitwindowdService/ListTransactionNotes',
  );
  return new Map((res.notes ?? []).map((n) => [n.txid, n.note]));
}

async function coinLabels(page: Page, s: Session): Promise<Record<string, { label?: string }>> {
  return (
    (
      await bitwindowd<{ metadata?: Record<string, { label?: string }> }>(
        page,
        s,
        'wallet.v1.WalletService/GetUTXOMetadata',
      )
    ).metadata ?? {}
  );
}

async function strategy(page: Page, s: Session, set?: string): Promise<string> {
  if (set) {
    await bitwindowd(page, s, 'wallet.v1.WalletService/SetCoinSelectionStrategy', { strategy: set }, true);
    return set;
  }
  return (
    (await bitwindowd<{ strategy?: string }>(page, s, 'wallet.v1.WalletService/GetCoinSelectionStrategy')).strategy ??
    ''
  );
}

async function coins(page: Page, s: Session): Promise<Coin[]> {
  return (await drivechaind<{ utxos?: Coin[] }>(page, s, 'ListUnspent')).utxos ?? [];
}

/** Sends the dialog with a wrong password, then with the right one. */
async function submitWithPassword(dialog: Locator, button: string, wrongText: string, closes = true) {
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: button }).click();
  await expect(dialog.getByText(wrongText)).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: button }).click();
  if (closes) {
    await expect(dialog).toBeHidden();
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

const panelOf = (page: Page, title: string) =>
  page.locator('section').filter({ has: page.getByRole('heading', { name: title, exact: true }) });

test('a transaction note saves with the wallet password and shows in the list and the panel', async ({
  page,
}, info) => {
  const session = await signIn(page);
  await page.goto('/wallet');
  const tx = (await drivechaind<{ transactions: { txid: string }[] }>(page, session, 'ListTransactions', { count: 1 }))
    .transactions[0].txid;
  const before = (await notes(page, session)).get(tx) ?? '';
  const note = `Note ${info.project.name} ${Date.now()} with more words than a phone row can show in one line`;
  try {
    const row = page
      .getByRole('row')
      .filter({ hasText: shortTxid(tx) })
      .first();
    await row.getByRole('button', { name: 'Transaction menu' }).click();
    await page.getByRole('menuitem', { name: before ? 'Update Note' : 'Add Note' }).click();
    const dialog = page.getByRole('dialog', { name: before ? 'Edit Note' : 'Add Note' });
    await dialog.getByLabel('Note', { exact: true }).fill(note);
    await noOverflow(page);
    await submitWithPassword(dialog, 'Save', 'Failed to save the note: wrong wallet password');
    await expect(row).toContainText(note.slice(0, 20));
    expect((await notes(page, session)).get(tx)).toBe(note);

    await row.click();
    const panel = panelOf(page, note);
    await expect(panel.getByText(note, { exact: true }).last()).toBeVisible();
    await noOverflow(page);
    await panel.getByRole('button', { name: 'Transaction menu' }).click();
    await page.getByRole('menuitem', { name: 'Update Note' }).click();
    const edit = page.getByRole('dialog', { name: 'Edit Note' });
    await expect(edit.getByLabel('Note', { exact: true })).toHaveValue(note);
    await edit.getByLabel('Note', { exact: true }).fill(`${note} 2`);
    await edit.getByLabel('Wallet password').fill(walletPassword());
    await edit.getByRole('button', { name: 'Save' }).click();
    await expect(edit).toBeHidden();
    await expect(page.getByRole('heading', { name: `${note} 2`, exact: true })).toBeVisible();
    expect((await notes(page, session)).get(tx)).toBe(`${note} 2`);
  } finally {
    await bitwindowd(
      page,
      session,
      'bitwindowd.v1.BitwindowdService/SetTransactionNote',
      { txid: tx, note: before },
      true,
    );
  }
});

test('a coin label and a book label show in the UTXO list and the history', async ({ page }, info) => {
  const session = await signIn(page);
  await page.goto('/wallet');
  const entries = (
    await drivechaind<{ transactions: { txid: string; category: string }[] }>(page, session, 'ListTransactions', {
      count: 1000,
    })
  ).transactions;
  const received = new Set(entries.filter((e) => e.category === 'receive').map((e) => e.txid));
  const sent = new Set(entries.filter((e) => e.category === 'send').map((e) => e.txid));
  const coin = (await coins(page, session)).find(
    (c) => (c.confirmations ?? 0) > 0 && received.has(c.txid) && !sent.has(c.txid),
  ) as Coin;
  expect(coin).toBeTruthy();
  const key = outpoint(coin);
  const before = (await coinLabels(page, session))[key]?.label ?? '';
  const bookLabel = `Book ${info.project.name} ${Date.now()}`;
  const label = `Coin ${info.project.name} ${Date.now()} with a label that is long enough to need a cut`;
  const entry = await bitwindowd<{ entry: { id: string } }>(
    page,
    session,
    'bitwindowd.v1.BitwindowdService/CreateAddressBookEntry',
    { label: bookLabel, address: coin.address, direction: 'DIRECTION_RECEIVE' },
    true,
  );
  try {
    await bitwindowd(page, session, 'wallet.v1.WalletService/SetUTXOMetadata', { outpoint: key, label: '' }, true);
    await expect(
      page
        .getByRole('row')
        .filter({ hasText: `(${bookLabel})` })
        .first(),
    ).toBeVisible();

    await page.getByRole('link', { name: 'UTXOs' }).click();
    const row = page
      .getByRole('table')
      .getByRole('row')
      .filter({ hasText: `${shortTxid(coin.txid)}:${coin.vout ?? 0}` });
    await expect(row.first()).toContainText(bookLabel);
    await row.first().getByRole('button', { name: 'UTXO menu' }).click();
    await page.getByRole('menuitem', { name: 'Edit Label' }).click();
    const dialog = page.getByRole('dialog', { name: 'Edit UTXO Label' });
    await expect(dialog.getByLabel('Label', { exact: true })).toHaveValue(bookLabel);
    await dialog.getByLabel('Label', { exact: true }).fill(label);
    await submitWithPassword(dialog, 'Save', 'BitWindow could not save the label: wrong wallet password');
    await expect(row.first()).toContainText(label.slice(0, 20));
    expect((await coinLabels(page, session))[key]?.label).toBe(label);
    await noOverflow(page);

    await row.first().click();
    const panel = panelOf(page, label);
    await expect(panel).toContainText('Label');
    await noOverflow(page);
  } finally {
    await bitwindowd(
      page,
      session,
      'bitwindowd.v1.BitwindowdService/DeleteAddressBookEntry',
      { id: entry.entry.id },
      true,
    );
    await bitwindowd(page, session, 'wallet.v1.WalletService/SetUTXOMetadata', { outpoint: key, label: before }, true);
  }
});

test('the coin selection strategy saves with the wallet password and picks the inputs', async ({ page }) => {
  mine();
  const session = await signIn(page);
  const before = await strategy(page, session);
  const address = (await drivechaind<{ address: string }>(page, session, 'GetNewAddress')).address;
  const frozen = await drivechaind<{ frozen?: Coin[]; drafts?: Coin[] }>(page, session, 'ListFrozenCoins');
  const held = new Set([...(frozen.frozen ?? []), ...(frozen.drafts ?? [])].map(outpoint));

  const sendWith = async (name: string, pick: (a: bigint, b: bigint) => boolean) => {
    const free = (await coins(page, session)).filter((c) => (c.confirmations ?? 0) > 0 && !held.has(outpoint(c)));
    const expected = free.reduce((best, c) => (pick(BigInt(c.amountSats), BigInt(best.amountSats)) ? c : best));
    await page.goto('/send');
    await page.getByLabel('Address 1').fill(address);
    await page.getByLabel('Amount 1').fill('0.001');
    await page.getByRole('button', { name: /^(Largest First|Smallest First|Random|Branch and Bound)$/ }).click();
    const dialog = page.getByRole('dialog', { name: 'Pay from' });
    await dialog.getByRole('button', { name: 'Coin selection' }).click();
    await page.getByRole('menuitem', { name }).click();
    if ((await dialog.getByRole('button', { name: 'Save' }).count()) > 0) {
      await submitWithPassword(dialog, 'Save', 'wrong wallet password', false);
      await expect(dialog.getByRole('button', { name: 'Save' })).toBeHidden();
    }
    await noOverflow(page);
    await dialog.getByRole('button', { name: 'Close' }).click();
    await expect(page.getByRole('button', { name, exact: true })).toBeVisible();
    await page.getByLabel('Wallet password').fill(walletPassword());
    const createTx = page.getByRole('button', { name: 'Create Transaction' });
    await expect(createTx).toBeEnabled();
    await createTx.click();
    await expect(page.getByText(/^Sent\. TXID/)).toBeVisible();
    await expect
      .poll(async () => (await coins(page, session)).some((c) => outpoint(c) === outpoint(expected)))
      .toBe(false);
    mine();
  };

  try {
    await sendWith('Smallest First', (a, b) => a < b);
    expect(await strategy(page, session)).toBe('COIN_SELECTION_STRATEGY_SMALLEST_FIRST');
    await sendWith('Largest First', (a, b) => a > b);
    expect(await strategy(page, session)).toBe('COIN_SELECTION_STRATEGY_LARGEST_FIRST');
  } finally {
    await strategy(page, session, before || 'COIN_SELECTION_STRATEGY_LARGEST_FIRST');
  }
});

test('a coin that a saved transaction spends shows the name of that transaction', async ({ page }, info) => {
  const session = await signIn(page);
  const wallet = (await drivechaind<{ activeWalletId: string }>(page, session, 'ListWallets')).activeWalletId;
  const coin = (await coins(page, session)).find((c) => (c.confirmations ?? 0) > 0) as Coin;
  const address = (await drivechaind<{ address: string }>(page, session, 'GetNewAddress')).address;
  const psbt = await drivechaind<{ psbtBase64: string }>(
    page,
    session,
    'CreatePsbt',
    { destinations: { [address]: '10000' }, feeRateSatPerVbyte: 1, requiredInputs: [coin] },
    true,
  );
  const name = `Draft ${info.project.name} ${Date.now()} with a name that is long enough to wrap on a phone`;
  const saved = await bitwindowd<{ draft: { id: string } }>(
    page,
    session,
    'walletpsbt.v1.WalletPsbtService/SaveDraft',
    { draft: { walletId: wallet, label: name, psbtBase64: psbt.psbtBase64 } },
    true,
  );
  try {
    await page.getByRole('link', { name: 'UTXOs' }).click();
    const row = page
      .getByRole('table')
      .getByRole('row')
      .filter({ hasText: `${shortTxid(coin.txid)}:${coin.vout ?? 0}` });
    if (info.project.name === 'desktop') {
      await expect(row.first()).toContainText('Locked');
    }
    await row.first().click();
    const panel = page.locator('section').filter({ has: page.getByRole('button', { name: 'Send this UTXO' }) });
    await expect(panel).toContainText('Locked');
    await expect(panel.getByText('Locked by')).toBeVisible();
    await expect(panel.getByText(name)).toBeVisible();
    await noOverflow(page);
  } finally {
    await bitwindowd(page, session, 'walletpsbt.v1.WalletPsbtService/DeleteDraft', { id: saved.draft.id }, true);
  }
});
