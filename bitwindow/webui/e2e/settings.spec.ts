import { existsSync, mkdtempSync, readdirSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { crc32, deflateSync } from 'node:zlib';
import { expect, type Page, test } from '@playwright/test';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

const walletPassword = () => env('WEBUI_WALLET_PASSWORD', 'the password of the drivechaind wallet');

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
}

const phone = (page: Page) => (page.viewportSize()?.width ?? 1280) < 640;

/** Opens a settings section from the gear menu, through the section list on a phone. */
async function openSection(page: Page, label: string) {
  await page.getByRole('button', { name: 'Settings' }).click();
  await page.getByRole('menuitem', { name: 'Settings' }).click();
  await expect(page).toHaveURL(/\/settings/);
  const nav = page.getByRole('navigation', { name: 'Settings sections' });
  await nav.getByRole('button', { name: label, exact: true }).click();
  if (phone(page)) {
    await expect(page.getByRole('main').getByRole('button', { name: label, exact: true })).toBeVisible();
    return;
  }
  await expect(nav.getByRole('button', { name: label, exact: true })).toHaveAttribute('aria-current', 'page');
}

test('the node mode section shows full mode', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Node mode');
  await expect(page.getByRole('switch', { name: 'Full mode' })).toHaveAttribute('aria-checked', 'true');
});

test('a network switch needs the wallet password', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Network');
  const select = page.getByRole('combobox', { name: 'Network' });
  await expect(select).toHaveValue('regtest');
  await select.selectOption('signet');
  await expect(page.getByText('Switch Bitcoin Network')).toBeVisible();
  await page.getByLabel('Wallet password').fill('wrong password');
  await page.getByRole('button', { name: /^Switch to / }).click();
  await expect(page.getByText('Incorrect password')).toBeVisible();
  await page.getByRole('button', { name: 'Cancel' }).click();
  await expect(select).toHaveValue('regtest');
});

test('the theme changes and stays after a reload', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Appearance');
  await page.getByRole('button', { name: 'System theme' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await page.reload();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await page.getByRole('button', { name: 'Dark theme' }).click();
  await page.getByRole('button', { name: 'Light theme' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'system');
});

test('a wallet rename needs the wallet password', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Wallet');
  await page.getByRole('button', { name: 'Edit Regtest Wallet' }).click();
  const dialog = page.getByRole('dialog', { name: 'Edit wallet' });
  await dialog.getByLabel('Wallet name').fill('Web Wallet');
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog.getByText('Incorrect password')).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toBeHidden();
  await page.getByRole('button', { name: 'Edit Web Wallet' }).click();
  await dialog.getByLabel('Wallet name').fill('Regtest Wallet');
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(page.getByRole('button', { name: 'Edit Regtest Wallet' })).toBeVisible();
});

test('a reset lists the files and needs the wallet password', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Reset');
  await page.getByRole('checkbox', { name: 'Log files' }).click();
  await page.getByRole('button', { name: 'Reset Selected' }).click();
  await expect(page.getByText('Confirm Deletion')).toBeVisible();
  await expect(page.getByText(/^The following \d+ items will be deleted:$/)).toBeVisible();
  await page.getByLabel('Wallet password').fill('wrong password');
  await page.getByRole('button', { name: /^Delete \d+ items$/ }).click();
  await expect(page.getByText('Incorrect password')).toBeVisible();
  await page.getByRole('button', { name: 'Cancel' }).click();
  await expect(page.getByRole('button', { name: 'Reset Selected' })).toBeVisible();
});

test('the soft forks card opens the soft forks settings', async ({ page }) => {
  await signIn(page);
  await page.getByRole('link', { name: 'Overview' }).first().click();
  await page.getByRole('button', { name: 'Manage' }).click();
  await expect(page).toHaveURL(/\/settings\?section=soft-forks$/);
  await expect(page.getByText('BIP300301').first()).toBeVisible();
});

