import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { openMenuItem, openTab } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const walletPassword = () => env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet');
const testMnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

async function core<T>(page: Page, session: string, method: string, params: unknown[]): Promise<T> {
  const res = await page.request.post('/orchestrator.v1.OrchestratorService/CoreRawCall', {
    headers: {
      Authorization: `Bearer ${session}`,
      'Content-Type': 'application/json',
      'X-Wallet-Password': Buffer.from(walletPassword()).toString('base64'),
    },
    data: { method, paramsJson: JSON.stringify(params) },
  });
  expect(res.status(), `${method}: ${await res.text()}`).toBe(200);
  return JSON.parse((await res.json()).resultJson);
}

/** The addresses that Core derives for a descriptor template with a "*" index. */
async function coreAddresses(page: Page, session: string, descriptor: string, from: number, to: number): Promise<string[]> {
  const info = await core<{ checksum: string }>(page, session, 'getdescriptorinfo', [descriptor]);
  return core<string[]>(page, session, 'deriveaddresses', [`${descriptor}#${info.checksum}`, [from, to]]);
}

const table = (page: Page) => page.getByRole('table', { name: 'Derived Addresses' });

/** The full addresses of the table, from the title of each address cell. */
async function shownAddresses(page: Page): Promise<string[]> {
  const rows = table(page).getByRole('row');
  await expect(rows).toHaveCount(21);
  return rows.locator('[role=cell]:nth-child(2) span').evaluateAll((spans) => spans.map((s) => s.getAttribute('title') ?? ''));
}

async function xprv(page: Page, phone: boolean): Promise<string> {
  await page.getByRole('button', { name: 'Show', exact: true }).click();
  const label = page.getByText(phone ? 'XPRIV' : 'XPRIV:', { exact: true });
  const value = (await label.locator('xpath=following-sibling::div').textContent()) ?? '';
  expect(value).toMatch(/^tprv/);
  await page.getByRole('button', { name: 'Hide', exact: true }).click();
  return value;
}

async function derive(page: Page) {
  await page.getByRole('button', { name: 'Derive Addresses' }).click();
  await expect(table(page).getByRole('row')).toHaveCount(21);
}

async function noSecretsStored(page: Page, secrets: string[]) {
  const stored = await page.evaluate(() =>
    [JSON.stringify({ ...sessionStorage }), JSON.stringify({ ...localStorage }), window.location.href].join('\n'),
  );
  for (const secret of secrets) {
    expect(stored).not.toContain(secret);
  }
}

