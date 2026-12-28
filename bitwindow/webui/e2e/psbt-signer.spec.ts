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

async function signIn(page: Page): Promise<string> {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
  return page.evaluate(() => JSON.parse(localStorage.getItem('bitwindow.session') ?? '{}').drivechaind ?? '');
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
  await openMenuItem(page, 'PSBT Signer');
  await expect(page).toHaveURL(/\/psbt-signer$/);

  const home = page.getByRole('region', { name: 'PSBT Signer' });
  await home.getByLabel('PSBT', { exact: true }).fill(unsigned);
  const decoded = await call<{ inputs: unknown[]; feeSats: string }>(page, session, 'DecodeTransaction', {
    input: unsigned,
  });
  await expect(home.getByText(`0 of ${decoded.inputs.length} inputs signed`)).toBeVisible();
  await expect(home.getByText('Pays', { exact: true }).first()).toBeVisible();
  await home.getByRole('button', { name: 'Sign with External Signer' }).click();

  const exporter = page.getByRole('region', { name: 'External Signer (Airgap)' });
  await expect(exporter.getByText(/^(Frame \d+ of \d+|Single frame)$/)).toBeVisible();
  await expect(exporter.getByRole('img', { name: 'qr code' })).toBeVisible();
  const download = page.waitForEvent('download');
  await exporter.getByRole('button', { name: /^Save \.psbt/ }).click();
  const saved = await (await download).path();
  expect(readFileSync(saved).equals(Buffer.from(unsigned, 'base64'))).toBe(true);
  await exporter.getByRole('button', { name: 'Next: Import Signed' }).click();

  const importer = page.getByRole('region', { name: 'Import the Signed PSBT' });
  const pasted = importer.getByLabel('Or Paste Signed PSBT (Base64)');
  if (phone) {
    await pasted.fill(signed);
  } else {
    const chooser = page.waitForEvent('filechooser');
    await importer.getByRole('button', { name: /^Load from File/ }).click();
    await (await chooser).setFiles({
      name: 'signed.psbt',
      mimeType: 'application/octet-stream',
      buffer: Buffer.from(signed, 'base64'),
    });
    await expect(pasted).toHaveValue(signed);
  }

  await importer.getByRole('button', { name: 'Confirm Signed' }).click();
  await expect(importer).toBeHidden({ timeout: 15_000 });

  await expect(home.getByText('Broadcast', { exact: true })).toBeVisible();
  const txid = (await home.getByRole('button').filter({ hasText: 'TXID' }).locator('[title]').getAttribute('title')) ?? '';
  expect(txid).toMatch(/^[0-9a-f]{64}$/);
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
