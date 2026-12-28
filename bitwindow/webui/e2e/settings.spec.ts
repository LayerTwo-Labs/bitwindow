import { existsSync, mkdtempSync, readdirSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { crc32, deflateSync } from 'node:zlib';
import { expect, type Page, test } from '@playwright/test';
import { openMenuItem, openTab } from './shell';

function env(name: string, hint: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Set ${name} to ${hint}`);
  }
  return value;
}

async function signIn(page: Page) {
  const token = readFileSync(env('WEBUI_COOKIE', 'the .auth.cookie file of drivechaind'), 'utf8').trim();
  await page.goto('/login');
  await page.getByLabel('Login token').fill(token);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: 'Coin News' })).toBeVisible();
}

const phone = (page: Page) => (page.viewportSize()?.width ?? 1280) < 640;

/** Opens a settings section from the gear menu, through the section list on a phone. */
async function openSection(page: Page, label: string) {
  await openMenuItem(page, 'Settings');
  await expect(page).toHaveURL(/\/settings/);
  const nav = page.getByRole('navigation', { name: 'Settings sections' });
  const panel = page.getByRole('region', { name: label, exact: true });
  if (!phone(page) && (await panel.isVisible())) {
    return;
  }
  await nav.getByRole('button', { name: label, exact: true }).click();
  await expect(panel).toBeVisible();
}

test('the node mode section shows full mode', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Node Mode');
  await expect(page.getByRole('switch', { name: 'Full Node' })).toHaveAttribute('aria-checked', 'true');
});

test('a network switch asks to confirm and cancels', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Network');
  const select = page.getByRole('region', { name: 'Bitcoin Network' }).getByRole('button', { name: 'Network' });
  await expect(select).toHaveText('Regtest');
  await select.click();
  await page.getByRole('menuitem', { name: 'Signet' }).click();
  await expect(page.getByText('Switch Bitcoin Network')).toBeVisible();
  await expect(page.getByRole('button', { name: /^Switch to / })).toBeEnabled();
  await page.getByRole('button', { name: 'Cancel' }).click();
  await expect(select).toHaveText('Regtest');
});

test('the theme changes and stays after a reload', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Appearance');
  const mode = page.getByRole('button', { name: 'Mode', exact: true });
  await mode.click();
  await page.getByRole('menuitem', { name: 'Dark' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await page.reload();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await mode.click();
  await page.getByRole('menuitem', { name: 'System' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'system');
});

test('the unit stays after a reload and a route change', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Appearance');
  const unit = page.getByRole('button', { name: 'Unit', exact: true });
  await unit.click();
  await page.getByRole('menuitem', { name: 'Szats' }).click();
  await page.reload();
  await expect(unit).toHaveText('Szats');
  await page.goto('/wallet');
  await expect(page.getByText('szats', { exact: true }).first()).toBeVisible();
  await openSection(page, 'Appearance');
  await unit.click();
  await page.getByRole('menuitem', { name: 'ECX' }).click();
  await expect(unit).toHaveText('ECX');
});

test('a wallet rename saves at once', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Wallet');
  await page.getByRole('button', { name: 'Edit Regtest Wallet' }).click();
  const dialog = page.getByRole('region', { name: 'Edit Wallet' });
  await dialog.getByLabel('Wallet Name').fill('Web Wallet');
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toBeHidden();
  await page.getByRole('button', { name: 'Edit Web Wallet' }).click();
  await dialog.getByLabel('Wallet Name').fill('Regtest Wallet');
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(page.getByRole('button', { name: 'Edit Regtest Wallet' })).toBeVisible();
});

test('a reset lists the files and asks to confirm', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Reset');
  await page.getByRole('switch', { name: 'Log Files' }).click();
  await page.getByRole('button', { name: 'Reset Selected' }).click();
  await expect(page.getByText('Confirm Deletion')).toBeVisible();
  await expect(page.getByText(/^The following \d+ items will be deleted:$/)).toBeVisible();
  await expect(page.getByRole('list', { name: 'Paths' }).getByText('└── /', { exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Delete \d+ Items$/ })).toBeEnabled();
  await page.getByRole('button', { name: 'Cancel' }).click();
  await expect(page.getByRole('button', { name: 'Reset Selected' })).toBeVisible();
});

test('the soft forks card opens the soft forks settings', async ({ page }) => {
  await signIn(page);
  await openTab(page, 'Home');
  await page.getByRole('button', { name: /^Soft Forks/ }).click();
  await expect(page).toHaveURL(/\/settings\?section=soft-forks$/);
  await expect(page.getByText('BIP300301').first()).toBeVisible();
});

const editHome = (page: Page) => page.getByRole('button', { name: /^Edit Home Page/ }).click();

test('the homepage edit removes a widget and stays after a reload', async ({ page }) => {
  await signIn(page);
  await openTab(page, 'Home');
  const quote = page.getByRole('main').getByRole('figure');
  await expect(quote).toBeVisible();
  await editHome(page);
  await page.getByRole('button', { name: 'Remove Quotes' }).click();
  await page.getByRole('button', { name: 'Done' }).click();
  await expect(quote).toBeHidden();
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Drivechain Activity' })).toBeVisible();
  await expect(quote).toBeHidden();

  await editHome(page);
  await page.getByRole('button', { name: 'Add Widget' }).click();
  await page.getByRole('dialog', { name: 'Add Widget' }).getByRole('button', { name: 'Quotes' }).click();
  await page.getByRole('dialog', { name: 'Quotes' }).getByRole('button', { name: 'Add' }).click();
  await page.getByRole('button', { name: 'Done' }).click();
  await expect(quote).toBeVisible();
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

test('paranoid mode goes to the app settings file', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Advanced');
  const toggle = page.getByRole('switch', { name: 'Paranoid Mode' });
  await expect(toggle).toHaveAttribute('aria-checked', 'false');
  await expect(page.getByText(/^Lock chains_config\.json/)).toBeVisible();
  await toggle.click();
  await expect(toggle).toHaveAttribute('aria-checked', 'true');
  expect(paranoidOnDisk()).toBe(true);

  await page.reload();
  await expect(page.getByRole('switch', { name: 'Paranoid Mode' })).toHaveAttribute('aria-checked', 'true');
  await page.getByRole('switch', { name: 'Paranoid Mode' }).click();
  await expect(page.getByRole('switch', { name: 'Paranoid Mode' })).toHaveAttribute('aria-checked', 'false');
  expect(paranoidOnDisk()).toBe(false);
});

test('a data directory change offers the restart', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Network');
  await expect(page.getByRole('region', { name: 'Bitcoin Network' }).getByRole('button', { name: 'Network' })).toHaveText('Regtest');
  await expect(page.getByRole('textbox', { name: 'Data Directory' })).toBeHidden();

  await localCall(page, '/orchestrator.v1.BitcoinConfService/SetBitcoinConfigDataDir', { network: 'regtest', dataDir: coreDataDir() });
  await page.reload();
  await openSection(page, 'Network');
  const path = page.getByRole('textbox', { name: 'Data Directory' });
  await expect(path).toHaveValue(coreDataDir());
  await page.getByRole('button', { name: 'Change', exact: true }).click();
  const dialog = page.getByRole('region', { name: 'Change Data Directory' });
  await expect(dialog.getByLabel('Data Directory', { exact: true })).toHaveValue(coreDataDir());
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toBeHidden();
  await expect(page.getByText('Apply Changes')).toBeHidden();

  await page.getByRole('button', { name: 'Change', exact: true }).click();
  await dialog.getByLabel('Data Directory', { exact: true }).fill(mkdtempSync(join(tmpdir(), 'bitwindow-datadir-')));
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(page.getByText('Apply Changes')).toBeVisible();
  await expect(page.getByText(/Bitcoin Core needs to restart for the new data directory/)).toBeVisible();
  await expect(page.getByRole('button', { name: 'Restart Now' })).toBeEnabled();
  await page.getByRole('button', { name: 'Cancel' }).click();

  await openSection(page, 'Network');
  await page.getByRole('button', { name: 'Clear data directory' }).click();
  const clear = page.getByRole('region', { name: 'Clear Data Directory' });
  await clear.getByRole('button', { name: 'Clear' }).click();
  await expect(clear).toBeHidden();
  await expect(path).toBeHidden();
});

test('a wallet picture is placed, saved and removed', async ({ page }) => {
  await signIn(page);
  await openSection(page, 'Wallet');
  const before = pictureFiles();
  await page.getByRole('button', { name: 'Edit Regtest Wallet' }).click();
  await page.getByLabel('Wallet picture file').setInputFiles({ name: 'me.png', mimeType: 'image/png', buffer: testPicture() });
  const place = page.getByRole('region', { name: 'Place the Picture' });
  await expect(place.getByText('Drag the picture. Scroll to zoom.')).toBeVisible();
  await place.getByRole('button', { name: 'Use the Picture' }).click();
  const dialog = page.getByRole('region', { name: 'Edit Wallet' });
  await expect(dialog.getByRole('button', { name: 'Remove Picture' })).toBeVisible();
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toBeHidden();
  await expect.poll(() => pictureFiles().length).toBe(before.length + 1);

  await page.reload();
  await page.getByRole('button', { name: 'Edit Regtest Wallet' }).click();
  await expect(dialog.locator('[style*="data:image/png"]')).toBeVisible();
  await dialog.getByRole('button', { name: 'Remove Picture' }).click();
  await expect(dialog.locator('[style*="data:image/png"]')).toHaveCount(0);
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toBeHidden();
  await expect.poll(() => pictureFiles().length).toBe(before.length);
});

test('the homepage adds the sidechains widget', async ({ page }) => {
  await signIn(page);
  await openTab(page, 'Home');
  await editHome(page);
  await page.getByRole('button', { name: 'Add Widget' }).click();
  await page.getByRole('dialog', { name: 'Add Widget' }).getByRole('button', { name: 'Sidechains' }).click();
  await page.getByRole('dialog', { name: 'Sidechains' }).getByRole('button', { name: 'Add' }).click();
  await page.getByRole('button', { name: 'Done' }).click();
  await expect(page.getByRole('table', { name: 'Sidechain slots' })).toBeVisible();

  await editHome(page);
  await page.getByRole('button', { name: 'Remove Sidechains' }).click();
  await page.getByRole('button', { name: 'Done' }).click();
  await expect(page.getByRole('table', { name: 'Sidechain slots' })).toBeHidden();
});
