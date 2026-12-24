import { readFileSync } from 'node:fs';
import { create, toBinary } from '@bufbuild/protobuf';
import { expect, type Page, test } from '@playwright/test';
import { ListSidechainsResponseSchema } from '../src/gen/drivechain/v1/drivechain_pb';
import { isPhone } from './shell';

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

const tabBar = (page: Page) => page.getByRole('navigation', { name: 'Tabs' });

async function expectActive(page: Page, tab: string) {
  await expect(tabBar(page).getByRole('link', { name: tab, exact: true })).toHaveAttribute('aria-current', 'page');
}

async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(wide).toBeLessThanOrEqual(0);
}

test('a phone shows the tab bar on the tab pages and a back button on the other pages', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  await expect(page.getByRole('navigation', { name: 'Chains' })).toHaveCount(0);
  await expectActive(page, 'Overview');
  await expect(page.getByRole('link', { name: 'Send/Receive' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Wallets' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Network' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Settings' })).toHaveCount(0);
  await noOverflow(page);

  await tabBar(page).getByRole('link', { name: 'Wallet' }).click();
  await expect(page).toHaveURL(/\/wallet$/);
  await expectActive(page, 'Wallet');
  await expect(page.getByText('Balance', { exact: true })).toBeVisible();
  await expect(page.getByRole('banner').getByRole('link', { name: 'Overview' })).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Send/Receive' })).toBeVisible();

  await page.getByRole('link', { name: 'UTXOs' }).click();
  await expect(page).toHaveURL(/\/utxos$/);
  await expectActive(page, 'Wallet');

  await tabBar(page).getByRole('link', { name: 'Sidechains' }).click();
  await expect(page).toHaveURL(/\/sidechains$/);
  await expectActive(page, 'Sidechains');

  await tabBar(page).getByRole('link', { name: 'More' }).click();
  await expect(page).toHaveURL(/\/more$/);
  await expectActive(page, 'More');
  const main = page.getByRole('main');
  await expect(main.getByRole('heading', { name: 'More', exact: true })).toBeVisible();
  const network = main.getByRole('region', { name: 'Network' });
  await expect(network.getByText('L1 blocks')).toBeVisible();
  await expect(network.getByText(/^\d+$/).first()).toBeVisible();
  await noOverflow(page);

  const signOut = main.getByRole('button', { name: 'Sign out' });
  await signOut.scrollIntoViewIfNeeded();
  await main.evaluate((m) => m.scrollTo(0, m.scrollHeight));
  const row = await signOut.boundingBox();
  const bar = await tabBar(page).boundingBox();
  expect((row?.y ?? 0) + (row?.height ?? 0)).toBeLessThanOrEqual(bar?.y ?? 0);

  await main.getByRole('link', { name: 'Address Book', exact: true }).click();
  await expect(page).toHaveURL(/\/address-book$/);
  await expect(tabBar(page)).toHaveCount(0);
  await expect(page.getByRole('banner').getByText('Address Book', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Back' }).click();
  await expect(page).toHaveURL(/\/more$/);
  await expectActive(page, 'More');
});

test('a phone back button opens the tab of a page that has no history entry before it', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  await page.goto('/deniability');
  await expect(page.getByRole('banner').getByText('Deniability', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Back' }).click();
  await expect(page).toHaveURL(/\/more$/);

  await page.goto('/settings');
  await page.getByRole('button', { name: 'Back' }).click();
  await expect(page).toHaveURL(/\/more$/);
});

test('a phone opens the wallet menu and the network facts from the top bar', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  await page.getByRole('button', { name: 'Wallets' }).click();
  await expect(page.getByRole('menuitem').first()).toBeVisible();
  await page.keyboard.press('Escape');
  await page.getByRole('button', { name: 'Network' }).click();
  await expect(page.getByText('Enforcer blocks')).toBeVisible();
  await noOverflow(page);
});

test('a phone opens a chain from the chain sheet', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  const button = page.getByRole('button', { name: 'Chains' });
  await expect(button).toBeVisible();
  for (const tab of ['Overview', 'Sidechains', 'More']) {
    await tabBar(page).getByRole('link', { name: tab, exact: true }).click();
    await expectActive(page, tab);
    await expect(button).toBeVisible();
  }

  await button.click();
  const sheet = page.getByRole('dialog', { name: 'Chains' });
  const l1 = sheet.getByRole('link').first();
  await expect(l1).toContainText(/^(eCash|Bitcoin)L1/);
  await expect(l1).toHaveAttribute('aria-current', 'page');
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);

  await button.click();
  const running = sheet.getByRole('link').filter({ hasText: /Slot \d+ · Running/ }).first();
  await expect(running, 'a sidechain runs in the kit').toBeVisible();
  const href = (await running.getAttribute('href')) ?? '';
  expect(href).toMatch(/^\/chain\?name=\w+$/);
  await running.click();
  await expect(sheet).toHaveCount(0);
  await expect(page).toHaveURL(new RegExp(`${href.replace('?', '\\?')}$`));
  await expect(tabBar(page).getByRole('link')).toHaveText(['Overview', 'More']);
  await expectActive(page, 'Overview');
  await expect(page.getByRole('button', { name: 'Back' })).toHaveCount(0);
  await noOverflow(page);

  await button.click();
  await expect(sheet.locator('a[aria-current=page]')).toHaveAttribute('href', href);
  await sheet.getByRole('link').first().click();
  await expect(page).toHaveURL(/\/$/);
  await expect(tabBar(page).getByRole('link')).toHaveText(['Overview', 'Wallet', 'Sidechains', 'More']);
});

async function everySlotActive(page: Page) {
  const all = create(ListSidechainsResponseSchema, {
    sidechains: Array.from({ length: 255 }, (_, i) => ({ slot: i + 1, title: `Slot ${i + 1}` })),
  });
  await page.route('**/drivechain.v1.DrivechainService/ListSidechains', (route) =>
    route.fulfill({ status: 200, contentType: 'application/proto', body: Buffer.from(toBinary(ListSidechainsResponseSchema, all)) }),
  );
}

async function openSheet(page: Page) {
  await page.getByRole('button', { name: 'Chains' }).click();
  const sheet = page.getByRole('dialog', { name: 'Chains' });
  await expect(sheet).toBeVisible();
  await expect
    .poll(() => sheet.evaluate((el) => getComputedStyle(el).transform))
    .toMatch(/^(none|matrix\(1, 0, 0, 1, 0, 0\))$/);
  return sheet;
}

async function mouseDrag(page: Page, from: { x: number; y: number }, dy: number, steps: number, holdMs = 0) {
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  for (let i = 1; i <= steps; i++) {
    await page.mouse.move(from.x, from.y + (dy * i) / steps);
    await page.waitForTimeout(16);
  }
  if (holdMs) {
    await page.waitForTimeout(holdMs);
  }
  await page.mouse.up();
}

test('a phone chain sheet follows a drag down and closes past half its height or on a flick', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await everySlotActive(page);
  await signIn(page);
  let sheet = await openSheet(page);
  const box = await sheet.boundingBox();
  const grab = { x: (box?.x ?? 0) + (box?.width ?? 0) / 2, y: (box?.y ?? 0) + 12 };

  await mouseDrag(page, grab, 40, 5, 300);
  await page.waitForTimeout(400);
  await expect(sheet).toBeVisible();
  expect((await sheet.boundingBox())?.y).toBeCloseTo(box?.y ?? 0, 0);

  await page.mouse.move(grab.x, grab.y);
  await page.mouse.down();
  await page.mouse.move(grab.x, grab.y + 120, { steps: 6 });
  const moved = await sheet.boundingBox();
  expect((moved?.y ?? 0) - (box?.y ?? 0)).toBeGreaterThan(100);
  await page.waitForTimeout(300);
  await page.mouse.move(grab.x, grab.y + (box?.height ?? 0) * 0.6, { steps: 10 });
  await page.waitForTimeout(300);
  await page.mouse.up();
  await expect(sheet).toHaveCount(0);

  sheet = await openSheet(page);
  await page.mouse.move(grab.x, grab.y);
  await page.mouse.down();
  expect(box?.height ?? 0).toBeGreaterThan(300);
  await page.mouse.move(grab.x, grab.y + 140, { steps: 3 });
  await page.mouse.up();
  await expect(sheet).toHaveCount(0);

  await tabBar(page).getByRole('link', { name: 'More', exact: true }).click();
  await expectActive(page, 'More');
  sheet = await openSheet(page);
  const row = sheet.getByRole('link').first();
  const rowBox = await row.boundingBox();
  await mouseDrag(page, { x: grab.x, y: (rowBox?.y ?? 0) + 20 }, 40, 5, 300);
  await expect(sheet).toBeVisible();
  await expect(page).toHaveURL(/\/more$/);

  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);
});

