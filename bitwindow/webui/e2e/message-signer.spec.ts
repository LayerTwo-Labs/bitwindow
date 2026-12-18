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

function coreCli(...args: string[]): string {
  const cli = env('WEBUI_BCLI', 'a bitcoin-cli command for the kit node');
  const wallet = env('WEBUI_BCLI_WALLET', 'a Core wallet with private keys, such as miner');
  return execFileSync(cli, [`-rpcwallet=${wallet}`, ...args])
    .toString()
    .trim();
}

type Session = { drivechaind: string; bitwindowd: string; bitwindowdUrl: string };

async function signIn(page: Page): Promise<Session> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}'));
}

async function legacyAddress(page: Page, session: Session): Promise<string> {
  const res = await page.request.post('/walletmanager.v1.WalletManagerService/GetNewAddress', {
    headers: { Authorization: `Bearer ${session.drivechaind}`, 'Content-Type': 'application/json' },
    data: { addressType: 'ADDRESS_TYPE_LEGACY' },
  });
  expect(res.status(), await res.text()).toBe(200);
  return (await res.json()).address;
}

const addressLabel = 'Enter a Drivechain address (e.g. n2wxQmfexkjwEPgdD6iJA7T7RtzkrnHxhFc)';

async function expectInside(page: Page, card: Locator) {
  const width = page.viewportSize()?.width ?? 0;
  const over = await card.evaluate(
    (el, w) =>
      [el, ...el.querySelectorAll('*')].filter((e) => {
        const r = e.getBoundingClientRect();
        return r.width > 0 && r.right > w + 0.5;
      }).length,
    width,
  );
  expect(over).toBe(0);
}

test('the web signs a message that Core checks, and checks a message that Core signs', async ({ page }) => {
  const session = await signIn(page);
  const address = await legacyAddress(page, session);
  const message = `BitWindow web e2e ${Date.now()}\nline two`;

  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'Sign / Verify Message' }).click();
  await expect(page).toHaveURL(/\/message-signer$/);

  const sign = page.getByRole('heading', { name: 'Sign Message' }).locator('xpath=../..');
  await sign.getByLabel(addressLabel).fill(address);
  await sign.getByPlaceholder('Message').fill(message);
  await sign.getByLabel('Wallet password').fill(`${walletPassword()}-wrong`);
  await sign.getByRole('button', { name: 'Sign Message' }).click();
  await expect(sign.getByRole('alert')).toHaveText('wrong wallet password');
  await expect(sign.getByLabel('Signature', { exact: true })).toHaveValue('');

  await sign.getByLabel('Wallet password').fill(walletPassword());
  await sign.getByRole('button', { name: 'Sign Message' }).click();
  await expect(sign.getByLabel('Signature', { exact: true })).not.toHaveValue('');
  await expect(sign.getByRole('alert')).toHaveCount(0);
  const signature = await sign.getByLabel('Signature', { exact: true }).inputValue();
  expect(execFileSync(env('WEBUI_BCLI', ''), ['verifymessage', address, signature, message]).toString().trim()).toBe(
    'true',
  );
  await expect(sign.getByRole('button', { name: 'Copy signature' })).toBeVisible();
  await expectInside(page, sign);

  const foreign = coreCli('getnewaddress', '', 'p2sh-segwit');
  await sign.getByLabel(addressLabel).fill(foreign);
  await expect(sign.getByLabel('Signature', { exact: true })).toHaveValue('');
  await sign.getByLabel('Wallet password').fill(walletPassword());
  await sign.getByRole('button', { name: 'Sign Message' }).click();
  await expect(sign.getByRole('alert')).toHaveText(`the wallet holds no key for address ${foreign}`);

  const coreAddress = coreCli('getnewaddress', '', 'legacy');
  const coreMessage = 'Signed by Bitcoin Core';
  const coreSignature = coreCli('signmessage', coreAddress, coreMessage);

  await page.getByRole('tab', { name: 'Verify Message' }).click();
  const verify = page.getByRole('heading', { name: 'Verify Message' }).locator('xpath=../..');
  await verify.getByLabel(addressLabel).fill(coreAddress);
  await verify.getByLabel('Message', { exact: true }).fill(coreMessage);
  await verify.getByLabel('Signature', { exact: true }).fill(coreSignature);
  await verify.getByRole('button', { name: 'Verify Message' }).click();
  await expect(verify.getByText('Message verified')).toBeVisible();

  await verify.getByLabel('Message', { exact: true }).fill(`${coreMessage}.`);
  await expect(verify.getByText('Message verified')).toHaveCount(0);
  await verify.getByRole('button', { name: 'Verify Message' }).click();
  await expect(verify.getByText('Invalid signature')).toBeVisible();

  await verify.getByLabel('Message', { exact: true }).fill(message);
  await verify.getByLabel(addressLabel).fill(address);
  await verify.getByLabel('Signature', { exact: true }).fill(signature);
  await verify.getByRole('button', { name: 'Verify Message' }).click();
  await expect(verify.getByText('Message verified')).toBeVisible();

  await verify.getByLabel('Signature', { exact: true }).fill(`${signature.slice(0, -4)}AAA=`);
  await verify.getByRole('button', { name: 'Verify Message' }).click();
  await expect(verify.getByText('Invalid signature').or(verify.getByRole('alert'))).toBeVisible();

  await verify.getByLabel('Signature', { exact: true }).fill('not a signature');
  await verify.getByRole('button', { name: 'Verify Message' }).click();
  await expect(verify.getByRole('alert')).toBeVisible();
  await expect(verify.getByText('Invalid signature')).toHaveCount(0);
  await expectInside(page, verify);

  await page.getByRole('tab', { name: 'Sign Message' }).click();
  await expect(sign.getByLabel(addressLabel)).toHaveValue(foreign);
});
