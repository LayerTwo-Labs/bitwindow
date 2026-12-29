import { execFileSync } from 'node:child_process';
import { type BrowserContext, type CDPSession, expect, type Page, test } from '@playwright/test';

// Runs against the public export and a live web API: a regtest stack, or signet with no mine commands.
const fundCmd = process.env.WEBUI_PUBLIC_FUND;
const payToCmd = process.env.WEBUI_PUBLIC_PAY_TO;
const mineCmd = process.env.WEBUI_PUBLIC_MINE;
const thunderBlockCmd = process.env.WEBUI_PUBLIC_THUNDER_BLOCK;
const firstDepositCmd = process.env.WEBUI_PUBLIC_FIRST_DEPOSIT;

test.skip(!fundCmd || !payToCmd, 'set WEBUI_PUBLIC_FUND and WEBUI_PUBLIC_PAY_TO to run the public wallet flow');
test.describe.configure({ mode: 'serial' });
test.use({ actionTimeout: 60_000 });

const live = mineCmd === undefined;
const blockWait = live ? 30 * 60_000 : 60_000;
const run = (cmd: string, ...args: string[]) => execFileSync(cmd, args).toString().trim();
const txid = /^[0-9a-f]{64}$/;

type Passkey = { cdp: CDPSession; authenticatorId: string };