test('the homepage edit removes a widget and stays after a reload', async ({ page }) => {
  await signIn(page);
  await page.getByRole('link', { name: 'Overview' }).first().click();
  await expect(page.getByRole('heading', { name: 'Soft forks' })).toBeVisible();
  await page.getByRole('button', { name: 'Edit homepage' }).click();
  await page.getByRole('button', { name: 'Remove Soft forks' }).click();
  await page.getByRole('button', { name: 'Done' }).click();
  await expect(page.getByRole('heading', { name: 'Soft forks' })).toBeHidden();
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Latest Chain Activity' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Soft forks' })).toBeHidden();

  await page.getByRole('button', { name: 'Edit homepage' }).click();
  await page.getByRole('button', { name: 'Add Widget' }).click();
  await page.getByRole('dialog', { name: 'Add Widget' }).getByRole('button', { name: 'Soft forks' }).click();
  await page.getByRole('dialog', { name: 'Soft forks' }).getByRole('button', { name: 'Add' }).click();
  await page.getByRole('button', { name: 'Done' }).click();
  await expect(page.getByRole('heading', { name: 'Soft forks' })).toBeVisible();
});

const appDir = () => dirname(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'));
const coreDataDir = () => process.env.WEBUI_CORE_DATADIR ?? join(dirname(appDir()), 'Ecash');

/** Calls drivechaind with the local token, as the desktop app does. */
async function localCall(page: Page, path: string, body: unknown) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  const res = await page.request.post(path, { headers: { Authorization: `Bearer ${token}` }, data: body });
  expect(res.ok()).toBe(true);
  return res.json();
}

function paranoidOnDisk(): boolean {
  const file = join(appDir(), 'settings.json');
  if (!existsSync(file)) {
    return false;
  }
  const values = JSON.parse(readFileSync(file, 'utf8')) as Record<string, string>;
  return (JSON.parse(values.bitwindow_settings ?? '{}') as { paranoidMode?: boolean }).paranoidMode === true;
}

function pictureFiles(): string[] {
  const dir = join(appDir(), 'wallet_pictures');
  return existsSync(dir) ? readdirSync(dir) : [];
}

function chunk(type: string, data: Buffer): Buffer {
  const head = Buffer.alloc(8);
  head.writeUInt32BE(data.length, 0);
  head.write(type, 4, 'ascii');
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([head.subarray(4), data])) >>> 0, 0);
  return Buffer.concat([head, data, crc]);
}

/** A 64 x 40 PNG with a left half in orange and a right half in blue. */
function testPicture(): Buffer {
  const width = 64;
  const height = 40;
  const rows: Buffer[] = [];
  for (let y = 0; y < height; y++) {
    const row = Buffer.alloc(1 + width * 3);
    for (let x = 0; x < width; x++) {
      row.set(x < width / 2 ? [255, 107, 53] : [25, 118, 210], 1 + x * 3);
    }
    rows.push(row);
  }
  const header = Buffer.alloc(13);
  header.writeUInt32BE(width, 0);
  header.writeUInt32BE(height, 4);
  header.set([8, 2, 0, 0, 0], 8);
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', header),
    chunk('IDAT', deflateSync(Buffer.concat(rows))),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

test('paranoid mode needs the wallet password and goes to the app settings file', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Advanced');
  const toggle = page.getByRole('switch', { name: 'Paranoid mode' });
  await expect(toggle).toHaveAttribute('aria-checked', 'false');
  await expect(page.getByText(/^Lock chains_config\.json/)).toBeVisible();
  await toggle.click();
  const dialog = page.getByRole('dialog', { name: 'Paranoid mode' });
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Turn on' }).click();
  await expect(dialog.getByText('Incorrect password')).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Turn on' }).click();
  await expect(dialog).toBeHidden();
  await expect(toggle).toHaveAttribute('aria-checked', 'true');
  expect(paranoidOnDisk()).toBe(true);

  await page.reload();
  await expect(page.getByRole('switch', { name: 'Paranoid mode' })).toHaveAttribute('aria-checked', 'true');
  await page.getByRole('switch', { name: 'Paranoid mode' }).click();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Turn off' }).click();
  await expect(page.getByRole('switch', { name: 'Paranoid mode' })).toHaveAttribute('aria-checked', 'false');
  expect(paranoidOnDisk()).toBe(false);
});

