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
const mine = (blocks = 1) => {
  for (let i = 0; i < blocks; i++) {
    execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
  }
};

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

async function call<T>(page: Page, session: string, path: string, data: object, password?: string): Promise<T> {
  const headers: Record<string, string> = { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' };
  if (password) {
    headers['X-Wallet-Password'] = Buffer.from(password).toString('base64');
  }
  const res = await page.request.post(`/${path}`, { headers, data });
  expect(res.status(), `${path}: ${await res.text()}`).toBe(200);
  return res.json();
}

type Wallets = { activeWalletId: string; wallets: { id: string; name: string; watchOnly?: boolean; multisig?: object }[] };

async function openLounge(page: Page) {
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'Multisig Lounge' }).click();
  await expect(page.getByRole('heading', { name: 'Multisig Groups' })).toBeVisible();
}

/** Types a wrong password, checks the refusal, then submits the right one. */
async function withPassword(dialog: Locator, button: string, refusal: RegExp) {
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: button }).click();
  await expect(dialog.getByText(refusal)).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: button }).click();
}

async function submit(dialog: Locator, button: string) {
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: button }).click();
}

const txRow = (page: Page, group: string, text: string | RegExp) =>
  page.getByRole('table', { name: 'Multisig Transactions' }).getByRole('row').filter({ hasText: group }).filter({ hasText: text });

