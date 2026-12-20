import { expect, type Page } from '@playwright/test';

export const isPhone = (page: Page) => (page.viewportSize()?.width ?? 1280) < 640;

type Tab = 'Overview' | 'Wallet' | 'Sidechains' | 'More';

/** Opens a phone tab, or on desktop the L1 rail button and, for Wallet, the Send/Receive tab. */
export async function openTab(page: Page, tab: Tab) {
  if (!isPhone(page)) {
    await page.getByRole('navigation', { name: 'Chains' }).getByRole('link', { name: 'L1' }).click();
    if (tab === 'Wallet') {
      await page.getByRole('link', { name: 'Send/Receive' }).click();
    }
    return;
  }
  const tabs = page.getByRole('navigation', { name: 'Tabs' });
  for (let i = 0; i < 5 && !(await tabs.isVisible()); i++) {
    await page.getByRole('button', { name: 'Back' }).click();
  }
  await tabs.getByRole('link', { name: tab, exact: true }).click();
  await expect(tabs.getByRole('link', { name: tab, exact: true })).toHaveAttribute('aria-current', 'page');
}

/** Opens an item of the gear menu, or of the More page on a phone. */
export async function openMenuItem(page: Page, name: string) {
  if (!isPhone(page)) {
    await page.getByRole('button', { name: 'Settings' }).click();
    await page.getByRole('menuitem', { name }).click();
    return;
  }
  await openTab(page, 'More');
  const main = page.getByRole('main');
  await main.getByRole('link', { name, exact: true }).or(main.getByRole('button', { name, exact: true })).click();
}

/** Expects that neither the page nor its scroll pane is wider than the screen. */
export async function noOverflow(page: Page) {
  const wide = await page.evaluate(() => {
    const main = document.querySelector('main');
    return {
      page: document.documentElement.scrollWidth - window.innerWidth,
      main: main ? main.scrollWidth - main.clientWidth : 0,
    };
  });
  expect(wide).toEqual({ page: 0, main: 0 });
}

/** The wallet history row of txid. The phone row shows no txid, so the search picks the row. */
export async function txRow(page: Page, txid: string) {
  await page.getByLabel('Search transactions').fill(txid);
  return page.getByRole('table').getByRole('row').nth(1);
}