test('the HD wallet explorer derives the keys that Core derives', async ({ page }, info) => {
  test.setTimeout(180_000);
  const phone = info.project.name !== 'desktop';
  const session = await signIn(page);
  await openMenuItem(page, 'HD Wallet Explorer');
  await expect(page).toHaveURL(/\/hd-wallet$/);

  await page.getByLabel('Wallet password').fill('wrong password');
  await page.getByRole('button', { name: 'Continue' }).click();
  await expect(page.getByText('wrong wallet password')).toBeVisible();
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Continue' }).click();
  await expect(table(page)).toBeVisible();
  await expect(page.getByLabel('Derivation Path')).toHaveValue("m/84'/1'/0'/0");

  if (phone) {
    await page.getByRole('button', { name: 'Use Wallet' }).click();
  } else {
    await page.getByRole('button', { name: 'Mnemonic Seed menu' }).click();
    await page.getByRole('menuitem', { name: 'Use Wallet' }).click();
  }
  await expect(page.getByLabel('Mnemonic Seed', { exact: true })).not.toHaveValue('');
  await expect(page.getByLabel('Mnemonic Seed', { exact: true })).toHaveAttribute('type', 'password');
  const walletMnemonic = await page.getByLabel('Mnemonic Seed', { exact: true }).inputValue();
  const walletPath = await page.getByLabel('Derivation Path').inputValue();
  await derive(page);
  const walletXprv = await xprv(page, phone);
  const walletAddresses = await shownAddresses(page);
  const walletAccount = walletPath.replace(/^m\//, '').replaceAll("'", 'h');
  const purpose = walletPath.split('/')[1];
  const wrap = purpose === "84'" ? 'wpkh' : purpose === "86'" ? 'tr' : 'pkh';
  expect(walletAddresses).toEqual(await coreAddresses(page, session, `${wrap}(${walletXprv}/${walletAccount}/*)`, 0, 19));

  await page.getByLabel('Mnemonic Seed', { exact: true }).fill(testMnemonic);
  await page.getByLabel('Derivation Path').fill("m/84'/1'/0'/0");
  await expect(table(page).getByText('Enter a mnemonic and derivation path to derive addresses')).toBeVisible();
  await derive(page);
  const testXprv = await xprv(page, phone);
  expect(await shownAddresses(page)).toEqual(await coreAddresses(page, session, `wpkh(${testXprv}/84h/1h/0h/0/*)`, 0, 19));
  await page.getByRole('button', { name: 'Next' }).click();
  await expect(page.getByText('Page 2')).toBeVisible();
  await expect(table(page).getByRole('row').nth(1)).toContainText('/20');
  expect(await shownAddresses(page)).toEqual(await coreAddresses(page, session, `wpkh(${testXprv}/84h/1h/0h/0/*)`, 20, 39));

  await page.getByLabel('Derivation Path').fill("m/44'/1'/0'/1");
  await derive(page);
  expect(await shownAddresses(page)).toEqual(await coreAddresses(page, session, `pkh(${testXprv}/44h/1h/0h/1/*)`, 0, 19));

  await page.getByRole('button', { name: 'Show Private Keys' }).click();
  const wif = (await table(page).getByRole('row').nth(1).locator('[role=cell]').last().textContent()) ?? '';
  expect(wif).toMatch(/^c[1-9A-HJ-NP-Za-km-z]{51}$/);
  await page.getByRole('button', { name: 'Hide Private Keys' }).click();

  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(overflow).toBeLessThanOrEqual(0);

  if (phone) {
    await page.getByRole('button', { name: 'Back' }).click();
  } else {
    await openTab(page, 'Overview');
  }
  await expect(page).not.toHaveURL(/hd-wallet/);
  await noSecretsStored(page, [walletMnemonic, testMnemonic, walletXprv, testXprv, wif, walletPassword()]);
  if (phone) {
    await page.goForward();
  } else {
    await page.goBack();
  }
  await expect(page.getByLabel('Wallet password')).toBeVisible();
  await expect(table(page)).toHaveCount(0);
  await noSecretsStored(page, [walletMnemonic, testMnemonic, walletXprv, testXprv, wif]);
});

test('the explorer shows the use of a wallet key after a payment', async ({ page }, info) => {
  test.skip(info.project.name !== 'desktop', 'one payment is sufficient');
  test.setTimeout(120_000);
  await signIn(page);
  await page.goto('/hd-wallet');
  await page.getByLabel('Wallet password').fill(walletPassword());
  await page.getByRole('button', { name: 'Continue' }).click();
  await page.getByRole('button', { name: 'Mnemonic Seed menu' }).click();
  await page.getByRole('menuitem', { name: 'Use Wallet' }).click();
  await expect(page.getByLabel('Mnemonic Seed', { exact: true })).not.toHaveValue('');
  await derive(page);
  await expect(page.getByRole('columnheader', { name: 'Used' })).toBeVisible();
  const rows = table(page).getByRole('row');
  const unused = rows.filter({ has: page.getByRole('cell', { name: 'No', exact: true }) }).first();
  const address = (await unused.locator('[role=cell]:nth-child(2) span').getAttribute('title')) ?? '';
  expect(address).not.toBe('');
  execFileSync(env('WEBUI_PAY_ADDRESS', 'a command that pays 0.1 to an address'), [address]);
  const paid = rows.filter({ has: page.locator(`span[title="${address}"]`) });
  await expect(paid.getByRole('cell', { name: 'Yes', exact: true })).toBeVisible({ timeout: 30_000 });
  await expect(paid).toContainText('0.1000,0000');
});