test('a 2-of-3 group signs with two wallets and broadcasts', async ({ page }, info) => {
  test.setTimeout(240_000);
  const phone = info.project.name !== 'desktop';
  const session = await signIn(page);
  const wallets = await call<Wallets>(page, session, 'walletmanager.v1.WalletManagerService/ListWallets', {});
  const first = wallets.activeWalletId;
  const others = wallets.wallets.filter((w) => w.id !== first && !w.watchOnly && !w.multisig).slice(0, 2);
  expect(others).toHaveLength(2);
  const keys = await Promise.all(
    others.map((w) =>
      call<{ xpub: string; fingerprint: string }>(page, session, 'multisiglounge.v1.MultisigLoungeService/DeriveWalletKey', {
        walletId: w.id,
        derivationPath: "m/84'/1'/8000'",
      }),
    ),
  );
  const name = `E2E ${Date.now() % 100000}`;
  const sign = async (row: Locator) => {
    if (phone) {
      await row.getByRole('button', { name: 'Sign' }).click();
    } else {
      await row.getByRole('button', { name: 'Row menu' }).click();
      await page.getByRole('menuitem', { name: 'Sign' }).click();
    }
  };
  const tool = async (menu: string, item: string) => {
    if (phone) {
      await page.getByRole('button', { name: item }).click();
    } else {
      await page.getByRole('button', { name: menu }).click();
      await page.getByRole('menuitem', { name: item }).click();
    }
  };

  type Key = { xpub: string; fingerprint: string; derivationPath: string };
  const enterKeys = async (groupName: string, all?: Key[]) => {
    await page.getByRole('button', { name: 'Create New Group' }).click();
    const form = page.getByRole('dialog', { name: 'Create Multisig Group' });
    await form.getByLabel('Multisig Group Name').fill(groupName);
    await form.getByLabel('Required Signatures (m)').fill('2');
    await form.getByLabel('Total Keys (n)').fill('3');
    await form.getByRole('button', { name: 'Next' }).click();
    const dialog = page.getByRole('dialog', { name: 'Import Public Keys' });
    await expect(dialog.getByLabel('Extended Public Key (xPub)')).toHaveValue(/^tpub/);
    if (!all) {
      await dialog.getByRole('button', { name: 'Save Key' }).click();
    }
    for (const [i, key] of (all ?? keys.map((k) => ({ ...k, derivationPath: "m/84'/1'/8000'" }))).entries()) {
      await dialog.getByLabel('Owner Name').fill(`Cosigner${i + 1}`);
      await dialog.getByLabel('Derivation Path').fill(key.derivationPath);
      await dialog.getByLabel('Extended Public Key (xPub)').fill(key.xpub);
      await dialog.getByLabel('Master Fingerprint (Optional)').fill(key.fingerprint);
      await dialog.getByRole('button', { name: 'Save Key' }).click();
    }
    await expect(dialog.getByText('Ready to save')).toBeVisible();
    return dialog;
  };

  try {
    await openLounge(page);
    let dialog = await enterKeys(name);
    await withPassword(dialog, 'Save Multisig Group', /wrong wallet password/);
    await expect(dialog).toBeHidden({ timeout: 30_000 });

    await expect(page.getByRole('table', { name: 'Multisig Groups' }).getByRole('row').filter({ hasText: name })).toBeVisible();
    const session2 = await page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}'));
    const listed = await page.request.post(`${session2.bitwindowdUrl}/multisig.v1.MultisigService/ListGroups`, {
      headers: { Authorization: `Bearer ${session2.bitwindowd}`, 'Content-Type': 'application/json' },
      data: {},
    });
    const saved: { groups: { name: string; keys: Key[] }[] } = await listed.json();
    const savedKeys = saved.groups.find((g) => g.name === name)?.keys ?? [];
    expect(savedKeys).toHaveLength(3);
    dialog = await enterKeys(`${name} copy`, savedKeys);
    await submit(dialog, 'Save Multisig Group');
    await expect(dialog.getByText('A multisig group with these keys already exists')).toBeVisible();
    await dialog.getByRole('button', { name: 'Close' }).click();

    const groupRow = page.getByRole('table', { name: 'Multisig Groups' }).getByRole('row').filter({ hasText: name });
    await expect(groupRow).toBeVisible();
    await groupRow.click();
    await page.getByRole('button', { name: 'Fund This Group' }).click();
    dialog = page.getByRole('dialog', { name: 'Select Multisig Group to Fund' });
    await submit(dialog, 'Fund This Group');
    dialog = page.getByRole('dialog', { name: `Fund ${name}` });
    const address = (await dialog.locator('span').filter({ hasText: /^bcrt1/ }).first().textContent()) ?? '';
    expect(address).toMatch(/^bcrt1/);
    await dialog.getByRole('button', { name: 'Close' }).click();
    if (phone) {
      await page.getByRole('button', { name: 'Close' }).click();
    }
    execFileSync(env('WEBUI_PAY_WALLET', 'a command that pays $1 and prints the txid'), [address]);
    mine();
    await expect(groupRow).toContainText('0.1000,0000', { timeout: 30_000 });
    await expect(txRow(page, name, phone ? '0.1000,0000' : 'Deposit')).toHaveCount(1);

    const to = (await call<{ address: string }>(page, session, 'walletmanager.v1.WalletManagerService/GetNewAddress', {})).address;
    await page.getByRole('button', { name: 'Create Transaction' }).first().click();
    dialog = page.getByRole('dialog', { name: 'Select Multisig Group' });
    await dialog.getByRole('group', { name }).getByRole('button', { name: 'Select Group' }).click();
    dialog = page.getByRole('dialog', { name: 'Create Transaction' });
    await dialog.getByLabel('Destination Address').fill(to);
    await dialog.getByLabel(/^Amount/).fill('0.05');
    await submit(dialog, 'Create Transaction');
    await expect(dialog).toBeHidden({ timeout: 30_000 });
    const spend = (status: string) => txRow(page, name, phone ? '0.0500,0000' : status);
    await expect(spend('Needs Signatures')).toHaveCount(1);

    await sign(spend('Needs Signatures'));
    dialog = page.getByRole('dialog', { name: 'Sign Transaction Preview' });
    await withPassword(dialog, 'Sign Transaction', /wrong wallet password/);
    await expect(page.getByText(/Transaction signed successfully \(1\/2 signatures\)/)).toBeVisible({ timeout: 30_000 });
    await expect(spend('Awaiting Signed PSBTs')).toHaveCount(1);

    const download = page.waitForEvent('download');
    if (phone) {
      await spend('').getByRole('button', { name: 'View' }).click();
      dialog = page.getByRole('dialog', { name: 'Transaction Details' });
      await dialog.getByRole('button', { name: 'Export' }).first().click();
    } else {
      await spend('Awaiting Signed PSBTs').click();
      await page.getByRole('button', { name: 'Transaction menu' }).click();
      await page.getByRole('menuitem', { name: 'Export Initial PSBT' }).click();
    }
    const file = await (await download).path();
    expect(JSON.parse(readFileSync(file, 'utf8'))).toMatchObject({ key_owner: 'Initial', is_initial: true, is_signed: false });
    await page.getByRole('button', { name: 'Close' }).first().click();

    await call(page, session, 'walletmanager.v1.WalletManagerService/SwitchWallet', { walletId: others[0].id }, walletPassword());
    await page.reload();
    await expect(page.getByRole('heading', { name: 'Multisig Groups' })).toBeVisible();
    await tool('Transaction tools', 'Import PSBT');
    dialog = page.getByRole('dialog', { name: 'Select Multisig Group' });
    await dialog.getByRole('group', { name }).getByRole('button', { name: 'Select Group' }).click();
    dialog = page.getByRole('dialog', { name: 'Import PSBT' });
    await dialog.getByLabel('Choose File').setInputFiles(file);
    await expect(dialog.getByText('Status: Unsigned')).toBeVisible();
    await submit(dialog, 'Import');
    await expect(page.getByText('PSBT imported successfully (unsigned)')).toBeVisible({ timeout: 30_000 });

    await sign(spend('Needs Signatures'));
    dialog = page.getByRole('dialog', { name: 'Sign Transaction Preview' });
    await submit(dialog, 'Sign Transaction');
    await expect(page.getByText(/Transaction signed successfully \(2\/2 signatures\)/)).toBeVisible({ timeout: 30_000 });
    await expect(spend('Ready to Combine')).toHaveCount(1);

    await tool('Transaction tools', 'Combine & Broadcast');
    dialog = page.getByRole('dialog', { name: 'Combine & Broadcast' });
    await withPassword(dialog, 'Combine & Broadcast', /wrong wallet password/);
    await expect(dialog).toBeHidden({ timeout: 30_000 });
    await expect(page.getByText(/^Transaction broadcast: [0-9a-f]{64}$/)).toBeVisible();
    mine(6);
    if (phone) {
      await spend('').getByRole('button', { name: 'View' }).click();
      await expect(page.getByRole('dialog', { name: 'Transaction Details' }).getByText('Confirmed', { exact: true }).first()).toBeVisible({
        timeout: 30_000,
      });
      await page.getByRole('dialog', { name: 'Transaction Details' }).getByRole('button', { name: 'Close' }).last().click();
    } else {
      await expect(txRow(page, name, /Withdrawal.*Confirmed|Confirmed.*Withdrawal/)).toHaveCount(1, { timeout: 30_000 });
    }
    await expect(page.getByRole('table', { name: 'Multisig Groups' }).getByRole('row').filter({ hasText: name })).not.toContainText(
      '0.1000,0000',
    );
  } finally {
    await call(page, session, 'walletmanager.v1.WalletManagerService/SwitchWallet', { walletId: first }, walletPassword());
  }
});