test('a phone chain sheet closes on a touch swipe down, with no page scroll', async ({ page, browserName }) => {
  test.skip(!isPhone(page) || browserName !== 'chromium', 'touch input through CDP');
  await everySlotActive(page);
  await signIn(page);
  const cdp = await page.context().newCDPSession(page);
  const swipe = async (x: number, y: number, dy: number, steps: number) => {
    await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x, y }] });
    for (let i = 1; i <= steps; i++) {
      await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x, y: y + (dy * i) / steps }] });
      await page.waitForTimeout(16);
    }
    await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  };
  const sheet = await openSheet(page);
  const box = await sheet.boundingBox();
  const x = (box?.x ?? 0) + (box?.width ?? 0) / 2;
  const scrollY = await page.getByRole('main').evaluate((m) => m.scrollTop);

  await swipe(x, (box?.y ?? 0) + 12, 30, 10);
  await page.waitForTimeout(400);
  await expect(sheet).toBeVisible();
  expect((await sheet.boundingBox())?.y).toBeCloseTo(box?.y ?? 0, 0);

  const button = await sheet.getByRole('button', { name: /^(Download|Start) / }).first().boundingBox();
  if (button) {
    await swipe(button.x + button.width / 2, button.y + button.height / 2, (box?.height ?? 0) * 0.7, 20);
    await page.waitForTimeout(400);
    await expect(sheet).toBeVisible();
    expect((await sheet.boundingBox())?.y).toBeCloseTo(box?.y ?? 0, 0);
  }

  await swipe(x, (box?.y ?? 0) + 80, (box?.height ?? 0) * 0.7, 20);
  await expect(sheet).toHaveCount(0);
  expect(await page.getByRole('main').evaluate((m) => m.scrollTop)).toBe(scrollY);
});

