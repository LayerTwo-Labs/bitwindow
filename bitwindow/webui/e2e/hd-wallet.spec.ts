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

const testMnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

async function core<T>(page: Page, session: string, method: string, params: unknown[]): Promise<T> {
  const res = await page.request.post('/orchestrator.v1.OrchestratorService/CoreRawCall', {
    headers: {
      Authorization: `Bearer ${session}`,
      'Content-Type': 'application/json',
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

const list = (page: Page) => page.getByRole('list', { name: 'Derived Addresses' });
const seed = (page: Page) => page.getByRole('region', { name: 'Seed' });
const short = (address: string) => `${address.slice(0, 6)}…${address.slice(-6)}`;

/** The short address of each row: the subtitle up to the first " · ". */
const rowTitle = 'button > div.text-left div.break-words:not(.text-ink-2)';
const rowSubtitle = 'button > div.text-left div.break-words.text-ink-2';

async function shownAddresses(page: Page): Promise<string[]> {
  const rows = list(page).getByRole('listitem');
  await expect(rows).toHaveCount(20);
  return (await rows.locator(rowSubtitle).allTextContents()).map((t) => t.split(' · ')[0]);
}

async function xprv(page: Page): Promise<string> {
  await seed(page).getByRole('button', { name: 'Show', exact: true }).click();
  const row = seed(page).getByRole('button').filter({ hasText: /^XPRIV/ });
  const value = (await row.locator('span').nth(1).textContent()) ?? '';
  expect(value).toMatch(/^tprv/);
  await seed(page).getByRole('button', { name: 'Hide', exact: true }).click();
  return value;
}

async function derive(page: Page) {
  await seed(page).getByRole('button', { name: 'Derive Addresses' }).click();
  await expect(list(page).getByRole('listitem')).toHaveCount(20);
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

  await expect(page.getByText('Enter a mnemonic and derivation path to derive addresses')).toBeVisible();
  await expect(page.getByLabel('Derivation Path')).toHaveValue("m/84'/1'/0'/0");

  await seed(page).getByRole('button', { name: 'Use Wallet' }).click();
  await expect(page.getByLabel('Mnemonic Seed', { exact: true })).not.toHaveValue('');
  await expect(page.getByLabel('Mnemonic Seed', { exact: true })).toHaveAttribute('type', 'password');
  const walletMnemonic = await page.getByLabel('Mnemonic Seed', { exact: true }).inputValue();
  const walletPath = await page.getByLabel('Derivation Path').inputValue();
  await derive(page);
  const walletXprv = await xprv(page);
  const walletAddresses = await shownAddresses(page);
  const walletAccount = walletPath.replace(/^m\//, '').replaceAll("'", 'h');
  const purpose = walletPath.split('/')[1];
  const wrap = purpose === "84'" ? 'wpkh' : purpose === "86'" ? 'tr' : 'pkh';
  expect(walletAddresses).toEqual(
    (await coreAddresses(page, session, `${wrap}(${walletXprv}/${walletAccount}/*)`, 0, 19)).map(short),
  );

  await page.getByLabel('Mnemonic Seed', { exact: true }).fill(testMnemonic);
  await page.getByLabel('Derivation Path').fill("m/84'/1'/0'/0");
  await expect(page.getByText('Enter a mnemonic and derivation path to derive addresses')).toBeVisible();
  await derive(page);
  const testXprv = await xprv(page);
  expect(await shownAddresses(page)).toEqual(
    (await coreAddresses(page, session, `wpkh(${testXprv}/84h/1h/0h/0/*)`, 0, 19)).map(short),
  );
  await page.getByRole('button', { name: 'Next' }).click();
  await expect(page.getByText(/^Page 2 · /)).toBeVisible();
  await expect(list(page).getByRole('listitem').first()).toContainText('/20');
  expect(await shownAddresses(page)).toEqual(
    (await coreAddresses(page, session, `wpkh(${testXprv}/84h/1h/0h/0/*)`, 20, 39)).map(short),
  );

  await page.getByLabel('Derivation Path').fill("m/44'/1'/0'/1");
  await derive(page);
  const first = (await coreAddresses(page, session, `pkh(${testXprv}/44h/1h/0h/1/*)`, 0, 19)).map(short);
  expect(await shownAddresses(page)).toEqual(first);

  await list(page).getByRole('listitem').first().getByRole('button').click();
  const address = page.getByRole('region', { name: "m/44'/1'/0'/1/0" });
  const full = (await address.getByRole('button').filter({ hasText: /^Address/ }).locator('span').nth(1).textContent()) ?? '';
  expect(short(full)).toBe(first[0]);
  await address.getByRole('button', { name: 'Close' }).click();

  await page.getByRole('button', { name: 'Show Private Keys' }).click();
  const subtitle = (await list(page).getByRole('listitem').first().locator(rowSubtitle).textContent()) ?? '';
  const wif = subtitle.split(' · ')[1] ?? '';
  expect(wif).toMatch(/^c[1-9A-HJ-NP-Za-km-z]{51}$/);
  await page.getByRole('button', { name: 'Hide Private Keys' }).click();

  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(overflow).toBeLessThanOrEqual(0);

  if (phone) {
    await page.getByRole('button', { name: 'Back' }).click();
  } else {
    await openTab(page, 'Home');
  }
  await expect(page).not.toHaveURL(/hd-wallet/);
  await noSecretsStored(page, [walletMnemonic, testMnemonic, walletXprv, testXprv, wif]);
  if (phone) {
    await page.goForward();
  } else {
    await page.goBack();
  }
  await expect(page.getByLabel('Mnemonic Seed', { exact: true })).toHaveValue('');
  await noSecretsStored(page, [walletMnemonic, testMnemonic, walletXprv, testXprv, wif]);
});

test('the explorer shows the use of a wallet key after a payment', async ({ page }, info) => {
  test.skip(info.project.name !== 'desktop', 'one payment is sufficient');
  test.setTimeout(120_000);
  await signIn(page);
  await page.goto('/hd-wallet');
  await seed(page).getByRole('button', { name: 'Use Wallet' }).click();
  await expect(page.getByLabel('Mnemonic Seed', { exact: true })).not.toHaveValue('');
  await derive(page);
  const rows = list(page).getByRole('listitem');
  const unused = rows.filter({ hasText: 'Not used' }).first();
  for (let i = 0; i < 20 && (await unused.count()) === 0; i++) {
    await page.getByRole('button', { name: 'Next' }).click();
    await expect(page.getByText(new RegExp(`^Page ${i + 2} · `))).toBeVisible();
  }
  await expect(unused).toBeVisible();
  const path = (await unused.locator(rowTitle).textContent()) ?? '';
  await unused.getByRole('button').click();
  const panel = page.getByRole('region', { name: path });
  const address = (await panel.getByRole('button').filter({ hasText: /^Address/ }).locator('span').nth(1).textContent()) ?? '';
  expect(address).not.toBe('');
  execFileSync(env('WEBUI_PAY_ADDRESS', 'a command that pays 0.1 to an address'), [address]);
  const paid = rows.filter({ has: page.getByText(path, { exact: true }) });
  await expect(paid).toContainText(/Used$/, { timeout: 30_000 });
  await expect(paid).toContainText('0.1000,0000');
  await expect(panel).toContainText('Yes');
});