test('a group imports from its txid and a key saves to a file', async ({ page }, info) => {
  const phone = info.project.name !== 'desktop';
  const groupTool = async (item: string) => {
    if (phone) {
      await page.getByRole('button', { name: item }).click();
    } else {
      await page.getByRole('button', { name: 'Group tools' }).click();
      await page.getByRole('menuitem', { name: item }).click();
    }
  };
  const session = await signIn(page);
  const bitwindowd = await page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}'));
  const res = await page.request.post(`${bitwindowd.bitwindowdUrl}/multisig.v1.MultisigService/ListGroups`, {
    headers: { Authorization: `Bearer ${bitwindowd.bitwindowd}`, 'Content-Type': 'application/json' },
    data: {},
  });
  expect(res.status()).toBe(200);
  const groups: { groups: { name: string; txid?: string }[] } = await res.json();
  expect(session).not.toBe('');
  await openLounge(page);
  const published = groups.groups.find((g) => g.txid);
  test.skip(!published, 'No published group: run the 2-of-3 test first.');
  await groupTool('Import from TXID');
  let dialog = page.getByRole('dialog', { name: 'Import Multisig from TXID' });
  await dialog.getByLabel('Transaction ID (TXID)').fill(published?.txid ?? '');
  await withPassword(dialog, 'Import', /wrong wallet password/);
  await expect(page.getByText(`Successfully imported multisig: ${published?.name}`)).toBeVisible({ timeout: 30_000 });

  await groupTool('Get Key');
  dialog = page.getByRole('dialog', { name: 'Get Multisig Key' });
  await expect(dialog.getByLabel('Extended Public Key (xpub)')).toHaveValue(/^tpub/);
  const download = page.waitForEvent('download');
  await withPassword(dialog, 'Save Key', /wrong wallet password/);
  const saved = JSON.parse(readFileSync(await (await download).path(), 'utf8'));
  expect(saved).toMatchObject({ is_wallet: true });
  expect(saved.xpub).toMatch(/^tpub/);
});

test('the lounge fits the screen and its dialogs open', async ({ page }) => {
  await signIn(page);
  await openLounge(page);
  await expect(page.getByRole('heading', { name: 'Multisig Transactions' })).toBeVisible();
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(overflow).toBeLessThanOrEqual(0);
  const create = page.getByRole('button', { name: 'Create New Group' });
  await create.click();
  const dialog = page.getByRole('dialog', { name: 'Create Multisig Group' });
  const box = await dialog.boundingBox();
  const width = page.viewportSize()?.width ?? 0;
  expect((box?.x ?? -1) >= 0 && (box?.x ?? 0) + (box?.width ?? 0) <= width).toBe(true);
  await dialog.getByRole('button', { name: 'Close' }).click();
  await expect(dialog).toBeHidden();
});
