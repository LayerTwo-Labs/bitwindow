import { expect, type Page } from '@playwright/test';

export const isPhone = (page: Page) => (page.viewportSize()?.width ?? 1280) < 640;

type Tab = 'Overview' | 'Wallet' | 'Sidechains' | 'More';

/** Opens a phone tab, or on desktop the rail button of Overview or L1. */
export async function openTab(page: Page, tab: Tab) {
  if (!isPhone(page)) {
    await page.getByRole('navigation', { name: 'Chains' }).getByRole('link', { name: tab === 'Wallet' ? 'L1' : tab }).click();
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