test('a phone chain sheet downloads and starts a sidechain from its row', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await everySlotActive(page);
  const calls: string[] = [];
  for (const method of ['DownloadBinary', 'StartBinary']) {
    await page.route(`**/orchestrator.v1.OrchestratorService/${method}`, async (route) => {
      calls.push(method);
      await route.fulfill({ status: 200, contentType: 'application/proto', body: '' });
    });
  }
  await signIn(page);
  const sheet = await openSheet(page);
  const others = sheet.getByRole('heading', { name: 'Other sidechains' });
  await expect(others, 'the kit has sidechains that do not run').toBeVisible();

  const download = sheet.getByRole('button', { name: /^Download / }).first();
  await expect(download, 'a sidechain in the kit is not downloaded').toBeVisible();
  await download.click();
  await expect.poll(() => calls).toEqual(['DownloadBinary']);

  const start = sheet.getByRole('button', { name: /^Start / }).first();
  await expect(start, 'a sidechain in the kit is downloaded and stopped').toBeVisible();
  await start.click();
  await expect.poll(() => calls).toEqual(['DownloadBinary', 'StartBinary']);
  await expect(sheet).toBeVisible();
  expect(await sheet.getByRole('link', { name: /Not (downloaded|running)/ }).count()).toBe(0);

  const running = sheet.getByRole('link').filter({ hasText: /Slot \d+ · Running/ }).first();
  await expect(running, 'a sidechain runs in the kit').toBeVisible();
  const href = (await running.getAttribute('href')) ?? '';
  await running.click();
  await expect(sheet).toHaveCount(0);
  await expect(page).toHaveURL(new RegExp(`${href.replace('?', '\\?')}$`));
});

test('the chain sheet lists no sidechain without an active slot', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  const none = toBinary(ListSidechainsResponseSchema, create(ListSidechainsResponseSchema, { sidechains: [] }));
  await page.route('**/drivechain.v1.DrivechainService/ListSidechains', (route) =>
    route.fulfill({ status: 200, contentType: 'application/proto', body: Buffer.from(none) }),
  );
  await signIn(page);
  await page.getByRole('button', { name: 'Chains' }).click();
  const sheet = page.getByRole('dialog', { name: 'Chains' });
  await expect(sheet.getByRole('link').first()).toContainText(/^(eCash|Bitcoin)L1/);
  await expect(sheet.getByText('Other sidechains')).toHaveCount(0);
});

test('a desktop keeps the rail, the top tabs and the gear menu', async ({ page }) => {
  test.skip(isPhone(page), 'desktop layout');
  await signIn(page);
  await expect(page.getByRole('navigation', { name: 'Chains' })).toBeVisible();
  await expect(tabBar(page)).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Chains' })).toHaveCount(0);
  await page.goto('/address-book');
  await expect(page.getByRole('button', { name: 'Back' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Settings' })).toBeVisible();
});

test('a phone fits the wallet transactions table in its card', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  await tabBar(page).getByRole('link', { name: 'Wallet', exact: true }).click();
  const table = page.getByRole('table');
  const header = table.getByRole('row').first();
  await expect(header).toHaveText(/^DateStatusAmount$/);
  await expect(table.getByRole('row').nth(1)).toBeVisible();
  const fit = await table.evaluate((t) => {
    const box = t.getBoundingClientRect();
    const cells = [...t.querySelectorAll('[role=row] > *')].map((c) => c.getBoundingClientRect());
    return {
      scroll: t.scrollWidth - t.clientWidth,
      outside: cells.filter((c) => c.width > 0 && (c.left < box.left || c.right > box.right)).length,
    };
  });
  expect(fit).toEqual({ scroll: 0, outside: 0 });
  await noOverflow(page);
});

test('a phone shows the L1 height one time on the More page', async ({ page }) => {
  test.skip(!isPhone(page), 'phone layout');
  await signIn(page);
  await tabBar(page).getByRole('link', { name: 'More', exact: true }).click();
  const network = page.getByRole('region', { name: 'Network' });
  const value = (label: string) =>
    network
      .locator('div')
      .filter({ hasText: new RegExp(`^${label}`) })
      .locator('span');
  await expect(value('L1 blocks')).toHaveText(/^\d+/);
  const l1 = (await value('L1 blocks').textContent()) ?? '';
  await expect(value('Enforcer blocks')).toHaveText(/^(Synced|\d+ blocks? behind)$/);
  await expect(network.getByText(l1.split(' ')[0], { exact: true })).toHaveCount(1);
  await noOverflow(page);
});
