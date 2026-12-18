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

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  return page.evaluate(() => JSON.parse(sessionStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
}

async function call<T>(page: Page, session: string, method: string, data: object): Promise<T> {
  const res = await page.request.post(`/walletmanager.v1.WalletManagerService/${method}`, {
    headers: { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' },
    data,
  });
  expect(res.status(), `${method}: ${await res.text()}`).toBe(200);
  return res.json();
}

/** An unsigned PSBT that spends coins of the wallet, and the same PSBT signed. */
function makePsbt(): { unsigned: string; signed: string } {
  const command = env(
    'WEBUI_MAKE_PSBT',
    'a command that prints an unsigned PSBT of the wallet, then its signed copy, one per line',
  );
  const [unsigned, signed] = execFileSync(command).toString().trim().split('\n');
  return { unsigned, signed };
}

test('an external signer signs a PSBT and the wallet broadcasts it', async ({ page }, info) => {
  const phone = info.project.name !== 'desktop';
  const session = await signIn(page);
  const { unsigned, signed } = makePsbt();
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'PSBT Signer' }).click();
  await expect(page).toHaveURL(/\/psbt-signer$/);

  await page.getByLabel('base64 PSBT').fill(unsigned);
  const decoded = await call<{ inputs: unknown[]; feeSats: string }>(page, session, 'DecodeTransaction', {
    input: unsigned,
  });
  await expect(page.getByText(`0 of ${decoded.inputs.length}`)).toBeVisible();
  await expect(page.getByText('Pays', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Sign with external signer' }).click();

  const dialog = page.getByRole('dialog', { name: 'External signer (airgap)' });
  await expect(dialog.getByText(/^(Frame \d+ of \d+|Single frame)$/)).toBeVisible();
  await expect(dialog.getByRole('img', { name: 'qr code' })).toBeVisible();
  await dialog.getByRole('button', { name: 'Signer menu' }).click();
  const download = page.waitForEvent('download');
  await page.getByRole('menuitem', { name: 'Save .psbt' }).click();
  const saved = await (await download).path();
  expect(readFileSync(saved).equals(Buffer.from(unsigned, 'base64'))).toBe(true);
  await dialog.getByRole('button', { name: 'Next: import signed' }).click();

  if (phone) {
    await dialog.getByLabel('Or paste signed PSBT (base64)').fill(signed);
  } else {
    await dialog.getByRole('button', { name: 'Signer menu' }).click();
    const chooser = page.waitForEvent('filechooser');
    await page.getByRole('menuitem', { name: 'Load from file' }).click();
    await (await chooser).setFiles({
      name: 'signed.psbt',
      mimeType: 'application/octet-stream',
      buffer: Buffer.from(signed, 'base64'),
    });
    await expect(dialog.getByLabel('Or paste signed PSBT (base64)')).toHaveValue(signed);
  }

  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Confirm signed' }).click();
  await expect(dialog.getByText('Failed to broadcast: wrong wallet password')).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Confirm signed' }).click();
  await expect(dialog).toBeHidden({ timeout: 15_000 });

  const txid = (await page.getByText(/^[0-9a-f]{64}$/).textContent()) ?? '';
  const sent = await call<{ feeSats: string }>(page, session, 'GetTransactionDetails', { txid });
  expect(sent.feeSats).toBe(decoded.feeSats);
  execFileSync(env('WEBUI_MINE', 'a command that mines one block'));
  await expect
    .poll(
      async () =>
        (await call<{ confirmations?: number }>(page, session, 'GetTransactionDetails', { txid })).confirmations ?? 0,
    )
    .toBeGreaterThan(0);
});
