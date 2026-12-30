import { expect, type Page } from '@playwright/test';

export const isPhone = (page: Page) => (page.viewportSize()?.width ?? 1280) < 640;

type Tab = 'Home' | 'Activity' | 'Drivechain' | 'More';

/** Opens an L1 tab: a tab of the phone tab bar, or a link of the desktop side nav. */
export async function openTab(page: Page, tab: Tab) {
  if (!isPhone(page)) {
    const nav = page.getByRole('navigation', { name: 'Chains' });
    if (tab !== 'Drivechain') {
      await nav.getByRole('link').first().click();
    }
    await nav.getByRole('link', { name: tab, exact: true }).click();
    await expect(nav.getByRole('link', { name: tab, exact: true })).toHaveAttribute('aria-current', /page|true/);
    return;
  }
  const link = page.getByRole('navigation', { name: 'Tabs' }).getByRole('link', { name: tab, exact: true });
  const reachable = () => link.click({ trial: true, timeout: 2000 }).then(
    () => true,
    () => false,
  );
  for (let i = 0; i < 5 && !(await reachable()); i++) {
    await page.getByRole('button', { name: /^(Back|Close)$/ }).last().click();
  }
  await link.click();
  await expect(link).toHaveAttribute('aria-current', 'page');
}

/** Opens an item of the More page. */
export async function openMenuItem(page: Page, name: string) {
  await openTab(page, 'More');
  const main = page.getByRole('main');
  await main.getByRole('link', { name, exact: true }).or(main.getByRole('button', { name, exact: true })).click();
}

/** Picks an item of the wallet menu: the top bar menu, or the wallet sheet of the phone chain picker. */
export async function openWalletItem(page: Page, item: string) {
  if (!isPhone(page)) {
    await page.getByRole('button', { name: 'Wallets' }).click();
    await page.getByRole('menuitem', { name: item, exact: true }).click();
    return;
  }
  await page.getByRole('button', { name: 'Chains', exact: true }).click();
  const rows = page.getByRole('dialog', { name: 'Chains' }).getByRole('button');
  await expect(rows.last()).toContainText('Node');
  await rows.nth((await rows.count()) - 2).click();
  await page.getByRole('dialog', { name: 'Wallets' }).getByRole('button', { name: item, exact: true }).click();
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
export async function txRow(page: Page, text: string) {
  const search = page.getByPlaceholder('Search txid, address, amount, note or name');
  if (!(await search.isVisible())) {
    await page.getByRole('region', { name: 'Activity' }).getByRole('button', { name: 'Search' }).click();
  }
  await search.fill(text);
  return page.getByRole('list', { name: 'Activity' }).getByRole('button').first();
}
