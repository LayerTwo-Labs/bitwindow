import { readdirSync } from 'node:fs';
import path from 'node:path';
import { expect, type Page, test } from '@playwright/test';

// Runs against the public export: every page and every More and Settings entry, with no refused procedure.
test.skip(!process.env.WEBUI_PUBLIC_AUDIT, 'set WEBUI_PUBLIC_AUDIT to walk the public export');
test.setTimeout(20 * 60_000);

const refusal = /public mode has no[^\n]*/gi;

const exportedPaths = () =>
  readdirSync(path.join(process.cwd(), 'out'))
    .filter((f) => f.endsWith('.html') && !['404.html', '_not-found.html'].includes(f))
    .map((f) => (f === 'index.html' ? '/' : `/${f.slice(0, -'.html'.length)}`));

const deepLinks = [
  '/settings?section=soft-forks',
  '/settings?section=wallet',
  '/settings?section=passkeys',
  '/settings?section=appearance',
  '/settings?section=about',
  '/sidechains?view=starters',
  '/sidechains?view=activation',
  '/chain?name=thunder',
  '/chain?name=thunder&tab=activity',
  '/logs?name=thunder',
];

const menus = ['/more', '/chain?name=thunder&tab=more', '/settings'];

/** Logs each procedure that the public transport refuses, as "REFUSED <procedure>". */
async function logRefusals(page: Page) {
  await page.route(/\/_next\/static\/chunks\/.*\.js$/, async (route) => {
    const res = await route.fetch();
    const body = (await res.text()).replace(
      /throw new ([\w$.]+)\(`public mode has no \$\{(\w+)\}`/g,
      (_, error, name) => `console.warn("REFUSED "+${name});throw new ${error}(\`public mode has no \${${name}}\``,
    );
    await route.fulfill({ response: res, body });
  });
}

async function createAccount(page: Page) {
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('WebAuthn.enable');
  await cdp.send('WebAuthn.addVirtualAuthenticator', {
    options: {
      protocol: 'ctap2',
      transport: 'internal',
      hasResidentKey: true,
      hasUserVerification: true,
      isUserVerified: true,
      hasPrf: true,
      automaticPresenceSimulation: true,
    },
  });
  await page.goto('/');
  await page.getByRole('button', { name: 'Continue with Passkey' }).click();
  const createPasskey = page.getByRole('button', { name: 'Create a Passkey' });
  const createWallet = page.getByRole('button', { name: /Create a Wallet/ });
  await expect(createPasskey.or(createWallet)).toBeVisible();
  if (await createPasskey.isVisible()) {
    await createPasskey.click();
  }
  await createWallet.click();
  await page.getByRole('button', { name: 'Generate Random New words from this device' }).click();
  await expect(page.getByRole('button', { name: 'Re-enter Words' })).toBeEnabled();
  const words = await page.getByTestId('mnemonic-word').allTextContents();
  await page.getByRole('button', { name: 'Re-enter Words' }).click();
  await page.getByLabel('Word 1', { exact: true }).fill(words.join(' '));
  await page.getByRole('button', { name: 'Create Wallet' }).click();
  await expect(page.getByRole('navigation', { name: 'Tabs' }).or(page.getByRole('navigation', { name: 'Chains' }))).toBeVisible();
}

test('no page of public mode calls a procedure that public mode refuses', async ({ page }) => {
  const found: string[] = [];
  let at = '';
  page.on('console', (m) => {
    if (m.text().startsWith('REFUSED ')) {
      found.push(`${at}: ${m.text().slice('REFUSED '.length)}`);
    }
  });
  await logRefusals(page);
  await createAccount(page);

  const look = async (where: string) => {
    at = where;
    await page.waitForTimeout(3000);
    for (const text of (await page.locator('body').innerText()).match(refusal) ?? []) {
      found.push(`${where}: ${text}`);
    }
  };

  for (const url of [...exportedPaths(), ...deepLinks]) {
    at = url;
    await page.goto(url);
    await look(url);
  }
  for (const menu of menus) {
    await page.goto(menu);
    await page.waitForTimeout(2000);
    const labels = await page
      .getByRole('main')
      .locator('a, button')
      .evaluateAll((els) => [...new Set(els.map((e) => (e as HTMLElement).innerText.split('\n')[0].trim()).filter(Boolean))]);
    for (const label of labels) {
      at = `${menu} → ${label}`;
      await page.goto(menu);
      const entry = page.getByRole('main').getByText(label, { exact: true }).first();
      if ((await entry.count()) === 0) {
        continue;
      }
      await entry.click();
      await look(at);
    }
  }

  expect(found).toEqual([]);
});