async function withPasskey(context: BrowserContext, page: Page): Promise<Passkey> {
  const cdp = await context.newCDPSession(page);
  await cdp.send('WebAuthn.enable');
  const { authenticatorId } = await cdp.send('WebAuthn.addVirtualAuthenticator', {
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
  return { cdp, authenticatorId };
}

async function credentials(passkey: Passkey) {
  return (await passkey.cdp.send('WebAuthn.getCredentials', { authenticatorId: passkey.authenticatorId })).credentials;
}

async function signCount(passkey: Passkey): Promise<number> {
  const [credential] = await credentials(passkey);
  return credential.signCount;
}

/** Adds the txid of each broadcast to the test annotations. */
function recordBroadcasts(page: Page) {
  page.on('response', async (response) => {
    if (!response.url().endsWith('/web.v1.ChainService/Broadcast') || !response.ok()) {
      return;
    }
    const chain = response.request().postDataBuffer()?.[1] === 1 ? 'l1' : 'thunder';
    const body = await response.body();
    const bytes = [...body.subarray(2, 34)];
    const hex = Buffer.from(chain === 'l1' ? bytes.reverse() : bytes).toString('hex');
    test.info().annotations.push({ type: `${chain} broadcast`, description: hex });
    console.log(`${chain} broadcast ${hex}`);
  });
}

/** Fails the test when a request body holds one of the secrets. */
function watchRequests(page: Page, secrets: () => string[]) {
  page.on('request', (request) => {
    const body = request.postDataBuffer()?.toString('latin1') ?? '';
    for (const secret of secrets()) {
      expect(body.includes(secret), `a request to ${request.url()} holds a secret`).toBe(false);
    }
  });
}

async function l1Balance(page: Page): Promise<string> {
  return (await page.getByRole('main').getByText(/szats$/).first().innerText()).split(' szats')[0];
}

async function mineL1(blocks = 1) {
  if (mineCmd) {
    run(mineCmd, String(blocks));
  }
}

// Thunder spends a deposit only 50 mainchain blocks after it confirms.
const depositMaturity = 50;

async function thunderBlocks(page: Page, until: () => Promise<boolean>) {
  await expect
    .poll(
      async () => {
        if (await until()) {
          return true;
        }
        if (thunderBlockCmd) {
          run(thunderBlockCmd);
        }
        await page.waitForTimeout(live ? 30_000 : 1_000);
        return until();
      },
      { timeout: live ? 3 * blockWait : 120_000, intervals: [0] },
    )
    .toBe(true);
}

test('a passkey wallet receives, sends, deposits, transfers, withdraws, reopens and signs in again', async ({
  browser,
}) => {
  test.setTimeout(live ? depositMaturity * 15 * 60_000 + 8 * blockWait : 10 * 60_000);
  const context = await browser.newContext();
  const page = await context.newPage();
  const passkey = await withPasskey(context, page);
  let words: string[] = [];
  watchRequests(page, () => (words.length ? [words.join(' ')] : []));
  recordBroadcasts(page);

  await test.step('create the account', async () => {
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
    words = await page.getByTestId('mnemonic-word').allTextContents();
    expect(words).toHaveLength(12);
    await page.getByRole('button', { name: 'Re-enter Words' }).click();
    await page.getByLabel('Word 1', { exact: true }).fill(words.join(' '));
    await page.getByRole('button', { name: 'Create Wallet' }).click();
    await expect(page.getByRole('button', { name: 'Wallets' })).not.toContainText('No wallet', { timeout: 30_000 });
    expect(await credentials(passkey)).toHaveLength(1);
  });

  await test.step('receive L1', async () => {
    await page.goto('/receive');
    const receive = page.getByRole('region', { name: 'Receive' });
    const addressOf = async () => /\b(bcrt1|tb1)[0-9a-z]{38,}/.exec(await receive.innerText())?.[0];
    await expect.poll(addressOf, { timeout: 30_000 }).toBeDefined();
    const address = await addressOf();
    const funded = run(fundCmd as string, address as string, '1000000');
    expect(funded).toMatch(txid);
    test.info().annotations.push({ type: 'fund txid', description: funded });
    console.log(`fund ${funded}`);
    await mineL1();
    await page.goto('/');
    await expect.poll(() => l1Balance(page), { timeout: blockWait }).not.toBe('0');
  });

  await test.step('send L1 with a passkey prompt', async () => {
    const before = await signCount(passkey);
    await page.goto('/send');
    const send = page.getByRole('region', { name: 'Send' });
    await send.getByLabel('To', { exact: true }).fill(run(payToCmd as string));
    await send.getByLabel('Amount', { exact: true }).fill('0.001');
    const button = send.getByRole('button', { name: 'Send', exact: true });
    await expect(button).toBeEnabled({ timeout: 30_000 });
    await button.click();
    const sent = page.getByRole('status').filter({ hasText: /Transaction sent/ });
    await expect(sent).toBeVisible({ timeout: 30_000 });
    expect(await signCount(passkey)).toBe(before + 1);
    await mineL1();
  });

  await test.step('deposit to Thunder with a passkey prompt', async () => {
    if (firstDepositCmd) {
      // The browser copies the opcode of the slot CTIP, so a new slot needs a first deposit from a node wallet.
      expect(run(firstDepositCmd)).toMatch(txid);
      await mineL1();
    }
    const before = await signCount(passkey);
    await page.goto('/chain?name=thunder');
    await page.getByRole('main').getByRole('button', { name: 'Move', exact: true }).click();
    const move = page.getByRole('region', { name: 'Move' });
    await move.getByRole('button', { name: 'Change Direction' }).click();
    await move.getByLabel('Amount').fill('0.004');
    await move.getByRole('button', { name: /^To Address/ }).click();
    await expect(move.getByLabel('To Address')).toHaveValue(/^s9_\w+_[0-9a-f]{6}$/);
    await move.getByRole('button', { name: 'Move', exact: true }).click();
    await expect(page.getByText(/is on the way to/)).toBeVisible({ timeout: 30_000 });
    expect(await signCount(passkey)).toBe(before + 1);
    await mineL1();
    await page.goto('/chain?name=thunder');
    await thunderBlocks(page, async () => (await l1Balance(page)) !== '0');
    await mineL1(depositMaturity);
    if (thunderBlockCmd) {
      run(thunderBlockCmd);
    }
  });

  await test.step('transfer on Thunder with a passkey prompt', async () => {
    const before = await signCount(passkey);
    await page.getByRole('main').getByRole('button', { name: 'Receive', exact: true }).click();
    const receive = page.getByRole('region', { name: 'Receive' });
    const to = /\b[1-9A-HJ-NP-Za-km-z]{25,40}\b/.exec(await receive.innerText())?.[0];
    expect(to).toBeDefined();
    await receive.getByRole('button', { name: 'Close' }).click();
    await page.getByRole('main').getByRole('button', { name: 'Send', exact: true }).click();
    const send = page.getByRole('region', { name: 'Send' });
    await send.getByLabel('To', { exact: true }).fill(to as string);
    await send.getByLabel('Amount', { exact: true }).fill('0.001');
    const sent = page.getByText(/^Sent .* to$/);
    const immature = send.getByRole('alert').filter({ hasText: 'immature deposit outpoint' });
    await expect
      .poll(
        async () => {
          await send.getByRole('button', { name: 'Send', exact: true }).click();
          await expect(sent.or(immature)).toBeVisible({ timeout: 30_000 });
          if (await sent.isVisible()) {
            return true;
          }
          await page.waitForTimeout(live ? 10 * 60_000 : 1_000);
          return false;
        },
        { timeout: live ? depositMaturity * 15 * 60_000 : 60_000, intervals: [0] },
      )
      .toBe(true);
    expect(await signCount(passkey)).toBeGreaterThan(before);
    const balance = await l1Balance(page);
    await thunderBlocks(page, async () => (await l1Balance(page)) !== balance);
  });

  await test.step('withdraw from Thunder with a passkey prompt', async () => {
    const before = await signCount(passkey);
    await page.goto('/chain?name=thunder');
    await page.getByRole('main').getByRole('button', { name: 'Move', exact: true }).click();
    const move = page.getByRole('region', { name: 'Move' });
    await move.getByLabel('Amount').fill('0.001');
    await move.getByRole('button', { name: /^To Address/ }).click();
    await expect(move.getByLabel('To Address')).toHaveValue(/^(bcrt1|tb1)/);
    await move.getByRole('button', { name: 'Move', exact: true }).click();
    await expect(page.getByText('TXID')).toBeVisible({ timeout: 30_000 });
    expect(await signCount(passkey)).toBe(before + 1);
  });

  await test.step('reopen with the device key and no passkey prompt', async () => {
    const before = await signCount(passkey);
    await page.reload();
    await expect(page.getByRole('button', { name: 'Wallets' })).not.toContainText('No wallet', { timeout: 30_000 });
    await page.goto('/');
    await expect.poll(() => l1Balance(page)).not.toBe('0');
    expect(await signCount(passkey)).toBe(before);
  });

  // CDP exports no PRF secret, so a copied credential cannot open the vault: a new device is this tab with no site data.
  await test.step('sign in on a new device with the same passkey', async () => {
    const balance = await l1Balance(page);
    const before = await signCount(passkey);
    await context.clearCookies();
    await page.evaluate(async () => {
      localStorage.clear();
      sessionStorage.clear();
      for (const db of await indexedDB.databases()) {
        if (db.name) {
          indexedDB.deleteDatabase(db.name);
        }
      }
    });
    await page.goto('/');
    await page.getByRole('button', { name: 'Use a passkey from another device' }).click();
    await expect(page.getByRole('button', { name: 'Wallets' })).not.toContainText('No wallet', { timeout: 30_000 });
    await page.goto('/');
    await expect.poll(() => l1Balance(page)).toBe(balance);
    expect(await signCount(passkey)).toBeGreaterThan(before);
  });

  await context.close();
});
