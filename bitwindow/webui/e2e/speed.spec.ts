import { readFileSync } from 'node:fs';
import { expect, type Page, test } from '@playwright/test';
import { isPhone } from './shell';

type Tab = 'Home' | 'Activity' | 'Drivechain' | 'More';

const headings: Record<Tab, string> = { Home: 'Coin News', Activity: 'Activity', Drivechain: 'Drivechain', More: 'More' };

const tabBudgetMs = 100;

async function signIn(page: Page) {
  const file = process.env.WEBUI_COOKIE;
  if (!file) {
    throw new Error('Set WEBUI_COOKIE to the .auth.cookie file of drivechaind');
  }
  await page.goto('/login');
  await page.getByLabel('Login token').fill(readFileSync(file, 'utf8').trim());
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByRole('heading', { name: headings.Home })).toBeVisible();
}

const tabLink = (page: Page, tab: Tab) =>
  page.getByRole('navigation', { name: isPhone(page) ? 'Tabs' : 'Chains' }).getByRole('link', { name: tab, exact: true });

/** The ms from the tap on a tab to the first frame that shows its heading. */
async function tapToContent(page: Page, tab: Tab): Promise<number> {
  await page.evaluate(() => {
    const w = window as unknown as { tapAt: number | null };
    w.tapAt = null;
    addEventListener(
      'pointerdown',
      () => {
        w.tapAt = performance.now();
      },
      { capture: true, once: true },
    );
  });
  await tabLink(page, tab).click();
  const handle = await page.waitForFunction(
    (name) => {
      const w = window as unknown as { tapAt: number | null };
      const shown = [...document.querySelectorAll('main h1, main h2')].some(
        (h) => h.textContent?.trim() === name && h.getBoundingClientRect().height > 0,
      );
      return shown && w.tapAt !== null ? performance.now() - w.tapAt : null;
    },
    headings[tab],
    { polling: 'raf' },
  );
  return (await handle.jsonValue()) as number;
}

test('each tab shows its content within 100 ms once its data is in the cache', async ({ page, browserName }) => {
  await signIn(page);
  if (browserName === 'chromium') {
    await (await page.context().newCDPSession(page)).send('Emulation.setCPUThrottlingRate', { rate: 4 });
  }
  const tabs: Tab[] = ['Activity', 'Drivechain', 'More', 'Home'];
  for (const tab of tabs) {
    await tapToContent(page, tab);
  }
  for (const tab of tabs) {
    const ms = await tapToContent(page, tab);
    expect(ms, `${tab} took ${Math.round(ms)} ms`).toBeLessThan(tabBudgetMs);
  }
});
