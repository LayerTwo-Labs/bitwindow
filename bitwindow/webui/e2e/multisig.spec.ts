import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { openMenuItem } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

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
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

async function call<T>(page: Page, session: string, path: string, data: object): Promise<T> {
  const headers: Record<string, string> = { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' };
  const res = await page.request.post(`/${path}`, { headers, data });
  expect(res.status(), `${path}: ${await res.text()}`).toBe(200);
  return res.json();
}

type Wallets = { activeWalletId: string; wallets: { id: string; name: string; watchOnly?: boolean; multisig?: object }[] };

async function openLounge(page: Page) {
  await openMenuItem(page, 'Multisig Lounge');
  await expect(page.getByRole('heading', { name: 'Multisig Lounge' })).toBeVisible();
}

const panel = (page: Page, name: string) => page.getByRole('region', { name, exact: true });

const groupRow = (page: Page, group: string) =>
  page.getByRole('list', { name: 'Groups' }).getByRole('button').filter({ hasText: group });

const txRow = (page: Page, group: string, text: string | RegExp) =>
  page.getByRole('list', { name: 'Transactions' }).getByRole('button').filter({ hasText: group }).filter({ hasText: text });

const otherAction = (page: Page, name: string) => page.getByRole('button', { name: new RegExp(`^${name}`) });

test('a 2-of-3 group signs with two wallets and broadcasts', async ({ page }) => {
  test.setTimeout(240_000);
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

  type Key = { xpub: string; fingerprint: string; derivationPath: string };
  const enterKeys = async (groupName: string, all?: Key[]) => {
    await page.getByRole('button', { name: 'New Group' }).click();
    const form = panel(page, 'New Multisig Group');
    await form.getByLabel('Multisig Group Name').fill(groupName);
    await form.getByLabel('Required Signatures').fill('2');
    await form.getByLabel('Total Keys').fill('3');
    const addKey = form.getByRole('button', { name: /^Add Public Key/ });
    await addKey.click();
    const key = panel(page, 'Add Public Key');
    await expect(key.getByLabel('Extended Public Key (xPub)')).toHaveValue(/^tpub/);
    if (all) {
      await key.getByRole('button', { name: 'Back' }).click();
    } else {
      await key.getByRole('button', { name: 'Save Key' }).click();
    }
    for (const [i, k] of (all ?? keys.map((k) => ({ ...k, derivationPath: "m/84'/1'/8000'" }))).entries()) {
      await addKey.click();
      await key.getByLabel('Owner Name').fill(`Cosigner${i + 1}`);
      await key.getByLabel('Derivation Path').fill(k.derivationPath);
      await key.getByLabel('Extended Public Key (xPub)').fill(k.xpub);
      await key.getByLabel('Master Fingerprint (Optional)').fill(k.fingerprint);
      await key.getByRole('button', { name: 'Save Key' }).click();
    }
    await expect(form.getByText('Maximum keys reached')).toBeVisible();
    return form;
  };

  try {
    await openLounge(page);
    let form = await enterKeys(name);
    await form.getByRole('button', { name: 'Save Multisig Group' }).click();
    await expect(form).toBeHidden({ timeout: 30_000 });

    await expect(groupRow(page, name)).toBeVisible();
    const session2 = await page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}'));
    const listed = await page.request.post(`${session2.bitwindowdUrl}/multisig.v1.MultisigService/ListGroups`, {
      headers: { Authorization: `Bearer ${session2.bitwindowd}`, 'Content-Type': 'application/json' },
      data: {},
    });
    const saved: { groups: { name: string; keys: Key[] }[] } = await listed.json();
    const savedKeys = saved.groups.find((g) => g.name === name)?.keys ?? [];
    expect(savedKeys).toHaveLength(3);
    form = await enterKeys(`${name} copy`, savedKeys);
    await form.getByRole('button', { name: 'Save Multisig Group' }).click();
    await expect(form.getByText('A multisig group with these keys already exists')).toBeVisible();
    await form.getByRole('button', { name: 'Close' }).click();

    await groupRow(page, name).click();
    await panel(page, name).getByRole('button', { name: 'Fund This Group' }).click();
    let step = panel(page, `Fund ${name}`);
    const address = ((await step.getByRole('button', { name: 'Copy address' }).locator('.sr-only').textContent()) ?? '').trim();
    expect(address).toMatch(/^bcrt1/);
    await step.getByRole('button', { name: 'Back' }).click();
    await panel(page, name).getByRole('button', { name: 'Close' }).click();
    execFileSync(env('WEBUI_PAY_WALLET', 'a command that pays $1 and prints the txid'), [address]);
    mine();
    await expect(groupRow(page, name)).toContainText('0.1000,0000', { timeout: 30_000 });
    await expect(txRow(page, name, /^.*Deposit/)).toHaveCount(1);

    const to = (await call<{ address: string }>(page, session, 'walletmanager.v1.WalletManagerService/GetNewAddress', {})).address;
    await groupRow(page, name).click();
    await panel(page, name).getByRole('button', { name: 'Create Transaction' }).click();
    step = panel(page, 'Create Transaction');
    await step.getByLabel('Destination Address').fill(to);
    await step.getByLabel(/^Amount/).fill('0.05');
    await step.getByRole('button', { name: 'Create Transaction' }).click();
    await expect(step).toBeHidden({ timeout: 30_000 });
    await panel(page, name).getByRole('button', { name: 'Close' }).click();
    const spend = txRow(page, name, '0.0500,0000');
    await expect(spend).toContainText('0 of 2 signatures');

    const sign = async () => {
      await spend.click();
      await panel(page, name).getByRole('button', { name: 'Sign', exact: true }).click();
      await panel(page, 'Sign Transaction Preview').getByRole('button', { name: 'Sign Transaction' }).click();
    };
    await sign();
    await expect(page.getByText(/Transaction signed successfully \(1\/2 signatures\)/)).toBeVisible({ timeout: 30_000 });
    await expect(spend).toContainText('1 of 2 signatures');

    const download = page.waitForEvent('download');
    await panel(page, name).getByRole('button', { name: /^Export PSBTs/ }).click();
    await panel(page, 'Export PSBTs').getByRole('button', { name: /^Initial PSBT/ }).click();
    const file = await (await download).path();
    expect(JSON.parse(readFileSync(file, 'utf8'))).toMatchObject({ key_owner: 'Initial', is_initial: true, is_signed: false });
    await panel(page, 'Export PSBTs').getByRole('button', { name: 'Back' }).click();

    await call(page, session, 'walletmanager.v1.WalletManagerService/SwitchWallet', { walletId: others[0].id });
    await page.reload();
    await expect(page.getByRole('heading', { name: 'Multisig Lounge' })).toBeVisible();
    await otherAction(page, 'Import PSBT').click();
    step = panel(page, 'Import PSBT');
    await step.getByRole('button', { name: 'Select Multisig Group' }).click();
    await page.getByRole('menuitem', { name: `${name} (2 of 3)` }).click();
    await step.getByLabel('Choose File').setInputFiles(file);
    await expect(step.getByText('Choose different file')).toBeVisible();
    await step.getByRole('button', { name: 'Import' }).click();
    await expect(page.getByText('PSBT imported successfully (unsigned)')).toBeVisible({ timeout: 30_000 });

    await sign();
    await expect(page.getByText(/Transaction signed successfully \(2\/2 signatures\)/)).toBeVisible({ timeout: 30_000 });
    await expect(spend).toContainText('Ready to combine');

    await panel(page, name).getByRole('button', { name: 'Combine & Broadcast' }).click();
    step = panel(page, 'Combine & Broadcast');
    await step.getByRole('button', { name: 'Combine & Broadcast' }).click();
    await expect(page.getByText(/^Transaction broadcast: [0-9a-f]{64}$/)).toBeVisible({ timeout: 30_000 });
    await panel(page, name).getByRole('button', { name: 'Close' }).click();
    mine(6);
    await expect(spend).toContainText('Confirmed', { timeout: 30_000 });
    await expect(groupRow(page, name)).not.toContainText('0.1000,0000');
  } finally {
    await call(page, session, 'walletmanager.v1.WalletManagerService/SwitchWallet', { walletId: first });
  }
});