test('a data directory change needs the wallet password and offers the restart', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Network');
  await expect(page.getByRole('combobox', { name: 'Network' })).toHaveValue('regtest');
  await expect(page.getByRole('textbox', { name: 'Data directory path' })).toBeHidden();

  await localCall(page, '/orchestrator.v1.BitcoinConfService/SetBitcoinConfigDataDir', { network: 'regtest', dataDir: coreDataDir() });
  await page.reload();
  const path = page.getByRole('textbox', { name: 'Data directory path' });
  await expect(path).toHaveValue(coreDataDir());
  await page.getByRole('button', { name: 'Change', exact: true }).click();
  const dialog = page.getByRole('dialog', { name: 'Change data directory' });
  await expect(dialog.getByLabel('Data directory', { exact: true })).toHaveValue(coreDataDir());
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toBeHidden();
  await expect(page.getByText('Apply Changes')).toBeHidden();

  await page.getByRole('button', { name: 'Change', exact: true }).click();
  await dialog.getByLabel('Data directory', { exact: true }).fill(mkdtempSync(join(tmpdir(), 'bitwindow-datadir-')));
  await dialog.getByLabel('Wallet password').fill('wrong password');
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog.getByText('Incorrect password')).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(page.getByText('Apply Changes')).toBeVisible();
  await expect(page.getByText(/Bitcoin Core needs to restart for the new data directory/)).toBeVisible();
  await page.getByLabel('Wallet password').fill('wrong password');
  await page.getByRole('button', { name: 'Restart Now' }).click();
  await expect(page.getByText('Incorrect password')).toBeVisible();
  await page.getByRole('button', { name: 'Cancel' }).click();

  await page.getByRole('button', { name: 'Data directory actions' }).click();
  await page.getByRole('menuitem', { name: 'Clear' }).click();
  const clear = page.getByRole('dialog', { name: 'Clear data directory' });
  await clear.getByLabel('Wallet password').fill(walletPassword());
  await clear.getByRole('button', { name: 'Clear' }).click();
  await expect(clear).toBeHidden();
  await expect(path).toBeHidden();
});

test('a wallet picture is placed, saved and removed with the wallet password', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Wallet');
  const before = pictureFiles();
  await page.getByRole('button', { name: 'Edit Regtest Wallet' }).click();
  await page.getByLabel('Wallet picture file').setInputFiles({ name: 'me.png', mimeType: 'image/png', buffer: testPicture() });
  const place = page.getByRole('dialog', { name: 'Place the picture' });
  await expect(place.getByText('Drag the picture. Scroll to zoom.')).toBeVisible();
  await place.getByLabel('Zoom').fill('2');
  await place.getByRole('button', { name: 'Use the picture' }).click();
  const dialog = page.getByRole('dialog', { name: 'Edit wallet' });
  await expect(dialog.getByRole('button', { name: 'Remove' })).toBeVisible();
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toBeHidden();
  await expect.poll(() => pictureFiles().length).toBe(before.length + 1);

  await page.reload();
  await page.getByRole('button', { name: 'Edit Regtest Wallet' }).click();
  await expect(dialog.locator('[style*="data:image/png"]')).toBeVisible();
  await dialog.getByRole('button', { name: 'Remove' }).click();
  await expect(dialog.locator('[style*="data:image/png"]')).toHaveCount(0);
  await dialog.getByLabel('Wallet password').fill(walletPassword());
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toBeHidden();
  await expect.poll(() => pictureFiles().length).toBe(before.length);
});

test('the homepage adds the sidechains widget', async ({ page }) => {
  await signIn(page);
  await page.getByRole('link', { name: 'Overview' }).first().click();
  await page.getByRole('button', { name: 'Edit homepage' }).click();
  await page.getByRole('button', { name: 'Add Widget' }).click();
  await page.getByRole('dialog', { name: 'Add Widget' }).getByRole('button', { name: 'Sidechains' }).click();
  await page.getByRole('dialog', { name: 'Sidechains' }).getByRole('button', { name: 'Add' }).click();
  await page.getByRole('button', { name: 'Done' }).click();
  await expect(page.getByRole('table', { name: 'Sidechain slots' })).toBeVisible();

  await page.getByRole('button', { name: 'Edit homepage' }).click();
  await page.getByRole('button', { name: 'Remove Sidechains' }).click();
  await page.getByRole('button', { name: 'Done' }).click();
  await expect(page.getByRole('table', { name: 'Sidechain slots' })).toBeHidden();
});