test('a group imports from its txid and a key saves to a file', async ({ page }) => {
  const session = await signIn(page);
  const bitwindowd = await page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}'));
  const res = await page.request.post(`${bitwindowd.bitwindowdUrl}/multisig.v1.MultisigService/ListGroups`, {
    headers: { Authorization: `Bearer ${bitwindowd.bitwindowd}`, 'Content-Type': 'application/json' },
    data: {},
  });
  expect(res.status()).toBe(200);
  const groups: { groups?: { name: string; txid?: string }[] } = await res.json();
  expect(session).not.toBe('');
  await openLounge(page);
  const published = (groups.groups ?? []).find((g) => g.txid);
  test.skip(!published, 'No published group: run the 2-of-3 test first.');
  await otherAction(page, 'Import from TXID').click();
  let step = panel(page, 'Import from TXID');
  await step.getByLabel('Transaction ID (TXID)').fill(published?.txid ?? '');
  await step.getByRole('button', { name: 'Import' }).click();
  await expect(page.getByText(`Successfully imported multisig: ${published?.name}`)).toBeVisible({ timeout: 30_000 });

  await page.getByRole('button', { name: 'Get Key' }).click();
  step = panel(page, 'Get Multisig Key');
  await expect(step.getByRole('button', { name: /^Extended Public Key/ })).toContainText('tpub');
  const download = page.waitForEvent('download');
  await step.getByRole('button', { name: 'Save Key' }).click();
  const saved = JSON.parse(readFileSync(await (await download).path(), 'utf8'));
  expect(saved).toMatchObject({ is_wallet: true });
  expect(saved.xpub).toMatch(/^tpub/);
});

test('the lounge fits the screen and its panels open', async ({ page }) => {
  await signIn(page);
  await openLounge(page);
  await expect(page.getByRole('heading', { name: 'Transactions' })).toBeVisible();
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(overflow).toBeLessThanOrEqual(0);
  await page.getByRole('button', { name: 'New Group' }).click();
  const form = panel(page, 'New Multisig Group');
  const box = await form.boundingBox();
  const width = page.viewportSize()?.width ?? 0;
  expect((box?.x ?? -1) >= 0 && (box?.x ?? 0) + (box?.width ?? 0) <= width).toBe(true);
  await form.getByRole('button', { name: 'Close' }).click();
  await expect(form).toBeHidden();
});
